# ADR 0005: Thin standard library and deterministic `.alb` packages

**Status:** Accepted

## Decision

Alice implements only layout/OS/compiler-sensitive operations in its runtime and builds the practical standard library as small Alice modules over those primitives. Packages use `alice.toml`, `alice.lock`, and deterministic `.alb` archives. The v1 resolver provides one compatible version per package identity, explicit features and target dependencies, and clear conflict errors.

## Consequences

The language reaches useful I/O, collections, text, JSON, and testing APIs without delaying on a giant native library. Reproducible dependency graphs and target artifacts work without a package daemon. Multiple incompatible versions in one process and dependency-cycle support are deliberately deferred rather than hidden behind unstable ABI behaviour.
