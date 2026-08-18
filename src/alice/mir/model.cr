module Alice::Mir
  alias LocalId = Int32
  enum ValueKind
    Copy; Owned; Shared
  end
  enum AbiType
    Unit; Bool; I64; F64; String; Handle; Aggregate; Array
  end
  enum BorrowKind
    Read; Write
  end

  abstract class Instruction
    getter span : Alice::Span

    def initialize(@span : Alice::Span); end
  end

  class Assign < Instruction
    getter target : LocalId; getter source : String

    def initialize(@target, @source, span)
      super(span)
    end
  end

  class Move < Instruction
    getter from : LocalId; getter to : LocalId

    def initialize(@from, @to, span)
      super(span)
    end
  end

  class Borrow < Instruction
    getter owner : LocalId; getter reference : LocalId; getter kind : BorrowKind

    def initialize(@owner, @reference, @kind, span)
      super(span)
    end
  end

  class EndBorrow < Instruction
    getter reference : LocalId

    def initialize(@reference, span)
      super(span)
    end
  end

  class Call < Instruction
    getter callee : String; getter args : Array(LocalId); getter modes : Array(Alice::Semantic::ParameterMode); getter destination : LocalId?

    def initialize(@callee, @args, @modes, @destination, span)
      super(span)
    end
  end

  class Drop < Instruction
    getter local : LocalId

    def initialize(@local, span)
      super(span)
    end
  end

  class BoundsCheck < Instruction
    getter array : LocalId; getter index : LocalId

    def initialize(@array, @index, span)
      super(span)
    end
  end

  class Project < Instruction
    getter target : LocalId; getter base : LocalId; getter field : Int32

    def initialize(@target, @base, @field, span)
      super(span)
    end
  end

  class Aggregate < Instruction
    getter target : LocalId; getter fields : Array(LocalId)

    def initialize(@target, @fields, span)
      super(span)
    end
  end

  class ForeignCall < Instruction
    getter bridge : String; getter symbol : String; getter args : Array(LocalId); getter modes : Array(Alice::Semantic::ParameterMode); getter destination : LocalId?

    def initialize(@bridge, @symbol, @args, @modes, @destination, span)
      super(span)
    end
  end

  class ActorSend < Instruction
    getter actor : LocalId; getter message : LocalId

    def initialize(@actor, @message, span)
      super(span)
    end
  end

  class Panic < Instruction
    getter message : String

    def initialize(@message, span)
      super(span)
    end
  end

  class Branch < Instruction
    getter condition : LocalId; getter then_block : Int32; getter else_block : Int32

    def initialize(@condition, @then_block, @else_block, span)
      super(span)
    end
  end

  # A jump is an explicit, single-successor terminator.  Keeping it distinct
  # from Branch makes predecessor identity available to Phi verification.
  class Jump < Instruction
    getter target : Int32

    def initialize(@target, span)
      super(span)
    end
  end

  # Phi is deliberately an ownership transfer, not a backend-only SSA hint.
  # An Owned incoming is moved into target on its respective incoming edge.
  class Phi < Instruction
    getter target : LocalId; getter incoming : Array({Int32, LocalId})

    def initialize(@target, @incoming, span)
      super(span)
    end
  end

  class Select < Instruction
    getter target : LocalId; getter condition : LocalId; getter then_value : LocalId; getter else_value : LocalId

    def initialize(@target, @condition, @then_value, @else_value, span)
      super(span)
    end
  end

  # This must never reach a backend; it marks an unimplemented safe lowering.
  class Unsupported < Instruction
    getter feature : String

    def initialize(@feature, span)
      super(span)
    end
  end

  class Return < Instruction
    getter value : LocalId?

    def initialize(@value, span)
      super(span)
    end
  end

  class BasicBlock
    getter id : Int32
    getter instructions : Array(Instruction)
    getter successors : Array(Int32)

    def initialize(@id, @instructions = [] of Instruction, @successors = [] of Int32); end
  end

  class Local
    getter id : LocalId; getter name : String; getter kind : ValueKind; getter abi_type : AbiType; getter parameter : Bool

    def initialize(@id, @name, @kind, @parameter, @abi_type = AbiType::Aggregate); end
  end

  class Function
    getter name : String; getter locals : Array(Local); getter blocks : Array(BasicBlock); getter parameter_modes : Array(Alice::Semantic::ParameterMode); getter return_abi : AbiType

    def initialize(@name, @locals, @blocks, @parameter_modes, @return_abi = AbiType::Aggregate); end
  end

  class Module
    getter functions : Array(Function)

    def initialize(@functions); end
  end
end
