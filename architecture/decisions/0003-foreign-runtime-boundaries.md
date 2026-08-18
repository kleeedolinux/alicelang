# ADR 0003: Optional typed foreign runtimes

**Status:** Accepted

## Decision

Alice exposes C, Java/JNI, and CPython interoperability as separate typed packages built on a common opaque-handle/lifecycle contract. The C ABI is implemented first. JVM and CPython runtimes are application-opt-in and may not be initialized implicitly. Elixir/BEAM integration is process/port or RPC based; embedding it is deferred.

## Consequences

Foreign runtime rules—GIL, JNI thread attachment, exceptions, reference counting, and shutdown—remain inside bridge packages rather than contaminating Alice's ownership model. Users get direct library import APIs with explicit conversions, while normal native binaries carry no Java, Python, or BEAM dependency.
