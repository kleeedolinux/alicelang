# 08 — Pre-LLVM safety audit

LLVM is an implementation backend, not a source of Alice safety. The compiler may submit a function to an LLVM backend only after all of the following checks pass.

| Obligation | Enforced before LLVM | Executable evidence |
| --- | --- | --- |
| No use after move/drop/uninitialized use | MIR live-state verifier, `E0301` | compiler MIR specs |
| No aliasing conflict or borrow escape | MIR borrow tracking, `E0302`/`E0303` | compiler MIR specs |
| Every owned local is released on normal/panic exit | explicit `Drop` plus exit cleanup check, `E0313` | owned string binding spec |
| No malformed CFG or resurrected ownership | block validation and propagated predecessor state, `E0310`, `E0317`, `E0318` | branch and join specs |
| No implicit ABI/layout conversion | local and function ABI verifier, `E0319`, `E0321` | layout and return ABI specs |
| Foreign call lifetime is visible | per-argument `ForeignCall` ownership modes | foreign-handle MIR spec |
| Actor isolation preserves ownership | `ActorSend` moves owned messages; actor capability must be shared handle | actor MIR spec |
| Stale host runtime handles are safe | atomic runtime registry and in-flight ABI references | C fixture and ASan/UBSan run |
| Package source is reproducible | tree digests, lock verification, deterministic `.alb`, checksum verification | package specs and verification script |

## Fail-closed boundary

`Unsupported` MIR is always an error (`E0320`). The current lowering accepts terminal `if` CFGs, pure copy-valued `Select` expressions, and non-terminal `let`-bound Boolean `if`/`match` through explicit `Branch`/`Jump`/ownership-`Phi` CFG. General algebraic-data-type `match`, nested conditional expressions outside that form, and patterns needing payload projection remain explicitly rejected until they receive the same cleanup and ownership-transfer proof. They cannot reach LLVM as partial or guessed code.

Run the full gate with:

```sh
./scripts/verify_pre_llvm.sh
```

It formats and tests the compiler, builds the CLI, checks source and lock reproducibility, verifies an `.alb`, builds/runs the C embedding fixture normally and under ASan/UBSan, and checks the worktree diff formatting.
