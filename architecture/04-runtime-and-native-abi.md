# 04 — Runtime and native ABI

Alice has a small runtime, not a general garbage collector. Its responsibilities are allocation, strings and collections, reference-counted shared values, deterministic destruction helpers, panic/reporting, actor scheduling, and the stable C-facing ABI. The compiler is written in Crystal; the shipped runtime is a separate, portable native support library and does not embed Crystal.

## Runtime profiles

The linker selects only the capabilities a compiled program uses. `core` contains values, allocation, cleanup, and checked failure reporting. `embed` adds the C-facing host API but no scheduler, networking, TLS, Java, Python, or BEAM support. Actors, I/O/networking, TLS, and each foreign bridge are independent optional components. See [runtime/01-embedded-profile.md](runtime/01-embedded-profile.md) for measurable size and embedding requirements.

## Representation principles

Small fixed-size values are stored inline whenever layout permits. Aggregate fields are inline by default; heap allocation occurs only when required by dynamic size, indirection, sharing, or escape. `String` owns bytes; string views are checked borrows carrying pointer and length. Arrays own elements and track length/capacity.

Layout is an implementation detail unless a type is explicitly marked for FFI. User code must not rely on field offsets.

## Failure model

Checked runtime failures—such as an index outside an array—enter a controlled panic path with source information. Recoverable failures use `Result`, not stack unwinding as a language feature. Cleanup on propagation is represented explicitly in MIR, so resources are released deterministically.

## Concurrency

The first concurrency model is isolated actors and typed messages. An actor owns its mutable state. A message either transfers ownership or contains immutable shared values. The scheduler and mailbox boundary are runtime internals; the compiler enforces the sendability rules before code generation.

## FFI

C FFI is opt-in through an `unsafe` boundary. Values crossing it use explicitly declared ABI-safe scalar, slice, handle, or opaque-pointer representations. Unsafe blocks are audited boundaries: they may violate Alice invariants internally, but must restore valid Alice values before returning to safe code. The initial ABI is versioned and tested with a tiny C fixture.
