module Alice::Frontend
  enum TokenKind
    Eof; Newline; Identifier; Int; Float; String; True; False
    Fn; Type; Match; If; Else; End; Var; Const; Return; Pub
    LParen; RParen; LBracket; RBracket; Comma; Colon; Dot; Assign; FatArrow
    Plus; Minus; Star; Slash; EqualEqual; BangEqual; Less; LessEqual; Greater; GreaterEqual
    Question; Pipe; Underscore
  end

  struct Token
    getter kind : TokenKind
    getter lexeme : String
    getter span : Alice::Span

    def initialize(@kind : TokenKind, @lexeme : String, @span : Alice::Span); end
  end
end
