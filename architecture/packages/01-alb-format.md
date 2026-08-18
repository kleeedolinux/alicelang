# Alice packages and `.alb` bundles

`.alb` means **Alice Library Bundle**: one deterministic archive for a library or executable package. It is a distribution artifact, not a virtual machine image and not a replacement for native executable files.

## Small package workflow

```text
alice init my_app
alice add acme/json@^1.2
alice build
alice bundle                 # produces my_app-0.1.0.alb
```

An Alice project has only two package-control files:

```toml
# alice.toml
[package]
name = "acme/my_app"
version = "0.1.0"

[dependencies]
"acme/json" = "^1.2"
"alice/http" = { version = "^0.3", optional = true }
```

`alice.lock` records the complete resolved graph, exact versions, content digests, package source, enabled features, and target-specific artifact digest. Builds use the lockfile and never re-resolve unless the manifest changes.

## Bundle contents

An `.alb` is a deterministic archive with a canonical ordering and normalized timestamps. Its v1 entries are:

```text
manifest.toml                # identity, version, API/runtime ABI requirements
interface.ali                # typed public API and ownership metadata
src/                         # Alice source required for source builds
targets/<triple>/            # optional object/static-library artifact and metadata
licenses/
checksums.txt
```

The archive is target-neutral when it contains only source; it can additionally carry prebuilt artifacts for one or more target triples. No package automatically downloads or initializes Java, Python, or BEAM merely because it appears in the graph.

## Cross-package dependency rules

Dependencies are directed and explicit. The resolver chooses one version of each package identity for the whole graph when all semantic-version ranges overlap. If they do not, resolution fails with the conflicting dependency paths; v1 does not silently load two versions of the same package into one ABI namespace.

Dependencies can be `normal`, `optional`, `build`, or `target` scoped. Optional dependencies activate only through named features. Target dependencies use a target triple selector and cannot leak their public types into an unsupported target. Cycles in normal dependencies are rejected; cyclic imports within one package are also rejected unless a future interface-only cycle rule is explicitly designed.

## Compatibility and security

The package identity plus version, public interface digest, Alice compiler compatibility range, and runtime ABI version form the compatibility key. A locked build verifies every archive digest before compiling/linking. Registry transport, signing, mirrors, and publishing UX may evolve later; the local path and archive workflow is sufficient for the first release.

## What stays out of v1

No scripting hooks during install, global mutable package state, dependency daemon, hidden source compilation at application startup, or implicit system-library discovery. Native system dependencies and foreign runtimes are declared in the manifest and validated at build time.
