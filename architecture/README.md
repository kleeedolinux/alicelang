# Alice Lang architecture

Alice is a native, memory-safe programming language with a small, friendly surface:

- Ruby/Lua-style expressions and `end` blocks.
- Algebraic data types, structural patterns, and exhaustive matching.
- Ownership by default, inferred borrowing where it is sound, and explicit shared ownership only when needed.
- Deterministic destruction, no tracing garbage collector, and no raw pointers in safe code.
- Ahead-of-time native output with a small, feature-selected runtime and a stable embedding ABI.

This directory is the implementation contract. It separates goals from decisions that can change and makes the first compiler milestones executable.

## Documents

| Document | Purpose |
| --- | --- |
| [01-language-contract.md](01-language-contract.md) | Stable source-level semantics for the initial language. |
| [02-compiler-pipeline.md](02-compiler-pipeline.md) | Compiler phases, intermediate representations, and diagnostics. |
| [03-ownership-and-borrowing.md](03-ownership-and-borrowing.md) | The safety model and the ownership-inference algorithm. |
| [04-runtime-and-native-abi.md](04-runtime-and-native-abi.md) | Value representation, deterministic cleanup, concurrency, and FFI. |
| [05-project-layout.md](05-project-layout.md) | Planned repository and package boundaries. |
| [06-delivery-roadmap.md](06-delivery-roadmap.md) | Narrow milestones and their acceptance evidence. |
| [07-stable-mir.md](07-stable-mir.md) | Frozen ownership MIR boundary and verifier invariants. |
| [08-pre-llvm-safety-audit.md](08-pre-llvm-safety-audit.md) | Executable safety obligations before any LLVM lowering. |
| [shared/01-reuse-rules.md](shared/01-reuse-rules.md) | Reusable component rules and dependency direction. |
| [interop/README.md](interop/README.md) | C, JVM/JNI, Python, and BEAM interoperability. |
| [stdlib/01-scope.md](stdlib/01-scope.md) | Standard-library boundary and release scope. |
| [stdlib/02-fast-path.md](stdlib/02-fast-path.md) | Lean implementation sequence for practical core APIs. |
| [packages/01-alb-format.md](packages/01-alb-format.md) | Simple `.alb` bundle and dependency-resolution contract. |
| [runtime/01-embedded-profile.md](runtime/01-embedded-profile.md) | Small-runtime budgets and host-embedding contract. |
| [decisions/0001-safety-first-native-core.md](decisions/0001-safety-first-native-core.md) | Foundational architectural decision. |

## Non-goals for the first release

- A self-hosted compiler.
- Implicit shared mutable state or unrestricted threads.
- A tracing garbage collector.
- Exception-based control flow.
- Whole-program inference across package boundaries.
- A hidden JVM, Python, or BEAM dependency in every Alice program.
- A compiler, parser, JIT, or Crystal runtime bundled into an embedded Alice library.

## Architectural rule

Safe Alice source must not be able to cause use-after-free, dangling references, double destruction, data races, or unchecked memory access. A violation is a compiler or runtime defect, not user-program behaviour.
