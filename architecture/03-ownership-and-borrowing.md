# 03 — Ownership and borrowing

## Safety invariant

Each non-copy value has exactly one of these relationships at any program point:

1. **owned** — one owner destroys the value when its scope or container ends;
2. **borrowed** — a non-owning read or exclusive mutable view bounded by its owner's lifetime;
3. **shared** — explicit reference-counted ownership, optionally `weak` to break cycles.

Safe code exposes no raw pointers. Indexing checks bounds unless MIR proves the check redundant. References must never outlive their referent.

## Parameter modes are inferred, then frozen

Automatic borrowing cannot be a vague caller-side heuristic: separately compiled code must agree on whether a call moves a value. Alice therefore infers a parameter mode from the callee body and writes it to the module interface:

| Body behaviour | Inferred mode | Caller effect |
| --- | --- | --- |
| Only reads through the parameter | `borrow-read` | Value remains usable. |
| Mutates through the parameter without escape | `borrow-write` | Exclusive access for the call. |
| Returns, stores, sends, or destroys the parameter | `move` | Caller value is moved. |
| Requires explicitly shared storage | `shared` | Reference count is retained. |

An exported function with insufficient information for a unique mode is rejected until the author uses an explicit advanced annotation. This prevents ABI drift and hides lifetime syntax from ordinary code. Interface changes are breaking package changes.

## Borrow checking

Borrow regions are inferred from MIR liveness, not lexical scope. At a location there may be many live read borrows or one live write borrow, never both. A move is illegal while the moved place is borrowed. A borrow is illegal if it can reach an owner drop.

Partial moves are tracked by field path. Pattern destructuring defaults to the least-consuming valid mode: it borrows for a read-only use and moves a field only if the scrutinee is consumed. Advanced `move pattern` and `ref pattern` syntax may be added later as explicit escape hatches.

## Closures, collections, and actors

Non-escaping closures may borrow captures. Escaping closures capture by move; capturing a borrowed reference is rejected unless its lifetime is proven to contain every call. Collections own their elements. Sending to an actor moves a value unless it is explicitly immutable shared data. Mutable borrows never cross actor boundaries.

## Shared cycles and resources

`shared` is strong reference counting; `weak` never keeps a value alive. Graphs with intentional cycles use explicit arenas, which own all arena members and destroy them together. Resource-owning types lower to deterministic cleanup in all normal and error exits.

## Verification obligations

The compiler test suite must include UI diagnostics and MIR assertions for use-after-move, dangling returns, conflicting borrows, partial moves, closure escape, drop-on-error, shared/weak cycles, and actor send isolation.
