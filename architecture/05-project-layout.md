# 05 — Project layout

The first implementation is a Crystal project with narrow shards and namespaces. No component reaches into another component's private internals.

```text
AliceLang/
  architecture/             # this contract and ADRs
  src/alice/
    shared/                 # stable IDs, spans, source files, diagnostics, versions
    frontend/               # tokens, parser, CST/AST, formatter
    semantic/               # names, modules, types, patterns, typed HIR
    ownership/              # parameter modes, borrow analysis, ownership lowering
    mir/                    # ownership-annotated control-flow IR and verifier
    runtime/                # allocation, values, panic path, actors, native ABI
      core/                 # no Crystal dependency; linkable C ABI support library
      embed/                # host allocators, callbacks, opaque-value API
      features/             # optional actor, I/O, TLS, and bridge support
    backend/llvm/           # verified MIR to LLVM IR and native objects
    interop/                # common handles plus C, JVM, Python, and BEAM bridges
      c/
      jvm/
      python/
      beam/
    stdlib/                 # compiler-known standard-library interfaces and sources
    driver/                 # `alice check`, `build`, `run`, `test`, `fmt`
  shard.yml                 # Crystal project and dependency metadata
  alice.toml                # Alice package manifest
  alice.lock                # exact resolved dependency graph
  tests/
    fixtures/               # valid programs and expected output
    ui/                     # invalid programs and expected diagnostics
    integration/            # compiler-to-native execution tests
  examples/
  stdlib/                   # sources for the built-in Core packages
  packages/                 # `.alb` fixtures and package-manager integration tests
```

`shared` contains only reusable, domain-neutral data and utilities; it cannot import compiler phases, runtime values, or foreign runtimes. `frontend` never depends on semantics. `runtime` is callable by generated code but never imports the compiler or Crystal runtime. `backend/llvm` sees verified MIR only. Each bridge owns its foreign-runtime details and exposes only shared interop handles to the rest of the compiler. Test fixtures are part of the language contract and are named after the feature they prove.

Package metadata and lockfiles arrive after the parser/type/ownership vertical slice. The design is intentionally small: `alice.toml`, `alice.lock`, and deterministic `.alb` bundles—no background daemon or language runtime package manager.
