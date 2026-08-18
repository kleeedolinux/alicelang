# ADR 0004: Small, embeddable AOT runtime

**Status:** Accepted

## Decision

Alice compiles ahead of time through LLVM and ships a feature-selected native support library. The compiler host is Crystal, but Crystal is never a runtime dependency of generated Alice programs. Embedding uses a stable, versioned, opaque C ABI with host-provided allocator and callback hooks. The initial `embed` profile has a 512 KiB stripped Linux x86-64 acceptance budget.

## Consequences

The runtime must remain modular: foreign runtimes, networking, TLS, and actor scheduling cannot leak into `core`/`embed`. Public host exports require ABI-safe types and explicit error/lifecycle contracts. Size and host-lifecycle benchmarks become release gates alongside compiler correctness tests.
