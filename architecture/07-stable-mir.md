# 07 — Stable MIR contract

This is the boundary reached by the bootstrap implementation. `Alice::Mir` is the only contract permitted between the ownership front end and any native backend. A backend must accept only a module that passes `Mir::Verifier`.

## Data model

Each function has numbered locals, basic blocks, and a frozen parameter-mode array. Locals are explicitly `Copy`, `Owned`, or `Shared`; parameter modes are `Copy`, `BorrowRead`, `BorrowWrite`, `Move`, or `Shared`.

The v1 instruction set is intentionally small:

| Instruction | Required invariant |
| --- | --- |
| `Assign` | initializes its target from a lowered value |
| `Move` | source is live and unborrowed; source becomes moved |
| `Borrow` / `EndBorrow` | reads may overlap; writes are exclusive; the reference is a non-owning copy handle |
| `Call` | every argument has one frozen callee parameter mode; missing metadata is invalid |
| `Drop` | local is live, owned, and has no active borrow |
| `BoundsCheck` | emitted unless a future proof pass removes it |
| `Aggregate` | creates an owned aggregate and consumes every owned field |
| `Project` | reserved; rejected until a place-projection/partial-move model is specified |
| `ForeignCall` | calls one declared bridge with one frozen ownership mode per argument |
| `ActorSend` | moves an owned message unless it is `Copy` or explicit `Shared` |
| `Branch` | condition is live; arm targets are explicit; no borrow crosses an edge |
| `Jump` | one explicit successor; no borrow crosses the edge |
| `Phi` | declares exactly one input per predecessor; an `Owned` input is moved into the result on that edge |
| `Select` | selects two matching copy-valued pure arm values under a Boolean condition |
| `Panic` | enters the runtime panic/error path without crossing a foreign ABI |
| `Return` | its value is live on every predecessor |

Every local and function return carries an ABI representation. The verifier rejects a move that changes representation, a non-Boolean branch condition, a non-array bounds check, an actor capability that is not a shared opaque handle (`E0319`), or a return whose representation disagrees with its function signature (`E0321`). LLVM therefore consumes explicit, already-validated layout choices.

## Verification rule

The verifier is deliberately independent from parsing and type checking. It tracks local states (`live`, `moved`, and `dropped`) plus active borrow owners. It emits the stable ownership diagnostic family:

- `E0301` — use after move or drop;
- `E0302` — operation or borrow conflicts with a live borrow;
- `E0303` — reference escapes an owner.

MIR also retains `AbiType` for every local and explicit basic-block successors, so LLVM lowering can choose a target layout and emit control flow without rediscovering ownership or foreign boundaries. MIR consumers may add backend-specific checks but may not weaken these rules. Adding an instruction or changing its ownership effect requires an architecture decision and regression tests before the contract changes.

## No silent fallbacks

An unlowered source construct becomes `Unsupported`, a verifier error (`E0320`), never a best-effort instruction. A branch or match must not be lowered by selecting one arm. LLVM receives either complete proof-carrying MIR or no function at all.

The verifier propagates each predecessor's ownership state into its successors without merging it prematurely. At a join, a leading contiguous `Phi` prefix is evaluated against the actual predecessor edge. Its input list must exactly equal the block predecessor set and its source/result must have the same ownership class and ABI representation. For `Owned` inputs, the edge transfer marks the source moved before ordinary instructions run. After that proof, all incoming states must agree on which locals are live (`E0317`); differences among non-live states cannot resurrect a value. LLVM is never asked to guess a join.
