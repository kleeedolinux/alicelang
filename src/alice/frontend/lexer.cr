module Alice::Frontend
  class Lexer
    KEYWORDS = {
      "fn" => TokenKind::Fn, "type" => TokenKind::Type, "match" => TokenKind::Match,
      "if" => TokenKind::If, "else" => TokenKind::Else, "end" => TokenKind::End,
      "var" => TokenKind::Var, "const" => TokenKind::Const, "return" => TokenKind::Return,
      "pub" => TokenKind::Pub, "true" => TokenKind::True, "false" => TokenKind::False,
    }

    def initialize(@source : String)
      @index = 0; @diagnostics = [] of Alice::Diagnostic
    end

    getter diagnostics

    def lex : Array(Token)
      tokens = [] of Token
      while @index < @source.bytesize
        start = @index; c = current
        case c
        when ' ', '\t', '\r' then advance
        when '\n'            then advance; tokens << token(TokenKind::Newline, start)
        when '#'
          while @index < @source.bytesize && current != '\n'
            advance
          end
        when 'a'..'z', 'A'..'Z'
          while @index < @source.bytesize && (current.alphanumeric? || current == '_')
            advance
          end
          text = @source.byte_slice(start, @index - start); kind = KEYWORDS[text]? || (text == "_" ? TokenKind::Underscore : TokenKind::Identifier)
          tokens << Token.new(kind, text, Alice::Span.new(start, @index))
        when '_'
          advance; tokens << token(TokenKind::Underscore, start)
        when '0'..'9'
          while @index < @source.bytesize && current.number?
            advance
          end
          kind = TokenKind::Int
          if @index < @source.bytesize && current == '.' && peek.number?
            advance; while @index < @source.bytesize && current.number?
              advance
            end; kind = TokenKind::Float
          end
          tokens << Token.new(kind, @source.byte_slice(start, @index - start), Alice::Span.new(start, @index))
        when '"'
          advance
          while @index < @source.bytesize && current != '"' && current != '\n'
            advance
          end
          if @index == @source.bytesize || current != '"'
            @diagnostics << Alice::Diagnostic.new("E0001", "unterminated string", Alice::Span.new(start, @index))
          else
            advance; tokens << Token.new(TokenKind::String, @source.byte_slice(start + 1, @index - start - 2), Alice::Span.new(start, @index))
          end
        else
          advance
          kind = case c
                 when '(' then TokenKind::LParen
                 when ')' then TokenKind::RParen
                 when '[' then TokenKind::LBracket
                 when ']' then TokenKind::RBracket
                 when ',' then TokenKind::Comma
                 when ':' then TokenKind::Colon
                 when '.' then TokenKind::Dot
                 when '+' then TokenKind::Plus
                 when '-' then TokenKind::Minus
                 when '*' then TokenKind::Star
                 when '/' then TokenKind::Slash
                 when '?' then TokenKind::Question
                 when '|' then TokenKind::Pipe
                 when '='
                   if current == '='
                     advance; TokenKind::EqualEqual
                   elsif current == '>'
                     advance; TokenKind::FatArrow
                   else
                     TokenKind::Assign
                   end
                 when '!' then if current == '='
                   advance; TokenKind::BangEqual
                 else
                   nil
                 end
                 when '<' then if current == '='
                   advance; TokenKind::LessEqual
                 else
                   TokenKind::Less
                 end
                 when '>' then if current == '='
                   advance; TokenKind::GreaterEqual
                 else
                   TokenKind::Greater
                 end
                 else nil
                 end
          if kind
            tokens << Token.new(kind, @source.byte_slice(start, @index - start), Alice::Span.new(start, @index))
          else
            @diagnostics << Alice::Diagnostic.new("E0002", "unexpected character #{c}", Alice::Span.new(start, @index))
          end
        end
      end
      tokens << Token.new(TokenKind::Eof, "", Alice::Span.new(@index, @index)); tokens
    end

    private def current : Char
      @source.byte_at(@index).chr
    end

    private def peek : Char
      @index + 1 < @source.bytesize ? @source.byte_at(@index + 1).chr : '\0'
    end

    private def advance
      @index += 1
    end

    private def token(kind, start)
      Token.new(kind, @source.byte_slice(start, @index - start), Alice::Span.new(start, @index))
    end
  end
end
