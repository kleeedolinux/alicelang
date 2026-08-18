# C FFI: the base foreign boundary

The C ABI is Alice's universal native interop layer. JNI and CPython are built on it internally, so its handle, conversion, error, and ABI rules must be correct first.

## Surface

Foreign declarations are explicit and live in `Interop.C` bindings, never guessed from a shared-library symbol at a call site.

```alice
use Interop.C

extern "c" libc
  fn strlen(bytes: CStr) -> USize
end

size = libc.strlen(CStr.from("Alice"))
```

The first release supports ABI-safe integers, floats, booleans, `void`, fixed-layout structs, `CStr`, byte slices with explicit length, opaque handles, callbacks, and explicitly nullable pointers. It does not expose arbitrary pointer arithmetic in safe Alice.

## Ownership and errors

Every foreign function declaration identifies ownership for returned handles: `borrowed`, `owned(release_fn)`, or `shared(retain_fn, release_fn)`. C callbacks pin their closure and context for the registered lifetime; an unregister/drop path is required. `errno` and library-specific error functions are adapted into `Result` wrappers, not silently ignored.

## Binding generation

A later `alice bind c header.h` tool may use Clang's AST to generate a reviewed binding skeleton. Generated code is ordinary Alice source, committed by the package author, and never an unchecked runtime import. Unsupported macros, compiler extensions, bitfields, variadics, and platform-specific layouts require a handwritten binding.
