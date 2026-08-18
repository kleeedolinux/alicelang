#ifndef ALICE_RUNTIME_H
#define ALICE_RUNTIME_H
#include <stddef.h>
#include <stdint.h>

#define ALICE_ABI_VERSION 1u
typedef struct alice_runtime alice_runtime;
typedef enum { ALICE_OK = 0, ALICE_ERROR = 1, ALICE_DESTROYED = 2, ALICE_BAD_ARGUMENT = 3 } alice_status;
typedef enum { ALICE_VALUE_UNIT = 0, ALICE_VALUE_INT = 1, ALICE_VALUE_BOOL = 2, ALICE_VALUE_HANDLE = 3 } alice_value_kind;
typedef struct { alice_value_kind kind; union { int64_t integer; uint8_t boolean; uint64_t handle; } as; } alice_value;
typedef void *(*alice_alloc_fn)(size_t, void *);
typedef void (*alice_free_fn)(void *, void *);
typedef struct { uint32_t abi_version; alice_alloc_fn alloc; alice_free_fn free; void *userdata; } alice_runtime_config;
typedef alice_status (*alice_export_fn)(alice_runtime *, const alice_value *, size_t, alice_value *, void *);
typedef struct { uint32_t abi_version; const char *name; alice_export_fn call; void *userdata; } alice_module_descriptor;
alice_runtime *alice_runtime_create(const alice_runtime_config *config);
alice_status alice_runtime_register(alice_runtime *, const alice_module_descriptor *);
alice_status alice_call(alice_runtime *, const char *, const alice_value *, size_t, alice_value *);
void alice_value_release(alice_runtime *, alice_value);
void alice_runtime_destroy(alice_runtime *);
#endif
