module Alice::Frontend
  class Parser
    PRECEDENCE = {TokenKind::EqualEqual => 1, TokenKind::BangEqual => 1, TokenKind::Less => 2, TokenKind::LessEqual => 2, TokenKind::Greater => 2, TokenKind::GreaterEqual => 2, TokenKind::Plus => 3, TokenKind::Minus => 3, TokenKind::Star => 4, TokenKind::Slash => 4}

    def initialize(@tokens : Array(Token))
      @index = 0; @diagnostics = [] of Alice::Diagnostic
    end

    getter diagnostics

    def parse : Program
      declarations = [] of Decl; skip_lines
      until at?(TokenKind::Eof)
        decl = parse_decl
        declarations << decl if decl
        synchronize; skip_lines
      end
      Program.new(declarations)
    end

    private def parse_decl : Decl?
      public = consume(TokenKind::Pub)
      if consume(TokenKind::Fn)
        parse_fn(public)
      elsif consume(TokenKind::Type)
        parse_type(public)
      else
        error("E0100", "expected declaration"); nil
      end
    end

    private def parse_fn(public : Bool) : FnDecl?
      start = previous.span; name = expect_identifier("function name") || return nil
      expect(TokenKind::LParen, "'(' after function name") || return nil; params = [] of Parameter
      unless at?(TokenKind::RParen)
        loop do
          p = expect_identifier("parameter name") || return nil; type_name = nil
          if consume(TokenKind::Colon)
            type_name = expect_identifier("parameter type")
          end
          params << Parameter.new(p.lexeme, type_name.try(&.lexeme), p.span)
          break unless consume(TokenKind::Comma)
        end
      end
      expect(TokenKind::RParen, "')' after parameters") || return nil; return_type = nil
      if consume(TokenKind::Colon)
        return_type = expect_identifier("return type").try(&.lexeme)
      end
      if consume(TokenKind::Assign)
        expr = parse_expression; body = [ExprStmt.new(expr, expr.span)] of Stmt
        return FnDecl.new(name.lexeme, params, return_type, body, public, start.join(expr.span))
      end
      require_line("function body"); body = parse_block; finish = expect(TokenKind::End, "'end' after function") || return nil
      FnDecl.new(name.lexeme, params, return_type, body, public, start.join(finish.span))
    end

    private def parse_type(public : Bool) : TypeDecl?
      start = previous.span; name = expect_identifier("type name") || return nil; require_line("type body"); variants = [] of Variant; skip_lines
      until at?(TokenKind::End) || at?(TokenKind::Eof)
        v = expect_identifier("variant name") || break; fields = [] of String
        if consume(TokenKind::LParen)
          unless at?(TokenKind::RParen)
            loop do
              expect_identifier("field name") || break; expect(TokenKind::Colon, "':' after field name") || break; t = expect_identifier("field type") || break; fields << t.lexeme
              break unless consume(TokenKind::Comma)
            end
          end
          expect(TokenKind::RParen, "')' after fields")
        end
        variants << Variant.new(v.lexeme, fields, v.span); require_line("next variant"); skip_lines
      end
      finish = expect(TokenKind::End, "'end' after type") || return nil; TypeDecl.new(name.lexeme, variants, public, start.join(finish.span))
    end

    private def parse_block : Array(Stmt)
      result = [] of Stmt; skip_lines
      until at?(TokenKind::End) || at?(TokenKind::Else) || at?(TokenKind::Eof)
        result << parse_stmt; require_line("next statement"); skip_lines
      end; result
    end

    private def parse_stmt : Stmt
      if consume(TokenKind::Return)
        value = parse_expression; ReturnStmt.new(value, previous.span.join(value.span))
      else
        mutable = consume(TokenKind::Var); start = previous.span
        if !mutable && at?(TokenKind::Identifier) && lookahead(TokenKind::Assign, 1)
          name = advance; type_name = nil; expect(TokenKind::Assign, "'='"); value = parse_expression; LetStmt.new(name.lexeme, false, type_name, value, name.span.join(value.span))
        elsif mutable
          name = expect_identifier("variable name") || current; type_name = nil; if consume(TokenKind::Colon)
            type_name = expect_identifier("type").try(&.lexeme)
          end; expect(TokenKind::Assign, "'=' after variable") || return ExprStmt.new(NameExpr.new("<error>", start), start); value = parse_expression; LetStmt.new(name.lexeme, true, type_name, value, start.join(value.span))
        else
          expression = parse_expression; ExprStmt.new(expression, expression.span)
        end
      end
    end

    private def parse_expression(min = 0) : Expr
      left = parse_prefix
      while (p = PRECEDENCE[current.kind]?) && p >= min
        op = advance; right = parse_expression(p + 1); left = BinaryExpr.new(left, op.kind, right, left.span.join(right.span))
      end; left
    end

    private def parse_prefix : Expr
      token = advance
      expr = case token.kind
             when TokenKind::Int        then IntExpr.new(token.lexeme.to_i64, token.span)
             when TokenKind::Float      then FloatExpr.new(token.lexeme.to_f64, token.span)
             when TokenKind::String     then StringExpr.new(token.lexeme, token.span)
             when TokenKind::True       then BoolExpr.new(true, token.span)
             when TokenKind::False      then BoolExpr.new(false, token.span)
             when TokenKind::Identifier then NameExpr.new(token.lexeme, token.span)
             when TokenKind::Minus      then value = parse_expression(5); UnaryExpr.new(TokenKind::Minus, value, token.span.join(value.span))
             when TokenKind::LParen     then value = parse_expression; expect(TokenKind::RParen, "')'"); value
             when TokenKind::LBracket   then parse_array(token.span)
             when TokenKind::If         then parse_if(token.span)
             when TokenKind::Match      then parse_match(token.span)
             else                            error("E0101", "expected expression", token.span); NameExpr.new("<error>", token.span)
             end
      while consume(TokenKind::LParen)
        args = [] of Expr; unless at?(TokenKind::RParen)
          loop do
            args << parse_expression; break unless consume(TokenKind::Comma)
          end
        end; close = expect(TokenKind::RParen, "')' after arguments") || previous; expr = CallExpr.new(expr, args, expr.span.join(close.span))
      end; expr
    end

    private def parse_array(start)
      items = [] of Expr; unless at?(TokenKind::RBracket)
        loop do
          items << parse_expression; break unless consume(TokenKind::Comma)
        end
      end; close = expect(TokenKind::RBracket, "']'") || previous; ArrayExpr.new(items, start.join(close.span))
    end

    private def parse_if(start)
      condition = parse_expression; require_line("if body"); then_body = parse_block; else_body = [] of Stmt; if consume(TokenKind::Else)
        require_line("else body"); else_body = parse_block
      end; close = expect(TokenKind::End, "'end' after if") || previous; IfExpr.new(condition, then_body, else_body, start.join(close.span))
    end

    private def parse_match(start)
      subject = parse_expression; require_line("match arms"); skip_lines; arms = [] of MatchArm; until at?(TokenKind::End) || at?(TokenKind::Eof)
        pattern = parse_pattern; expect(TokenKind::FatArrow, "'=>' after pattern") || break; body = parse_expression; arms << MatchArm.new(pattern, body, pattern.span.join(body.span)); require_line("next match arm"); skip_lines
      end; close = expect(TokenKind::End, "'end' after match") || previous; MatchExpr.new(subject, arms, start.join(close.span))
    end

    private def parse_pattern : Pattern
      token = advance
      if token.kind == TokenKind::Underscore
        WildcardPattern.new(token.span)
      elsif [TokenKind::Int, TokenKind::String, TokenKind::True, TokenKind::False].includes?(token.kind)
        LiteralPattern.new(case token.kind
        when TokenKind::Int    then IntExpr.new(token.lexeme.to_i64, token.span)
        when TokenKind::String then StringExpr.new(token.lexeme, token.span)
        when TokenKind::True   then BoolExpr.new(true, token.span)
        else                        BoolExpr.new(false, token.span)
        end, token.span)
      elsif token.kind == TokenKind::Identifier && consume(TokenKind::LParen)
        fields = [] of Pattern; unless at?(TokenKind::RParen)
          loop do
            fields << parse_pattern; break unless consume(TokenKind::Comma)
          end
        end; close = expect(TokenKind::RParen, "')'") || previous; ConstructorPattern.new(token.lexeme, fields, token.span.join(close.span))
      elsif token.kind == TokenKind::Identifier
        NamePattern.new(token.lexeme, token.span)
      else
        error("E0102", "expected pattern", token.span); WildcardPattern.new(token.span)
      end
    end

    private def current
      @tokens[@index]
    end

    private def previous
      @tokens[@index - 1]
    end

    private def advance
      t = current; @index += 1 unless at?(TokenKind::Eof); t
    end

    private def at?(kind)
      current.kind == kind
    end

    private def consume(kind)
      return false unless at?(kind); advance; true
    end

    private def expect(kind, message)
      return advance if at?(kind); error("E0103", "expected #{message}, found #{current.kind}", current.span); nil
    end

    private def expect_identifier(message)
      expect(TokenKind::Identifier, message)
    end

    private def lookahead(kind, offset)
      @tokens[@index + offset]?.try(&.kind) == kind
    end

    private def require_line(context)
      return if consume(TokenKind::Newline) || at?(TokenKind::End) || at?(TokenKind::Else) || at?(TokenKind::Eof); error("E0104", "expected newline before #{context}")
    end

    private def skip_lines
      while at?(TokenKind::Newline)
        advance
      end
    end

    private def synchronize
      until at?(TokenKind::Newline) || at?(TokenKind::End) || at?(TokenKind::Eof)
        advance
      end
    end

    private def error(code, message, span = current.span)
      @diagnostics << Alice::Diagnostic.new(code, message, span)
    end
  end
end
