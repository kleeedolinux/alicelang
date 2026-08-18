module Alice::Frontend
  abstract class Node
    getter span : Alice::Span

    def initialize(@span : Alice::Span); end
  end

  abstract class Expr < Node; end

  class IntExpr < Expr
    getter value : Int64

    def initialize(@value, span)
      super(span)
    end
  end

  class FloatExpr < Expr
    getter value : Float64

    def initialize(@value, span)
      super(span)
    end
  end

  class StringExpr < Expr
    getter value : String

    def initialize(@value, span)
      super(span)
    end
  end

  class BoolExpr < Expr
    getter value : Bool

    def initialize(@value, span)
      super(span)
    end
  end

  class NameExpr < Expr
    getter name : String

    def initialize(@name, span)
      super(span)
    end
  end

  class ArrayExpr < Expr
    getter items : Array(Expr)

    def initialize(@items, span)
      super(span)
    end
  end

  class UnaryExpr < Expr
    getter operator : TokenKind; getter value : Expr

    def initialize(@operator, @value, span)
      super(span)
    end
  end

  class BinaryExpr < Expr
    getter left : Expr; getter operator : TokenKind; getter right : Expr

    def initialize(@left, @operator, @right, span)
      super(span)
    end
  end

  class CallExpr < Expr
    getter callee : Expr; getter arguments : Array(Expr)

    def initialize(@callee, @arguments, span)
      super(span)
    end
  end

  class IfExpr < Expr
    getter condition : Expr; getter then_body : Array(Stmt); getter else_body : Array(Stmt)

    def initialize(@condition, @then_body, @else_body, span)
      super(span)
    end
  end

  class MatchArm < Node
    getter pattern : Pattern; getter body : Expr

    def initialize(@pattern, @body, span)
      super(span)
    end
  end

  class MatchExpr < Expr
    getter subject : Expr; getter arms : Array(MatchArm)

    def initialize(@subject, @arms, span)
      super(span)
    end
  end

  abstract class Pattern < Node; end

  class WildcardPattern < Pattern; end

  class NamePattern < Pattern
    getter name : String

    def initialize(@name, span)
      super(span)
    end
  end

  class LiteralPattern < Pattern
    getter value : Expr

    def initialize(@value, span)
      super(span)
    end
  end

  class ConstructorPattern < Pattern
    getter name : String; getter fields : Array(Pattern)

    def initialize(@name, @fields, span)
      super(span)
    end
  end

  abstract class Stmt < Node; end

  class LetStmt < Stmt
    getter name : String; getter mutable : Bool; getter type_name : String?; getter value : Expr

    def initialize(@name, @mutable, @type_name, @value, span)
      super(span)
    end
  end

  class ExprStmt < Stmt
    getter expression : Expr

    def initialize(@expression, span)
      super(span)
    end
  end

  class ReturnStmt < Stmt
    getter value : Expr

    def initialize(@value, span)
      super(span)
    end
  end

  class Parameter < Node
    getter name : String; getter type_name : String?

    def initialize(@name, @type_name, span)
      super(span)
    end
  end

  class FnDecl < Node
    getter name : String; getter params : Array(Parameter); getter return_type : String?; getter body : Array(Stmt); getter public : Bool

    def initialize(@name, @params, @return_type, @body, @public, span)
      super(span)
    end
  end

  class Variant < Node
    getter name : String; getter fields : Array(String)

    def initialize(@name, @fields, span)
      super(span)
    end
  end

  class TypeDecl < Node
    getter name : String; getter variants : Array(Variant); getter public : Bool

    def initialize(@name, @variants, @public, span)
      super(span)
    end
  end

  alias Decl = FnDecl | TypeDecl

  class Program < Node
    getter declarations : Array(Decl)

    def initialize(@declarations, span = Alice::Span.none)
      super(span)
    end
  end
end
