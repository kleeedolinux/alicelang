module Alice::Semantic
  class Analyzer
    def initialize(@program : Alice::Frontend::Program)
      @diagnostics = [] of Alice::Diagnostic
      @signatures = {} of String => FunctionSignature
      @expr_types = {} of Alice::Frontend::Expr => Type
      @variants = {} of String => VariantSignature
      @type_names = Set(String).new
    end

    getter diagnostics

    def analyze : TypedModule
      collect_declarations
      @program.declarations.each { |d| check_function(d) if d.is_a?(Alice::Frontend::FnDecl) }
      TypedModule.new(@program, @signatures, @expr_types, @variants)
    end

    private def collect_declarations
      @program.declarations.each do |decl|
        next unless decl.is_a?(Alice::Frontend::TypeDecl)
        if @type_names.includes?(decl.name)
          error("E0202", "duplicate type #{decl.name}", decl.span)
        else
          @type_names << decl.name
        end
      end
      @program.declarations.each do |decl|
        case decl
        when Alice::Frontend::FnDecl
          if @signatures.has_key?(decl.name)
            error("E0201", "duplicate function #{decl.name}", decl.span); next
          end
          params = decl.params.map { |p| type_from(p.type_name, p.span) }
          ret = type_from(decl.return_type, decl.span)
          if decl.public && (decl.params.any? { |p| p.type_name.nil? } || decl.return_type.nil?)
            error("E0217", "public function #{decl.name} requires explicit parameter and return types", decl.span)
          end
          @signatures[decl.name] = FunctionSignature.new(decl.name, params, ret, Array.new(params.size, ParameterMode::BorrowRead), decl.public)
        when Alice::Frontend::TypeDecl
          decl.variants.each do |variant|
            if @variants.has_key?(variant.name)
              error("E0202", "duplicate variant #{variant.name}", variant.span)
            else
              fields = variant.fields.map { |field| type_from(field, variant.span) }
              @variants[variant.name] = VariantSignature.new(Type.named(decl.name), variant.name, fields)
            end
          end
        end
      end
    end

    private def check_function(fn : Alice::Frontend::FnDecl)
      environment = {} of String => Type
      fn.params.each_with_index do |p, index|
        if environment.has_key?(p.name)
          error("E0203", "duplicate parameter #{p.name}", p.span)
        else
          environment[p.name] = @signatures[fn.name].parameters[index]
        end
      end
      result = check_block(fn.body, environment)
      signature = @signatures[fn.name]
      modes = infer_modes(fn, signature.parameters)
      if signature.return_type != Type::Unknown && result != Type::Unknown && signature.return_type != result
        error("E0204", "function #{fn.name} returns #{result}, expected #{signature.return_type}", fn.span)
      elsif signature.return_type == Type::Unknown
        @signatures[fn.name] = FunctionSignature.new(fn.name, signature.parameters, result, modes, signature.public)
      else
        @signatures[fn.name] = FunctionSignature.new(fn.name, signature.parameters, signature.return_type, modes, signature.public)
      end
    end

    private def infer_modes(fn : Alice::Frontend::FnDecl, parameters : Array(Type)) : Array(ParameterMode)
      moved = Set(String).new
      fn.body.each { |stmt| collect_names(stmt, moved) }
      fn.params.each_with_index.map do |parameter, index|
        # The current source language has no explicit parameter ownership
        # annotation.  Treat every use of a non-copy parameter as consuming
        # until a later borrow analysis can prove otherwise; this keeps the
        # frozen public ABI conservative rather than silently borrowing a
        # value that MIR moves through a return or Phi.
        moved.includes?(parameter.name) && ![Type::Int, Type::Float, Type::Bool].includes?(parameters[index]) ? ParameterMode::Move : ParameterMode::BorrowRead
      end.to_a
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

    private def check_block(body : Array(Alice::Frontend::Stmt), env : Hash(String, Type)) : Type
      result = Type::Unit
      body.each do |stmt|
        case stmt
        when Alice::Frontend::LetStmt
          value = check_expr(stmt.value, env); declared = type_from(stmt.type_name, stmt.span)
          if declared != Type::Unknown && value != Type::Unknown && declared != value
            error("E0205", "binding #{stmt.name} has #{value}, expected #{declared}", stmt.span)
          end
          if env.has_key?(stmt.name)
            error("E0206", "duplicate binding #{stmt.name}", stmt.span)
          else
            env[stmt.name] = declared == Type::Unknown ? value : declared
          end
          result = Type::Unit
        when Alice::Frontend::ExprStmt   then result = check_expr(stmt.expression, env)
        when Alice::Frontend::ReturnStmt then result = check_expr(stmt.value, env)
        end
      end; result
    end

    private def check_expr(expr : Alice::Frontend::Expr, env : Hash(String, Type)) : Type
      result = case expr
               when Alice::Frontend::IntExpr    then Type::Int
               when Alice::Frontend::FloatExpr  then Type::Float
               when Alice::Frontend::StringExpr then Type::String
               when Alice::Frontend::BoolExpr   then Type::Bool
               when Alice::Frontend::NameExpr
                 env[expr.name]? || begin
                   error("E0207", "unknown name #{expr.name}", expr.span); Type::Unknown
                 end
               when Alice::Frontend::ArrayExpr
                 expr.items.each { |item| check_expr(item, env) }; Type::Unknown
               when Alice::Frontend::UnaryExpr
                 inner = check_expr(expr.value, env); inner == Type::Int || inner == Type::Float ? inner : begin
                   error("E0208", "unary minus requires a number", expr.span); Type::Unknown
                 end
               when Alice::Frontend::BinaryExpr
                 left = check_expr(expr.left, env); right = check_expr(expr.right, env)
                 case expr.operator
                 when Alice::Frontend::TokenKind::Plus, Alice::Frontend::TokenKind::Minus, Alice::Frontend::TokenKind::Star, Alice::Frontend::TokenKind::Slash
                   if left == right && (left == Type::Int || left == Type::Float)
                     left
                   else
                     error("E0209", "operator requires matching numeric operands", expr.span); Type::Unknown
                   end
                 else
                   if left != Type::Unknown && right != Type::Unknown && left != right
                     error("E0210", "comparison uses incompatible types", expr.span)
                   end; Type::Bool
                 end
               when Alice::Frontend::CallExpr
                 if (callee = expr.callee.as?(Alice::Frontend::NameExpr)) && (variant = @variants[callee.name]?)
                   error("E0211", "#{variant.name} expects #{variant.fields.size} arguments", expr.span) unless variant.fields.size == expr.arguments.size
                   expr.arguments.each_with_index do |arg, i|
                     got = check_expr(arg, env); expected = variant.fields[i]?
                     if expected && expected != Type::Unknown && got != Type::Unknown && got != expected
                       error("E0212", "argument #{i + 1} to #{variant.name} has #{got}, expected #{expected}", arg.span)
                     end
                   end
                   variant.parent
                 elsif (callee = expr.callee.as?(Alice::Frontend::NameExpr)) && (sig = @signatures[callee.name]?)
                   if sig.parameters.size != expr.arguments.size
                     error("E0211", "#{sig.name} expects #{sig.parameters.size} arguments", expr.span)
                   end
                   expr.arguments.each_with_index do |arg, i|
                     got = check_expr(arg, env); expected = sig.parameters[i]?
                     if expected && expected != Type::Unknown && got != Type::Unknown && got != expected
                       error("E0212", "argument #{i + 1} to #{sig.name} has #{got}, expected #{expected}", arg.span)
                     end
                   end; sig.return_type
                 else
                   error("E0213", "call target is not a known function", expr.span); Type::Unknown
                 end
               when Alice::Frontend::IfExpr
                 condition = check_expr(expr.condition, env); error("E0214", "if condition must be Bool", expr.condition.span) unless condition == Type::Bool || condition == Type::Unknown
                 a = check_block(expr.then_body, env.dup); b = expr.else_body.empty? ? Type::Unit : check_block(expr.else_body, env.dup)
                 a == b ? a : Type::Unknown
               when Alice::Frontend::MatchExpr
                 subject = check_expr(expr.subject, env); check_match(expr, env, subject)
               else Type::Unknown
               end
      @expr_types[expr] = result; result
    end

    private def check_match(expr : Alice::Frontend::MatchExpr, env : Hash(String, Type), subject : Type) : Type
      wildcard = expr.arms.any? { |arm| arm.pattern.is_a?(Alice::Frontend::WildcardPattern) || arm.pattern.is_a?(Alice::Frontend::NamePattern) }
      if !wildcard && subject.named?
        present = expr.arms.compact_map { |arm| arm.pattern.as?(Alice::Frontend::ConstructorPattern).try(&.name) }.to_set
        missing = @variants.values.select { |variant| variant.parent == subject }.map(&.name).reject { |name| present.includes?(name) }
        error("E0215", "non-exhaustive match; missing #{missing.join(", ")}", expr.span) unless missing.empty?
      end
      types = expr.arms.map do |arm|
        nested = env.dup; bind_pattern(arm.pattern, nested, subject); check_expr(arm.body, nested)
      end
      types.uniq.size == 1 ? (types.first? || Type::Unit) : Type::Unknown
    end

    private def bind_pattern(pattern : Alice::Frontend::Pattern, env : Hash(String, Type), expected = Type::Unknown)
      case pattern
      when Alice::Frontend::NamePattern
        env[pattern.name] = expected
      when Alice::Frontend::LiteralPattern
        actual = check_expr(pattern.value, env)
        error("E0212", "pattern has #{actual}, expected #{expected}", pattern.span) if expected != Type::Unknown && actual != expected
      when Alice::Frontend::ConstructorPattern
        variant = @variants[pattern.name]?
        if variant.nil? || (expected != Type::Unknown && variant.parent != expected)
          error("E0212", "#{pattern.name} is not a variant of #{expected}", pattern.span)
        else
          error("E0211", "#{pattern.name} expects #{variant.fields.size} fields", pattern.span) unless pattern.fields.size == variant.fields.size
          pattern.fields.each_with_index { |field, index| bind_pattern(field, env, variant.fields[index]? || Type::Unknown) }
        end
      end
    end

    private def type_from(name : String?, span : Alice::Span) : Type
      return Type::Unknown unless name
      builtin = {"Unit" => Type::Unit, "Bool" => Type::Bool, "Int" => Type::Int, "Float" => Type::Float, "String" => Type::String}[name]?
      builtin || (@type_names.includes?(name) ? Type.named(name) : begin
        error("E0216", "unknown type #{name}", span); Type::Unknown
      end)
    end

    private def error(code, message, span)
      @diagnostics << Alice::Diagnostic.new(code, message, span)
    end
  end
end
