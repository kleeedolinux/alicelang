# Standard-library scope

The standard library should make Alice independently useful without becoming a framework collection. It has a small `Core` available by default and opt-in modules. All public APIs carry stable type and ownership metadata. Its implementation priority is defined in [02-fast-path.md](02-fast-path.md): high-use primitives and thin wrappers first, broad convenience APIs later.

## Core (v1)

- primitives, numeric operations, comparisons, ordering, formatting, parsing;
- `String`, Unicode-aware text operations, byte strings, symbols, ranges;
- `Option`, `Result`, controlled panic/reporting, pattern helpers;
- arrays, maps, sets, iterators, sorting, and immutable/persistent-friendly operations;
- functions, closures, ownership-aware collection operations, and basic reflection-free type metadata;
- time, duration, random-number generation, environment, paths, and command-line arguments;
- files, streams, buffered I/O, process execution, sockets, DNS, and TLS;
- actor primitives, channels/mailboxes, cancellation, and synchronization needed by runtime-owned concurrency;
- testing assertions, property-test hooks, benchmark timing, and logging/tracing interfaces;
- serialization codecs: JSON, TOML, and a compact binary codec with explicit schemas.

## Separate official packages

`Http`, database drivers, HTML, GUI, web frameworks, image/media tooling, cryptographic protocols beyond the TLS/runtime needs, and all foreign bridges are packages. This keeps the core release small while giving them a stable package namespace and compatibility policy.

## Explicit exclusions

No ORM, web framework, actor-distribution platform, GUI toolkit, package installer, or broad data-science stack belongs in the v1 standard library. The compiler consumes only the `Core` interfaces needed for language lowering; every other module can evolve as a normal package.
