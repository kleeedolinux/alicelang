# 06 — Delivery roadmap

Each milestone ends with automated evidence. A document, parser, or type representation alone does not complete a feature.

## M0 — Repository and language fixtures

Create the Crystal shard, diagnostic and syntax components, and golden test harness. Implement the hand-written recursive-descent parser and Pratt expression parser. Add source fixtures covering literals, calls, blocks, types, patterns, and operator precedence.

**Exit:** `alice parse` accepts the documented core programs; malformed input produces span-labelled diagnostics; formatter/parser round-trip fixtures pass.

## M1 — Typed expression compiler

Implement module-local names, literals, operators, calls, `if`, functions, product/sum types, and exhaustive `match`. Lower to typed HIR.

**Exit:** positive type fixtures and negative fixtures for unknown names, incompatible types, duplicate bindings, invalid patterns, and non-exhaustive matches all pass.

## M2 — Ownership checker

Add parameter-mode inference, local moves, non-lexical read/write borrows, drops, destructuring, and closure capture classification. Emit verified MIR.

**Exit:** source programs demonstrate automatic read borrowing, consuming calls, exclusive mutation, rejected dangling references, rejected use-after-move, and correct drops on all CFG exits.

## M3 — Native execution

Implement a minimal runtime and LLVM backend for `Int`, `Bool`, `String`, functions, aggregates, arrays, and checked indexing.

**Exit:** compiled binaries run the fixture suite; generated code passes a sanitizer-enabled smoke test; bounds checks are present for unknown indexes and absent in a proven-safe loop.

## M3.5 — Small embedding runtime

Split the portable `core`/`embed` runtime from the Crystal compiler, define the versioned C ABI, and compile one Alice export into a host-loadable library.

**Exit:** a C fixture creates a runtime, calls an Alice export, handles a returned error, releases values, and destroys the runtime; the stripped Linux x86-64 `embed` fixture is within the 512 KiB acceptance budget.

## M4 — Modules, thin standard library, and packages

Add package-local module interfaces and the first practical standard-library slice: `Result`/`?`, strings/bytes, collections/iterators, paths, streams/files, environment, time, JSON, and testing. Implement only the necessary native primitives; keep the rest in Alice source. Add `alice.toml`, `alice.lock`, local-path dependencies, and deterministic source `.alb` bundles. The boundaries are defined in [stdlib/02-fast-path.md](stdlib/02-fast-path.md) and [packages/01-alb-format.md](packages/01-alb-format.md).

**Exit:** separate-module build tests validate imported ownership modes and reject an interface-incompatible change; a two-library app resolves and locks reproducibly; its `.alb` bundle builds from source without installing a package manager runtime.

## M5 — Actors, sharing, and C FFI

Add actor mailboxes, shared/weak values, explicit arenas, and the versioned C ABI.

**Exit:** actor-send tests reject mutable aliasing; shared/weak lifecycle tests pass; a C fixture links and exchanges an ABI-safe value.

## M6 — JVM and CPython bridges

Build the JNI and CPython packages on the proven C boundary. Implement the opaque-handle contract, typed conversions, lifecycle, error translation, and foreign-runtime thread rules described in [interop/README.md](interop/README.md).

**Exit:** integration fixtures compile a small Java JAR and Python module; Alice imports each, calls a value and a failing call, releases foreign resources, and proves JVM attachment/GIL enforcement under concurrent actor activity.

## M7 — BEAM integration package

Add versioned port/RPC messaging with an Elixir fixture service. Defer NIF support until the C boundary and process-isolation tests are mature.

**Exit:** Alice and Elixir exchange a typed request/reply, report a remote failure as `Result`, and restart an unavailable service without leaking local resources.
