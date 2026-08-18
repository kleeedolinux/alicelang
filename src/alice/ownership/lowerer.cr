module Alice::Ownership
  class Lowerer
    def initialize(@typed : Alice::Semantic::TypedModule); end

    def lower : Alice::Mir::Module
      functions = @typed.program.declarations.compact_map { |d| d.as?(Alice::Frontend::FnDecl).try { |fn| lower_function(fn) } }
      Alice::Mir::Module.new(functions)
    end

    private def lower_function(fn : Alice::Frontend::FnDecl) : Alice::Mir::Function
      signature = @typed.signatures[fn.name]; locals = [] of Alice::Mir::Local; ids = {} of String => Int32; next_id = 0
      fn.params.each_with_index do |p, index|
        type = signature.parameters[index]
        ids[p.name] = next_id; locals << Alice::Mir::Local.new(next_id, p.name, kind_for(type), true, abi_for(type)); next_id += 1
      end
      if fn.body.size == 1 && (statement = fn.body.first).is_a?(Alice::Frontend::ExprStmt) && (conditional = statement.expression.as?(Alice::Frontend::IfExpr))
        return lower_terminal_if(fn, conditional, ids, locals, signature)
      end
      if index = fn.body.index { |statement|
           statement.is_a?(Alice::Frontend::LetStmt) && (conditional = statement.as(Alice::Frontend::LetStmt).value.as?(Alice::Frontend::IfExpr)) && !(pure_select_arm?(conditional.then_body) && pure_select_arm?(conditional.else_body) && copy_result?(conditional))
         }
        return lower_let_if(fn, index, fn.body[index].as(Alice::Frontend::LetStmt), ids, locals, signature)
      end
      if index = fn.body.index { |statement|
           statement.is_a?(Alice::Frontend::LetStmt) && (match = statement.as(Alice::Frontend::LetStmt).value.as?(Alice::Frontend::MatchExpr)) && boolean_match_cfg?(match) && !(boolean_match_select?(match) && copy_result?(match))
         }
        return lower_let_boolean_match(fn, index, fn.body[index].as(Alice::Frontend::LetStmt), ids, locals, signature)
      end
      block = Alice::Mir::BasicBlock.new(0)
      value = lower_block(fn.body, ids, locals, block, next_id)
      finish(block, value, ids, locals, fn.span) unless block.instructions.last?.is_a?(Alice::Mir::Return)
      Alice::Mir::Function.new(fn.name, locals, [block], signature.modes, abi_for(signature.return_type))
    end

    private def lower_terminal_if(fn, conditional, ids, locals, signature) : Alice::Mir::Function
      entry = Alice::Mir::BasicBlock.new(0, [] of Alice::Mir::Instruction, [1, 2])
      condition = lower_expr(conditional.condition, ids, locals, entry)
      entry.instructions << Alice::Mir::Branch.new(condition, 1, 2, conditional.condition.span)
      then_block = Alice::Mir::BasicBlock.new(1)
      then_ids = ids.dup; then_value = lower_block(conditional.then_body, then_ids, locals, then_block, locals.size); finish(then_block, then_value, then_ids, locals, fn.span) unless then_block.instructions.last?.is_a?(Alice::Mir::Return)
      else_block = Alice::Mir::BasicBlock.new(2)
      else_ids = ids.dup; else_value = lower_block(conditional.else_body, else_ids, locals, else_block, locals.size); finish(else_block, else_value, else_ids, locals, fn.span) unless else_block.instructions.last?.is_a?(Alice::Mir::Return)
      Alice::Mir::Function.new(fn.name, locals, [entry, then_block, else_block], signature.modes, abi_for(signature.return_type))
    end

    # A non-terminal conditional needs real CFG, rather than Select.  Each
    # arm has its own locals and explicitly transfers its result into the
    # binding at the join.  This is the point at which Owned values become
    # impossible to resurrect accidentally on one branch.
    private def lower_let_if(fn, index, binding, ids, locals, signature) : Alice::Mir::Function
      conditional = binding.value.as(Alice::Frontend::IfExpr)
      entry = Alice::Mir::BasicBlock.new(0, [] of Alice::Mir::Instruction, [1, 2])
      lower_block(fn.body[0, index], ids, locals, entry, locals.size) if index > 0
      condition = lower_expr(conditional.condition, ids, locals, entry)
      entry.instructions << Alice::Mir::Branch.new(condition, 1, 2, conditional.condition.span)

      result_type = @typed.expression_types[conditional]? || Alice::Semantic::Type::Unknown
      result = locals.size
      locals << Alice::Mir::Local.new(result, binding.name, kind_for(result_type), false, abi_for(result_type))
      entry_ids = ids.dup
      suffix = fn.body[index + 1, fn.body.size - index - 1]
      keep_names = names_used(suffix)

      then_block = Alice::Mir::BasicBlock.new(1, [] of Alice::Mir::Instruction, [3])
      then_ids = entry_ids.dup
      then_value = lower_block(conditional.then_body, then_ids, locals, then_block, locals.size)
      unless then_block.instructions.last?.is_a?(Alice::Mir::Return)
        cleanup_for_join(then_block, then_value, then_ids, locals, keep_names, conditional.span)
        then_block.instructions << Alice::Mir::Jump.new(3, conditional.span)
      else
        then_block.successors.clear
      end

      else_block = Alice::Mir::BasicBlock.new(2, [] of Alice::Mir::Instruction, [3])
      else_ids = entry_ids.dup
      else_value = lower_block(conditional.else_body, else_ids, locals, else_block, locals.size)
      unless else_block.instructions.last?.is_a?(Alice::Mir::Return)
        cleanup_for_join(else_block, else_value, else_ids, locals, keep_names, conditional.span)
        else_block.instructions << Alice::Mir::Jump.new(3, conditional.span)
      else
        else_block.successors.clear
      end

      join_predecessors = [] of {Int32, Int32}
      join_predecessors << {1, then_value.not_nil!} unless then_block.instructions.last?.is_a?(Alice::Mir::Return)
      join_predecessors << {2, else_value.not_nil!} unless else_block.instructions.last?.is_a?(Alice::Mir::Return)
      join = Alice::Mir::BasicBlock.new(3)
      join.instructions << Alice::Mir::Phi.new(result, join_predecessors, conditional.span) unless join_predecessors.empty?
      ids[binding.name] = result
      value = lower_block(suffix, ids, locals, join, locals.size)
      finish(join, value, ids, locals, fn.span) unless join.instructions.last?.is_a?(Alice::Mir::Return)
      blocks = [entry, then_block, else_block] of Alice::Mir::BasicBlock
      blocks << join unless join_predecessors.empty?
      Alice::Mir::Function.new(fn.name, locals, blocks, signature.modes, abi_for(signature.return_type))
    end

    private def lower_let_boolean_match(fn, index, binding, ids, locals, signature) : Alice::Mir::Function
      match = binding.value.as(Alice::Frontend::MatchExpr)
      true_arm = boolean_arm(match, true).not_nil!
      false_arm = boolean_arm(match, false).not_nil!
      entry = Alice::Mir::BasicBlock.new(0, [] of Alice::Mir::Instruction, [1, 2])
      lower_block(fn.body[0, index], ids, locals, entry, locals.size) if index > 0
      subject = lower_expr(match.subject, ids, locals, entry)
      entry.instructions << Alice::Mir::Branch.new(subject, 1, 2, match.subject.span)

      result_type = @typed.expression_types[match]? || Alice::Semantic::Type::Unknown
      result = locals.size
      locals << Alice::Mir::Local.new(result, binding.name, kind_for(result_type), false, abi_for(result_type))
      entry_ids = ids.dup
      suffix = fn.body[index + 1, fn.body.size - index - 1]
      keep_names = names_used(suffix)

      then_block = Alice::Mir::BasicBlock.new(1, [] of Alice::Mir::Instruction, [3])
      then_ids = entry_ids.dup
      then_value = lower_expr(true_arm.body, then_ids, locals, then_block)
      cleanup_for_join(then_block, then_value, then_ids, locals, keep_names, match.span)
      then_block.instructions << Alice::Mir::Jump.new(3, match.span)

      else_block = Alice::Mir::BasicBlock.new(2, [] of Alice::Mir::Instruction, [3])
      else_ids = entry_ids.dup
      else_value = lower_expr(false_arm.body, else_ids, locals, else_block)
      cleanup_for_join(else_block, else_value, else_ids, locals, keep_names, match.span)
      else_block.instructions << Alice::Mir::Jump.new(3, match.span)

      join = Alice::Mir::BasicBlock.new(3, [Alice::Mir::Phi.new(result, [{1, then_value}, {2, else_value}] of {Int32, Int32}, match.span)] of Alice::Mir::Instruction)
      ids[binding.name] = result
      value = lower_block(suffix, ids, locals, join, locals.size)
      finish(join, value, ids, locals, fn.span) unless join.instructions.last?.is_a?(Alice::Mir::Return)
      Alice::Mir::Function.new(fn.name, locals, [entry, then_block, else_block, join], signature.modes, abi_for(signature.return_type))
    end

    private def finish(block, value, ids, locals, span)
      ids.each do |_, id|
        local = locals[id]
        block.instructions << Alice::Mir::Drop.new(id, span) if !local.parameter && local.kind == Alice::Mir::ValueKind::Owned && id != value
      end
      block.instructions << Alice::Mir::Return.new(value, span)
    end

    private def cleanup_for_join(block, value, ids, locals, keep_names, span)
      ids.each do |name, id|
        local = locals[id]
        next unless local.kind == Alice::Mir::ValueKind::Owned
        next if id == value || keep_names.includes?(name)
        block.instructions << Alice::Mir::Drop.new(id, span)
      end
    end

    private def names_used(statements : Array(Alice::Frontend::Stmt)) : Set(String)
      names = Set(String).new
      statements.each { |statement| collect_names(statement, names) }
      names
    end

    private def collect_names(node : Alice::Frontend::Node, names : Set(String))
      case node
      when Alice::Frontend::NameExpr
        names << node.name
      when Alice::Frontend::CallExpr
        collect_names(node.callee, names); node.arguments.each { |argument| collect_names(argument, names) }
      when Alice::Frontend::UnaryExpr
        collect_names(node.value, names)
      when Alice::Frontend::BinaryExpr
        collect_names(node.left, names); collect_names(node.right, names)
      when Alice::Frontend::ArrayExpr
        node.items.each { |item| collect_names(item, names) }
      when Alice::Frontend::IfExpr
        collect_names(node.condition, names); node.then_body.each { |statement| collect_names(statement, names) }; node.else_body.each { |statement| collect_names(statement, names) }
      when Alice::Frontend::MatchExpr
        collect_names(node.subject, names); node.arms.each { |arm| collect_names(arm.body, names) }
      when Alice::Frontend::LetStmt
        collect_names(node.value, names)
      when Alice::Frontend::ExprStmt
        collect_names(node.expression, names)
      when Alice::Frontend::ReturnStmt
        collect_names(node.value, names)
      end
    end

    private def lower_block(body, ids, locals, block, next_id) : Int32?
      last = nil.as(Int32?)
      body.each_with_index do |stmt, index|
        case stmt
        when Alice::Frontend::LetStmt
          id = locals.size; ids[stmt.name] = id; type = @typed.expression_types[stmt.value]? || Alice::Semantic::Type::Unknown; locals << Alice::Mir::Local.new(id, stmt.name, kind_for(type), false, abi_for(type)); source = lower_expr(stmt.value, ids, locals, block)
          if locals[source].kind == Alice::Mir::ValueKind::Owned
            block.instructions << Alice::Mir::Move.new(source, id, stmt.span)
          else
            block.instructions << Alice::Mir::Assign.new(id, "local#{source}", stmt.span)
          end
          last = id
        when Alice::Frontend::ExprStmt then last = lower_expr(stmt.expression, ids, locals, block)
        when Alice::Frontend::ReturnStmt
          if index < body.size - 1
            value = lower_expr(stmt.value, ids, locals, block)
            finish(block, value, ids, locals, stmt.span)
            return value
          end
          last = lower_expr(stmt.value, ids, locals, block)
        end
      end; last
    end

    private def lower_expr(expr, ids, locals, block) : Int32
      case expr
      when Alice::Frontend::NameExpr
        ids[expr.name]? || fresh("error", locals)
      when Alice::Frontend::CallExpr
        args = expr.arguments.map { |arg| lower_expr(arg, ids, locals, block) }; callee = expr.callee.as?(Alice::Frontend::NameExpr).try(&.name) || "<dynamic>"; modes = @typed.signatures[callee]?.try(&.modes) || Array.new(args.size, Alice::Semantic::ParameterMode::BorrowRead)
        args.each_with_index do |arg, i|
          mode = modes[i]? || Alice::Semantic::ParameterMode::BorrowRead
          if mode == Alice::Semantic::ParameterMode::BorrowRead || mode == Alice::Semantic::ParameterMode::BorrowWrite
            reference = fresh_borrow(locals); block.instructions << Alice::Mir::Borrow.new(arg, reference, mode == Alice::Semantic::ParameterMode::BorrowWrite ? Alice::Mir::BorrowKind::Write : Alice::Mir::BorrowKind::Read, expr.span); block.instructions << Alice::Mir::EndBorrow.new(reference, expr.span)
          end
        end
        destination = fresh("call", locals, @typed.signatures[callee]?.try(&.return_type) || Alice::Semantic::Type::Unknown); block.instructions << Alice::Mir::Call.new(callee, args, modes, destination, expr.span); destination
      when Alice::Frontend::IfExpr
        if pure_select_arm?(expr.then_body) && pure_select_arm?(expr.else_body)
          condition = lower_expr(expr.condition, ids, locals, block)
          then_value = lower_expr(expr.then_body.first.as(Alice::Frontend::ExprStmt).expression, ids, locals, block)
          else_value = lower_expr(expr.else_body.first.as(Alice::Frontend::ExprStmt).expression, ids, locals, block)
          target = fresh("select", locals, @typed.expression_types[expr]? || Alice::Semantic::Type::Unknown)
          block.instructions << Alice::Mir::Select.new(target, condition, then_value, else_value, expr.span)
          target
        else
          block.instructions << Alice::Mir::Unsupported.new("if expression", expr.span)
          fresh("unreachable", locals)
        end
      when Alice::Frontend::MatchExpr
        if boolean_match_select?(expr)
          condition = lower_expr(expr.subject, ids, locals, block)
          true_arm = expr.arms.find { |arm| arm.pattern.as?(Alice::Frontend::LiteralPattern).try(&.value).as?(Alice::Frontend::BoolExpr).try(&.value) == true }.not_nil!
          false_arm = expr.arms.find { |arm| arm.pattern.as?(Alice::Frontend::LiteralPattern).try(&.value).as?(Alice::Frontend::BoolExpr).try(&.value) == false }.not_nil!
          then_value = lower_expr(true_arm.body, ids, locals, block)
          else_value = lower_expr(false_arm.body, ids, locals, block)
          target = fresh("match_select", locals, @typed.expression_types[expr]? || Alice::Semantic::Type::Unknown)
          block.instructions << Alice::Mir::Select.new(target, condition, then_value, else_value, expr.span)
          target
        else
          block.instructions << Alice::Mir::Unsupported.new("match expression", expr.span)
          fresh("unreachable", locals)
        end
      else
        id = fresh("literal", locals, @typed.expression_types[expr]? || Alice::Semantic::Type::Unknown); block.instructions << Alice::Mir::Assign.new(id, expr.class.name, expr.span); id
      end
    end

    private def fresh(name, locals, type = Alice::Semantic::Type::Unknown) : Int32
      id = locals.size; locals << Alice::Mir::Local.new(id, name, kind_for(type), false, abi_for(type)); id
    end

    private def fresh_borrow(locals) : Int32
      id = locals.size
      locals << Alice::Mir::Local.new(id, "borrow", Alice::Mir::ValueKind::Copy, false, Alice::Mir::AbiType::Handle)
      id
    end

    private def pure_select_arm?(body : Array(Alice::Frontend::Stmt)) : Bool
      return false unless body.size == 1
      expression = body.first.as?(Alice::Frontend::ExprStmt).try(&.expression)
      expression.is_a?(Alice::Frontend::IntExpr) || expression.is_a?(Alice::Frontend::FloatExpr) || expression.is_a?(Alice::Frontend::BoolExpr) || expression.is_a?(Alice::Frontend::NameExpr)
    end

    private def copy_result?(expr : Alice::Frontend::Expr) : Bool
      kind_for(@typed.expression_types[expr]? || Alice::Semantic::Type::Unknown) == Alice::Mir::ValueKind::Copy
    end

    private def boolean_match_select?(expr : Alice::Frontend::MatchExpr) : Bool
      return false unless expr.arms.size == 2
      booleans = expr.arms.compact_map { |arm| arm.pattern.as?(Alice::Frontend::LiteralPattern).try(&.value).as?(Alice::Frontend::BoolExpr).try(&.value) }
      booleans.size == 2 && booleans.includes?(false) && booleans.includes?(true) && expr.arms.all? { |arm| arm.body.is_a?(Alice::Frontend::IntExpr) || arm.body.is_a?(Alice::Frontend::FloatExpr) || arm.body.is_a?(Alice::Frontend::BoolExpr) || arm.body.is_a?(Alice::Frontend::NameExpr) }
    end

    private def boolean_match_cfg?(expr : Alice::Frontend::MatchExpr) : Bool
      expr.arms.size == 2 && !boolean_arm(expr, true).nil? && !boolean_arm(expr, false).nil?
    end

    private def boolean_arm(expr : Alice::Frontend::MatchExpr, value : Bool) : Alice::Frontend::MatchArm?
      expr.arms.find { |arm| arm.pattern.as?(Alice::Frontend::LiteralPattern).try(&.value).as?(Alice::Frontend::BoolExpr).try(&.value) == value }
    end

    private def kind_for(type)
      type.copy? ? Alice::Mir::ValueKind::Copy : Alice::Mir::ValueKind::Owned
    end

    private def abi_for(type)
      return Alice::Mir::AbiType::Unit if type == Alice::Semantic::Type::Unit
      return Alice::Mir::AbiType::Bool if type == Alice::Semantic::Type::Bool
      return Alice::Mir::AbiType::I64 if type == Alice::Semantic::Type::Int
      return Alice::Mir::AbiType::F64 if type == Alice::Semantic::Type::Float
      return Alice::Mir::AbiType::String if type == Alice::Semantic::Type::String
      Alice::Mir::AbiType::Aggregate
    end
  end
end
