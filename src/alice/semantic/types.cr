module Alice::Semantic
  # Nominal user types must survive semantic analysis. An enum was adequate
  # for scalar bootstrapping, but it cannot distinguish Shape from another
  # aggregate at a MIR or ABI boundary.
  struct Type
    enum Kind
      Unit; Bool; Int; Float; String; Named; Unknown
    end

    getter kind : Kind
    getter name : ::String?

    def initialize(@kind : Kind, @name : ::String? = nil); end

    Unit    = new(Kind::Unit)
    Bool    = new(Kind::Bool)
    Int     = new(Kind::Int)
    Float   = new(Kind::Float)
    String  = new(Kind::String)
    Unknown = new(Kind::Unknown)

    def self.named(name : ::String) : Type
      new(Kind::Named, name)
    end

    def named? : Bool
      @kind == Kind::Named
    end

    def copy? : Bool
      [Kind::Bool, Kind::Int, Kind::Float].includes?(@kind)
    end

    def to_s(io : IO)
      io << (@name || @kind.to_s)
    end
  end

  enum ParameterMode
    Copy; BorrowRead; BorrowWrite; Move; Shared
  end

  class VariantSignature
    getter parent : Type
    getter name : String
    getter fields : Array(Type)

    def initialize(@parent, @name, @fields); end
  end

  class FunctionSignature
    getter name : String
    getter parameters : Array(Type)
    getter return_type : Type
    getter modes : Array(ParameterMode)
    getter public : Bool

    def initialize(@name, @parameters, @return_type, @modes, @public); end
  end

  class TypedModule
    getter program : Alice::Frontend::Program
    getter signatures : Hash(String, FunctionSignature)
    getter expression_types : Hash(Alice::Frontend::Expr, Type)
    getter variants : Hash(String, VariantSignature)

    def initialize(@program, @signatures, @expression_types, @variants); end
  end
end
