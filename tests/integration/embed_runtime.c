#include "../../src/alice/runtime/embed/alice_runtime.h"
static alice_status double_it(alice_runtime *runtime, const alice_value *args, size_t count, alice_value *out, void *userdata) {
  (void)runtime; (void)userdata; if (count != 1 || args[0].kind != ALICE_VALUE_INT) return ALICE_BAD_ARGUMENT;
  out->kind = ALICE_VALUE_INT; out->as.integer = args[0].as.integer * 2; return ALICE_OK;
}
static alice_status destroy_self(alice_runtime *runtime, const alice_value *args, size_t count, alice_value *out, void *userdata) {
  (void)args; (void)count; (void)userdata;
  alice_runtime_destroy(runtime); out->kind = ALICE_VALUE_UNIT; return ALICE_OK;
}
int main(void) {
  alice_runtime_config config = {ALICE_ABI_VERSION, 0, 0, 0}; alice_runtime *runtime = alice_runtime_create(&config); if (!runtime) return 1;
  alice_module_descriptor module = {ALICE_ABI_VERSION, "double_it", double_it, 0}; alice_value in = {ALICE_VALUE_INT, {.integer = 21}}, out;
  if (alice_runtime_register(runtime, &module) || alice_call(runtime, "double_it", &in, 1, &out) || out.as.integer != 42) return 2;
  alice_value_release(runtime, out); alice_runtime_destroy(runtime);
  if (alice_call(runtime, "double_it", &in, 1, &out) != ALICE_DESTROYED) return 3;
  runtime = alice_runtime_create(&config); if (!runtime) return 4;
  module.name = "destroy_self"; module.call = destroy_self;
  if (alice_runtime_register(runtime, &module) || alice_call(runtime, "destroy_self", 0, 0, &out)) return 5;
  if (alice_call(runtime, "destroy_self", 0, 0, &out) != ALICE_DESTROYED) return 6;
  return 0;
}
