module Alice::Mir
  # This verifier is the memory-safety gate: code generation must never see a
  # function that has not passed every check here.
  class Verifier
    def initialize(@function : Function)
      @diagnostics = [] of Alice::Diagnostic
      # Incoming state is edge-specific until a block's Phi prefix has run.
      # Collapsing it earlier is exactly how an owned value can be accidentally
      # resurrected at a control-flow join.
      @incoming = {} of Int32 => Hash(Int32, Array(Symbol))
      @joined = {} of Int32 => Array(Symbol)
      @predecessors = {} of Int32 => Array(Int32)
      @work = [] of {Int32, Int32}
      @visited = Set({Int32, Int32}).new
    end

    getter diagnostics

    def verify : Bool
      verify_shape
      @incoming.clear
      @joined.clear
      @work.clear
      @visited.clear
      if entry = @function.blocks.first?
        @incoming[entry.id] = {-1 => @function.locals.map { |local| local.parameter ? :live : :uninit }}
        @work << {entry.id, -1}
      end
      until @work.empty?
        id, predecessor = @work.shift
        next if @visited.includes?({id, predecessor})
        block = @function.blocks.find { |candidate| candidate.id == id }.not_nil!
        verify_block(block, @incoming[id][predecessor], predecessor)
        @visited << {id, predecessor}
      end
      @function.blocks.each { |block| error("E0318", "unreachable basic block #{block.id}", Alice::Span.none) unless @visited.any? { |visited| visited[0] == block.id } }
      @diagnostics.empty?
    end

    private def verify_shape
      ids = @function.locals.map(&.id)
      error("E0310", "locals must have dense, unique IDs", Alice::Span.none) unless ids == (0...ids.size).to_a
      block_ids = @function.blocks.map(&.id)
      error("E0310", "basic-block IDs must be unique", Alice::Span.none) unless block_ids.uniq.size == block_ids.size
      @predecessors.clear
      block_ids.each { |id| @predecessors[id] = [] of Int32 }
      @function.blocks.each do |block|
        block.successors.each do |target|
          error("E0310", "invalid control-flow target #{target}", Alice::Span.none) unless block_ids.includes?(target)
          @predecessors[target] << block.id if @predecessors[target]? && !@predecessors[target].includes?(block.id)
        end
      end
    end

    private def verify_block(block : BasicBlock, states : Array(Symbol), predecessor : Int32)
      states = states.dup
      apply_phis(block, states, predecessor)
      if prior = @joined[block.id]?
        error("E0317", "ownership state differs at control-flow join", Alice::Span.none) unless equivalent_states?(prior, states)
      else
        @joined[block.id] = states.dup
      end
      borrows = {} of LocalId => {LocalId, BorrowKind}; terminal = false
      block.instructions.each do |instruction|
        if terminal
          error("E0312", "instruction appears after terminal return", instruction.span); next
        end
        case instruction
        when Assign
          valid(instruction.target, instruction.span); assign(instruction.target, instruction.span, states)
        when Move
          valid(instruction.from, instruction.span); valid(instruction.to, instruction.span); require_live(instruction.from, instruction.span, states); conflict(instruction.from, instruction.span, borrows)
          source = @function.locals[instruction.from]; target = @function.locals[instruction.to]
          error("E0319", "move changes ownership or ABI representation", instruction.span) unless source.kind == target.kind && source.abi_type == target.abi_type
          assign(instruction.to, instruction.span, states); states[instruction.from] = :moved
        when Borrow
          valid(instruction.owner, instruction.span); valid(instruction.reference, instruction.span); require_live(instruction.owner, instruction.span, states); assign(instruction.reference, instruction.span, states)
          reference = @function.locals[instruction.reference]
          error("E0319", "borrow references must use the non-owning handle representation", instruction.span) unless reference.kind == ValueKind::Copy && reference.abi_type == AbiType::Handle
          existing = borrows.values.select { |pair| pair[0] == instruction.owner }
          error("E0302", "borrow conflicts with an active borrow", instruction.span) if (instruction.kind == BorrowKind::Write && !existing.empty?) || (instruction.kind == BorrowKind::Read && existing.any? { |pair| pair[1] == BorrowKind::Write })
          borrows[instruction.reference] = {instruction.owner, instruction.kind}
        when EndBorrow
          valid(instruction.reference, instruction.span); error("E0303", "ending a borrow that is not active", instruction.span) unless borrows.delete(instruction.reference); states[instruction.reference] = :dropped
        when Call
          error("E0311", "call ownership metadata does not match arguments", instruction.span) unless instruction.args.size == instruction.modes.size
          instruction.args.each_with_index do |arg, index|
            valid(arg, instruction.span); mode = instruction.modes[index]? || Alice::Semantic::ParameterMode::BorrowRead; require_live(arg, instruction.span, states)
            if mode == Alice::Semantic::ParameterMode::Move
              conflict(arg, instruction.span, borrows); states[arg] = :moved
            elsif mode == Alice::Semantic::ParameterMode::BorrowWrite
              conflict(arg, instruction.span, borrows)
            end
          end
          if destination = instruction.destination
            valid(destination, instruction.span); assign(destination, instruction.span, states)
          end
        when Drop
          valid(instruction.local, instruction.span); require_live(instruction.local, instruction.span, states); conflict(instruction.local, instruction.span, borrows); error("E0314", "only owned locals may be dropped", instruction.span) unless @function.locals[instruction.local].kind == ValueKind::Owned; states[instruction.local] = :dropped
        when Project
          valid(instruction.target, instruction.span); valid(instruction.base, instruction.span); require_live(instruction.base, instruction.span, states)
          error("E0320", "field projection requires a place-projection ownership model", instruction.span)
        when Aggregate
          valid(instruction.target, instruction.span)
          target = @function.locals[instruction.target]
          error("E0319", "aggregate construction requires an owned Aggregate target", instruction.span) unless target.kind == ValueKind::Owned && target.abi_type == AbiType::Aggregate
          instruction.fields.each do |field|
            valid(field, instruction.span); require_live(field, instruction.span, states)
            conflict(field, instruction.span, borrows) if @function.locals[field].kind == ValueKind::Owned
          end
          assign(instruction.target, instruction.span, states)
          instruction.fields.each { |field| states[field] = :moved if @function.locals[field].kind == ValueKind::Owned }
        when BoundsCheck
          valid(instruction.array, instruction.span); valid(instruction.index, instruction.span); require_live(instruction.array, instruction.span, states); require_live(instruction.index, instruction.span, states)
          error("E0319", "bounds check requires Array and I64 locals", instruction.span) unless @function.locals[instruction.array].abi_type == AbiType::Array && @function.locals[instruction.index].abi_type == AbiType::I64
        when ForeignCall
          error("E0311", "unknown foreign bridge #{instruction.bridge}", instruction.span) unless ["c", "java", "python", "beam"].includes?(instruction.bridge)
          error("E0311", "foreign ownership metadata does not match arguments", instruction.span) unless instruction.args.size == instruction.modes.size
          instruction.args.each_with_index do |arg, index|
            valid(arg, instruction.span); require_live(arg, instruction.span, states); mode = instruction.modes[index]? || Alice::Semantic::ParameterMode::BorrowRead
            if mode == Alice::Semantic::ParameterMode::Move
              conflict(arg, instruction.span, borrows); states[arg] = :moved
            elsif mode == Alice::Semantic::ParameterMode::BorrowWrite
              conflict(arg, instruction.span, borrows)
            end
          end
          if destination = instruction.destination
            valid(destination, instruction.span); assign(destination, instruction.span, states)
          end
        when ActorSend
          valid(instruction.actor, instruction.span); valid(instruction.message, instruction.span); require_live(instruction.actor, instruction.span, states); require_live(instruction.message, instruction.span, states); conflict(instruction.message, instruction.span, borrows)
          error("E0319", "actor capability must be a shared handle", instruction.span) unless @function.locals[instruction.actor].kind == ValueKind::Shared && @function.locals[instruction.actor].abi_type == AbiType::Handle
          states[instruction.message] = :moved unless [ValueKind::Copy, ValueKind::Shared].includes?(@function.locals[instruction.message].kind)
        when Panic
          error("E0303", "borrow survives panic edge", instruction.span) unless borrows.empty?; cleanup_check(states, nil, instruction.span); terminal = true
        when Branch
          valid(instruction.condition, instruction.span); require_live(instruction.condition, instruction.span, states)
          error("E0319", "branch condition must have Bool ABI type", instruction.span) unless @function.locals[instruction.condition].abi_type == AbiType::Bool
          error("E0303", "borrow crosses a branch edge", instruction.span) unless borrows.empty?
          expected = [instruction.then_block, instruction.else_block].sort
          error("E0310", "branch successors do not match its targets", instruction.span) unless block.successors.sort == expected
          merge_successor(instruction.then_block, block.id, states, instruction.span)
          merge_successor(instruction.else_block, block.id, states, instruction.span)
          terminal = true
        when Jump
          error("E0303", "borrow crosses a jump edge", instruction.span) unless borrows.empty?
          error("E0310", "jump successors do not match its target", instruction.span) unless block.successors == [instruction.target]
          merge_successor(instruction.target, block.id, states, instruction.span)
          terminal = true
        when Phi
          # Phi nodes are checked before ordinary instructions so every use in
          # this block observes the edge-specific ownership transfer.
          nil
        when Select
          valid(instruction.target, instruction.span); valid(instruction.condition, instruction.span); valid(instruction.then_value, instruction.span); valid(instruction.else_value, instruction.span)
          require_live(instruction.condition, instruction.span, states); require_live(instruction.then_value, instruction.span, states); require_live(instruction.else_value, instruction.span, states)
          target = @function.locals[instruction.target]; then_value = @function.locals[instruction.then_value]; else_value = @function.locals[instruction.else_value]
          error("E0319", "select condition must have Bool ABI type", instruction.span) unless @function.locals[instruction.condition].abi_type == AbiType::Bool
          error("E0319", "select requires matching copy-valued arms and target", instruction.span) unless target.kind == ValueKind::Copy && then_value.kind == ValueKind::Copy && else_value.kind == ValueKind::Copy && target.abi_type == then_value.abi_type && target.abi_type == else_value.abi_type
          assign(instruction.target, instruction.span, states)
        when Unsupported
          error("E0320", "MIR lowering is incomplete for #{instruction.feature}", instruction.span); terminal = true
        when Return
          error("E0303", "borrow escapes through return", instruction.span) unless borrows.empty?
          if value = instruction.value
            valid(value, instruction.span); require_live(value, instruction.span, states)
            error("E0321", "return ABI does not match function signature", instruction.span) unless @function.locals[value].abi_type == @function.return_abi
            states[value] = :moved if @function.locals[value].kind == ValueKind::Owned
          else
            error("E0321", "missing return value for non-Unit function", instruction.span) unless @function.return_abi == AbiType::Unit
          end
          cleanup_check(states, instruction.value, instruction.span); terminal = true
        end
      end
      error("E0312", "basic block has no terminal return or panic", Alice::Span.none) unless terminal || !block.successors.empty?
    end

    private def cleanup_check(states, returned, span)
      @function.locals.each_with_index { |local, id| error("E0313", "owned local #{local.name} is live at exit without Drop", span) if local.kind == ValueKind::Owned && !local.parameter && id != returned && states[id] == :live }
    end

    private def apply_phis(block, states, predecessor)
      prefix = true
      block.instructions.each do |instruction|
        if phi = instruction.as?(Phi)
          error("E0310", "Phi nodes must appear before ordinary instructions", phi.span) unless prefix
          valid(phi.target, phi.span)
          expected = @predecessors[block.id]? || [] of Int32
          declared = phi.incoming.map(&.[0])
          error("E0310", "Phi incoming edges must exactly match block predecessors", phi.span) unless declared.uniq.sort == expected.sort && declared.size == expected.size
          error("E0310", "entry block cannot contain Phi", phi.span) if predecessor == -1
          source = phi.incoming.find { |edge| edge[0] == predecessor }.try(&.[1])
          if source
            valid(source, phi.span)
            require_live(source, phi.span, states)
            input = @function.locals[source]; target = @function.locals[phi.target]
            error("E0319", "Phi changes ownership or ABI representation", phi.span) unless input.kind == target.kind && input.abi_type == target.abi_type
            assign(phi.target, phi.span, states)
            states[source] = :moved if input.kind == ValueKind::Owned
          else
            error("E0310", "Phi has no value for incoming edge #{predecessor}", phi.span)
          end
        else
          prefix = false
        end
      end
    end

    private def equivalent_states?(left, right)
      left.size == right.size && left.zip(right).all? { |a, b| a == b || (a != :live && b != :live) }
    end

    private def merge_successor(target, predecessor, states, span)
      edges = @incoming[target]? || begin
        created = {} of Int32 => Array(Symbol)
        @incoming[target] = created
        created
      end
      if prior = edges[predecessor]?
        error("E0317", "control-flow edge reaches a successor with inconsistent ownership", span) unless prior == states
      else
        edges[predecessor] = states.dup
        @work << {target, predecessor}
      end
    end

    private def valid(local, span)
      error("E0310", "invalid local #{local}", span) unless local >= 0 && local < @function.locals.size
    end

    private def assign(local, span, states)
      error("E0315", "local assigned more than once", span) unless states[local]? == :uninit; states[local] = :live if states[local]? == :uninit
    end

    private def require_live(local, span, states)
      error("E0301", "use after move, drop, or before initialization", span) unless states[local]? == :live
    end

    private def conflict(local, span, borrows)
      error("E0302", "operation conflicts with active borrow", span) if borrows.values.any? { |pair| pair[0] == local }
    end

    private def error(code, message, span)
      @diagnostics << Alice::Diagnostic.new(code, message, span)
    end
  end
end
