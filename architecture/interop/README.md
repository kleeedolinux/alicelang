# Interoperability architecture

Alice provides a Julia-like foreign-library experience through explicit standard packages, not special syntax woven through the type system. Importing Java classes or Python modules is possible, but a normal Alice executable starts with neither VM embedded.

```mermaid
flowchart TD
  Alice[Alice safe code] --> API[Typed bridge packages]
  API --> H[ForeignHandle lifecycle and conversions]
  H --> C[C ABI and dynamic libraries]
  H --> J[JNI and one embedded JVM]
  H --> P[CPython embedding]
  H --> B[BEAM ports or RPC]
  C --> LLVM[LLVM-generated native code]
```

## Rules shared by every bridge

- The bridge implementation contains the `unsafe` calls; ordinary Alice callers use typed safe wrappers.
- Foreign objects are opaque handles, never forged pointers. Their Alice wrapper owns, borrows, or retains the foreign reference explicitly and releases it deterministically.
- Conversion is explicit at the boundary. `copy`, `view`, and `handle` are distinct operations; zero-copy is offered only when lifetime, mutability, and thread rules allow it.
- A foreign exception/error converts to `Result` with the foreign type, message, and captured stack trace. It cannot skip Alice cleanup.
- Every bridge has integration fixtures that compile a small foreign library and verify error, lifecycle, concurrency, and shutdown paths.

## Packages

| Package | Host mechanism | Status |
| --- | --- | --- |
| `Interop.C` | Stable C ABI, headers, shared libraries | Foundation; first foreign feature. |
| `Interop.Java` | JNI and an embedded JVM | Planned after C ABI. |
| `Interop.Python` | CPython embedding and C API | Planned after C ABI. |
| `Interop.Elixir` | BEAM ports / RPC protocol | Optional integration; not an embedded language runtime. |

The models are inspired by [JavaCall.jl](https://github.com/JuliaInterop/JavaCall.jl), which configures class paths/options before initializing a JVM, and [PythonCall.jl](https://github.com/JuliaPy/PythonCall.jl), which emphasizes controlled conversions and non-copying numeric-array views. Alice will implement its own clean-room bridge and API. 
