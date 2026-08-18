# ADR 0001: Safety-first native core

**Status:** Accepted

## Context

Alice aims for approachable Ruby/Lua-like source while retaining native layout and deterministic resource management. A tracing GC weakens deterministic cleanup; manual memory management violates the primary safety promise; exposing Rust lifetime syntax would undermine the intended surface.

## Decision

Alice safe code uses owned values by default, compiler-inferred borrows, exclusive mutable access, explicit `shared` and `weak` ownership, checked indexing, and `unsafe`-only raw memory/FFI. The compiler records inferred parameter ownership modes in module interfaces and verifies the ownership-annotated MIR before native code generation.

## Consequences

The compiler must solve non-lexical borrow inference, closure capture, partial moves, and stable cross-module ownership contracts early. Some ambiguous exported APIs require an explicit advanced annotation. In return, safe programs have deterministic destruction without a tracing collector and a crisp failure boundary: memory unsafety in safe Alice is an implementation bug.
