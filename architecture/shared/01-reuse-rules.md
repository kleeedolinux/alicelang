# Shared components and reuse rules

`src/alice/shared/` is intentionally small. It exists to prevent duplicated plumbing, not to become a dumping ground.

## Allowed

- source-file registry, byte offsets, spans, and line/column lookup;
- stable symbol/module/package IDs and interned names;
- structured diagnostics and machine-readable diagnostic codes;
- semantic-version and target-triple data;
- deterministic hash, path-normalization, and collection helpers with no runtime ownership semantics.

## Forbidden

- syntax trees, typed values, HIR, MIR, or compiler queries;
- LLVM objects, Crystal LLVM bindings, generated-code values, or allocator state;
- JNI, CPython, BEAM, C-library, or package-specific types;
- a general `util` namespace.

## Dependency direction

```mermaid
flowchart LR
  Shared[shared] --> Frontend[frontend]
  Shared --> Semantic[semantic]
  Shared --> Ownership[ownership and MIR]
  Shared --> Runtime[runtime]
  Shared --> Interop[interop bridges]
  Frontend --> Semantic
  Semantic --> Ownership
  Ownership --> MIR[MIR]
  MIR --> LLVM[backend/llvm]
  MIR --> Runtime
  Runtime --> Interop
```

Dependencies only flow left to right. A reusable interface belongs in `shared` only when it has at least two independent consumers and does not force either one to know another's internal model.

Foreign values are never placed in `shared`. All bridges implement the common `ForeignHandle` protocol in `interop/`, preserving one ownership/lifecycle discipline without coupling JVM, Python, C, or BEAM implementations.
