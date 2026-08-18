# 01 — Language contract

This is the semantic target for the initial language, distilled from the proposed syntax. It deliberately limits the first implementation to rules the compiler can enforce precisely.

## Core forms

Alice uses newline-oriented `end` blocks. Calls always require parentheses. The last expression in a function or block is its value.

```alice
fn label(user: User)
  if user.age >= 18
    "adult"
  else
    "minor"
  end
end
```

`=` introduces an immutable local binding. Reassignable locals require `var` in the first release; field mutation is permitted only through an exclusive mutable access path. `const` declares a compile-time constant. An annotation (`name: String = "Alice"`) constrains inference.

## Values and types

Initial built-ins: `Bool`, `Int`, `Float`, `String`, `Symbol`, `Unit`, arrays, maps, ranges, `Option[T]`, and `Result[T, E]`.

`type` defines either a product type or a closed sum type. Constructors are values; methods desugar to functions whose first parameter is `self`.

```alice
type Shape
  Circle(radius: Float)
  Rectangle(width: Float, height: Float)
  Point
end
```

The type checker infers local types, checks declared public interfaces, and verifies every closed-sum match is exhaustive unless it includes `_`.

## Patterns and control flow

Patterns are used in `match`, function clauses, `for`, and `:=` destructuring. A bare identifier binds; `^name` compares with an existing binding. Guards use only `when`.

```alice
fn area(Circle(radius)) = PI * radius * radius
fn area(Rectangle(width, height)) = width * height
fn area(Point) = 0.0
```

Pattern match failure in `:=` is a controlled `MatchError`; a later `try` form may make this recoverable. `match` must be exhaustive and is an expression. `if` is also an expression. Postfix `if` is statement-only in v1.

## Errors and optional values

`Result[T, E]` is the recoverable-error type. `expr?` propagates `Err` from a function returning `Result`; it is not an exception. `Option[T]` represents absence and is matched normally. Panics are reserved for violated checked runtime invariants such as a dynamic out-of-bounds index.

## Modules and packages

One source file defines a module. Imports use the module path and expose only explicitly public declarations. Public functions and types must have fully checkable exported signatures; their ownership mode is compiled into interface metadata.

## Deferred syntax

Pipes, actor syntax, JSON conveniences, and advanced map/list pattern ergonomics are valid design directions but are not parser commitments until a milestone accepts them. The parser will preserve room for them without giving them semantics prematurely.
