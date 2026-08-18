# Elixir and BEAM integration

Elixir is valuable for distributed, fault-tolerant services, but embedding the BEAM into Alice would impose a second scheduler, garbage collector, and ownership model on every user. Alice therefore supports it as an optional external integration.

`Interop.Elixir` launches or connects to a BEAM service through a supervised port or a documented RPC transport. Messages use a versioned schema and are copied/serialized at the process boundary. This preserves Alice ownership safety and BEAM isolation while allowing a package to expose typed Alice clients for an Elixir service.

NIFs are a later advanced option, implemented through `Interop.C` and isolated `unsafe` code. They are not part of the initial promise because a faulty NIF can destabilize the BEAM.
