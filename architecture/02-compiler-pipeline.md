# 02 — Compiler pipeline

The compiler is a native executable initially implemented in Crystal. Crystal keeps the bootstrap compiler close to Alice's approachable syntax while Alice remains specified independently of its host language. LLVM is the required native-code backend.

```mermaid
flowchart LR
  S[Source and module graph] --> L[Lexer]
  L --> P[Lossless parser]
  P --> A[AST]
  A --> R[Name resolution]
  R --> H[Typed HIR]
  H --> O[Ownership and borrow analysis]
  O --> M[MIR]
  M --> V[Verification and optimizations]
  V --> C[Native code generation]
  C --> X[Executable or library]
```

## Front end

The lexer records spans and produces newline-aware tokens. `end` closes blocks, so indentation is formatting rather than syntax. The parser is hand-written and recursive descent: each declaration, statement, block, type, pattern, and prefix form has a dedicated parsing function. Expressions use a Pratt parser (top-down operator precedence), which makes precedence, associativity, postfix calls, indexing, member access, and future operators explicit in one small table.

The parser builds a lossless concrete tree for formatter and IDE use, then lowers it to a compact AST. It synchronizes after a malformed declaration, block boundary, or newline so users receive multiple useful diagnostics.

Name resolution assigns every declaration and use a stable symbol identity. Type checking lowers function clauses to one callable definition, validates pattern types and exhaustiveness, and emits typed HIR. Type inference never guesses an exported API.

## Ownership analysis

Ownership analysis runs on typed HIR, before code generation. It classifies each parameter, local, pattern binding, closure capture, and send operation as copy, borrow-read, borrow-write, move, or share. The full contract is in [03-ownership-and-borrowing.md](03-ownership-and-borrowing.md).

It emits an ownership-annotated MIR. MIR has explicit drops, borrows, reborrows, moves, cleanup edges, and bounds-check operations. This is the first IR on which safety invariants are mechanically verified.

## Back end

The first backend targets LLVM through a deliberately small backend interface. It consumes verified MIR, creates LLVM IR, verifies that IR, emits an object file, and delegates linking to the platform toolchain. Crystal's LLVM bindings are isolated behind this interface. A bytecode or WASM backend may be added later without changing front-end or ownership semantics.

Optimizations are only permitted after MIR verification. Initial safe optimizations: constant folding, dead-code elimination, monomorphization/specialization, escape analysis, stack allocation, and proof-based bounds-check elimination.

## Diagnostics

Every diagnostic has a stable code, primary span, source excerpt, and causal notes. Ownership diagnostics must identify the acquisition/borrow/move site and the conflicting later use. Examples: `E0301 use after move`, `E0302 mutable borrow conflicts with read borrow`, and `E0303 reference escapes owner`.
