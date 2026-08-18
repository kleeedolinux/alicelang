# Small runtime and host embedding

Alice must be fast to start, easy to call from another language, and small enough that embedding it does not silently turn a host application into a multi-runtime application.

## What ships

Alice is ahead-of-time compiled. The compiler and parser run only at build time. An application ships native object code plus the runtime features it actually selects; it does not ship the Crystal compiler, a parser, a JIT, a tracing collector, or a package manager.

| Profile | Includes | Excludes by default |
| --- | --- | --- |
| `core` | values, deterministic drops, strings, collections, panic/error ABI | actors, I/O, TLS, all foreign runtimes |
| `embed` | `core`, opaque host handles, allocator/I/O/log/panic callbacks | scheduler, network stack, JVM, CPython, BEAM |
| `app` | selected `embed` features for a standalone executable | unused runtime modules |

The initial acceptance budget is measured on a stripped, release-built Linux x86-64 fixture: the `embed` support library plus an empty Alice export must remain under **512 KiB**. Each optional module reports its incremental size. This is a release gate, not a claim about every target or host linker.

## Stable host ABI

Any language that can call C can embed Alice directly; other hosts receive thin generated bindings over this ABI. The ABI is versioned, opaque, allocator-configurable, and contains no Crystal types.

```c
alice_runtime *alice_runtime_create(const alice_runtime_config *config);
alice_status alice_runtime_register(alice_runtime *, const alice_module_descriptor *);
alice_status alice_call(alice_runtime *, alice_symbol function,
                        const alice_value *args, size_t count, alice_value *out);
void alice_value_release(alice_runtime *, alice_value);
void alice_runtime_destroy(alice_runtime *);
```

`alice_value` and `alice_runtime` are opaque ABI values. The host never reads Alice object layout or manually frees Alice memory. A host can provide allocation, logging, I/O, panic, and scheduling callbacks in `alice_runtime_config`; this lets Alice respect mobile, game-engine, plugin, server, and sandbox hosts.

## Export and import model

An Alice package declares a deliberately narrow host API:

```alice
export fn score(input: String) -> Result[Int, ScoreError]
```

The compiler emits an `alice_module_descriptor` and C header for the export. `alice bind host` later generates ergonomic wrappers for Python, Java/JNI, C#, Kotlin, Swift, Ruby, Node, and other C-ABI-capable hosts. Bindings expose only ABI-safe scalars, owned strings/bytes, fixed-layout records, and opaque handles; complex values use a declared serialization schema or typed handle methods.

## Performance rules

- Native LLVM code is generated ahead of time with target-aware optimization.
- No dynamic dispatch, allocation, reference count, or bounds check is introduced unless the source semantics require it.
- Values stay inline when their layout permits; escape analysis and monomorphization are enabled before broad runtime features.
- Startup does no classpath scan, module discovery, background worker creation, or foreign-runtime initialization.
- Runtime profiles are link-sectioned so unused functions and tables are removed by the linker.

## Isolation and shutdown

An `alice_runtime` has an explicit lifetime. Calls after destruction fail safely. Native callbacks cannot unwind across the ABI; they return `alice_status` and an owned diagnostic/error value. Multiple runtimes are supported where selected features permit it; JVM/CPython bridges document their process-wide restrictions and remain opt-in.

## Evidence required

Every release records stripped artifact size by profile, cold-start timing, a no-allocation hot-loop benchmark, and C-host integration tests for create/call/error/release/destroy. These benchmarks prevent a small-runtime goal from becoming a documentation-only promise.
