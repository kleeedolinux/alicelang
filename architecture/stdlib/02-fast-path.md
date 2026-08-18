# Standard-library fast path

The first Alice release needs useful APIs quickly, not a large catalog that delays the compiler/runtime. The standard library is therefore layered on a small set of runtime primitives and released in vertical slices.

## Rule: runtime primitives, Alice wrappers

Only operations that require native layout, allocation, OS access, or compiler lowering live in the runtime. Everything else is ordinary Alice source built on those primitives. This keeps the native footprint small, makes APIs easy to inspect, and lets packages add convenience without a compiler release.

## First practical slice

`Core` ships with values, `Option`, `Result`, strings/bytes, arrays, maps, iterators, ranges, ordering, parsing/formatting, paths, streams/files, environment, time/duration, JSON, and `Test`. It is enough to build CLI tools, parsers, services, and library packages.

Each module begins with a deliberately compact API:

| Module | Native primitives | First Alice API |
| --- | --- | --- |
| `String` / `Bytes` | owned buffers, UTF-8 validation | build, slice, search, split, parse, format |
| `Array` / `Map` | growable storage and hash table | construct, index, iterate, map/filter/fold, sort |
| `IO` / `File` | stream handles and read/write | open, read, write, lines, buffered stream |
| `Path` / `Env` | platform paths and environment | join, normalize, current directory, get/set |
| `Time` | monotonic/system clocks | duration, sleep, deadline, timestamp |
| `Json` | byte stream only | parse, encode, typed conversion through `Result` |

## Deliberately later

Networking/TLS, processes, actors, TOML/binary codecs, random-number generators, logging, benchmarks, and property testing are separate Core packages after the first slice. HTTP, database drivers, HTML, GUI, media, cryptographic protocols, and foreign bridges remain external packages.

## Completion evidence

Every new module needs one end-to-end example, focused unit tests, ownership/drop tests for resource types, and a stripped-size delta. No convenience function belongs in the runtime without evidence that it cannot be expressed efficiently in Alice.
