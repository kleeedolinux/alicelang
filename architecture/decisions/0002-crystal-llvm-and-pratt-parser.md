# ADR 0002: Crystal host, LLVM backend, and Pratt parser

**Status:** Accepted

## Context

Alice needs a native bootstrap compiler, a predictable syntax implementation, and direct native code generation. The language uses explicit `end` block terminators, parenthesized calls, prefix forms (`if`, `match`, `fn`), and conventional infix/postfix expressions.

## Decision

The bootstrap compiler is written in Crystal. Native code generation targets LLVM through an isolated backend component. Parsing is hand-written: recursive descent parses declarations, statements, blocks, types, patterns, and prefix expressions; a Pratt parser parses infix and postfix expressions according to a single precedence/associativity table.

## Consequences

The compiler avoids parser-generator build complexity and keeps diagnostics controlled by Alice-specific code. Adding an operator generally changes one precedence table entry and a small AST/lowering path. The LLVM boundary must be covered by IR-verification and compiled-program integration tests, so Crystal-specific bindings never leak into the language model.
