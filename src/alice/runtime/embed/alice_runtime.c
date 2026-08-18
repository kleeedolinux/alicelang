#include "alice_runtime.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

struct alice_runtime { alice_runtime_config config; const alice_module_descriptor *module; int destroyed; size_t active_calls; };
struct runtime_node { alice_runtime *runtime; struct runtime_node *next; };
static struct runtime_node *live_runtimes = 0;
static atomic_flag runtime_registry_lock = ATOMIC_FLAG_INIT;

static void lock_registry(void) { while (atomic_flag_test_and_set_explicit(&runtime_registry_lock, memory_order_acquire)) {} }
static void unlock_registry(void) { atomic_flag_clear_explicit(&runtime_registry_lock, memory_order_release); }
static void *runtime_alloc(const alice_runtime_config *config, size_t size) { return config->alloc ? config->alloc(size, config->userdata) : malloc(size); }
static void runtime_free(const alice_runtime_config *config, void *value) { if (config->free) config->free(value, config->userdata); else free(value); }
static struct runtime_node **find_runtime(alice_runtime *runtime) {
  struct runtime_node **link = &live_runtimes;
  while (*link && (*link)->runtime != runtime) link = &(*link)->next;
  return link;
}
static void free_runtime(alice_runtime *runtime) { alice_runtime_config config = runtime->config; runtime_free(&config, runtime); }
static int runtime_add(alice_runtime *runtime) {
  struct runtime_node *node = malloc(sizeof(*node)); if (!node) return 0;
  node->runtime = runtime; lock_registry(); node->next = live_runtimes; live_runtimes = node; unlock_registry(); return 1;
}
/* Acquiring a call reference is the only path that may dereference a host runtime pointer. */
static int runtime_acquire(alice_runtime *runtime) {
  int ok = 0; lock_registry();
  struct runtime_node **link = find_runtime(runtime);
  if (*link && !runtime->destroyed) { runtime->active_calls++; ok = 1; }
  unlock_registry(); return ok;
}
static void runtime_release(alice_runtime *runtime) {
  alice_runtime *free_after = 0; lock_registry();
  struct runtime_node **link = find_runtime(runtime);
  if (*link) {
    runtime->active_calls--;
    if (runtime->destroyed && runtime->active_calls == 0) { struct runtime_node *node = *link; *link = node->next; free(node); free_after = runtime; }
  }
  unlock_registry(); if (free_after) free_runtime(free_after);
}

alice_runtime *alice_runtime_create(const alice_runtime_config *config) {
  alice_runtime_config effective = {ALICE_ABI_VERSION, 0, 0, 0}; if (config) effective = *config;
  if (effective.abi_version != ALICE_ABI_VERSION) return 0;
  alice_runtime *runtime = runtime_alloc(&effective, sizeof(*runtime)); if (!runtime) return 0;
  runtime->config = effective; runtime->module = 0; runtime->destroyed = 0; runtime->active_calls = 0;
  if (!runtime_add(runtime)) { runtime_free(&effective, runtime); return 0; }
  return runtime;
}
alice_status alice_runtime_register(alice_runtime *runtime, const alice_module_descriptor *module) {
  if (!runtime_acquire(runtime)) return ALICE_DESTROYED;
  if (!module || module->abi_version != ALICE_ABI_VERSION || !module->name || !module->call) { runtime_release(runtime); return ALICE_BAD_ARGUMENT; }
  runtime->module = module; runtime_release(runtime); return ALICE_OK;
}
alice_status alice_call(alice_runtime *runtime, const char *name, const alice_value *args, size_t count, alice_value *out) {
  if (!runtime_acquire(runtime)) return ALICE_DESTROYED;
  if (!runtime->module || !name || strcmp(runtime->module->name, name)) { runtime_release(runtime); return ALICE_BAD_ARGUMENT; }
  alice_status status = runtime->module->call(runtime, args, count, out, runtime->module->userdata);
  runtime_release(runtime); return status;
}
void alice_value_release(alice_runtime *runtime, alice_value value) { (void)runtime; (void)value; }
void alice_runtime_destroy(alice_runtime *runtime) {
  alice_runtime *free_after = 0; lock_registry();
  struct runtime_node **link = find_runtime(runtime);
  if (*link && !runtime->destroyed) {
    runtime->destroyed = 1;
    if (runtime->active_calls == 0) { struct runtime_node *node = *link; *link = node->next; free(node); free_after = runtime; }
  }
  unlock_registry(); if (free_after) free_runtime(free_after);
}
