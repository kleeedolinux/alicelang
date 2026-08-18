module Alice
  struct Span
    getter start : Int32
    getter finish : Int32

    def initialize(@start : Int32, @finish : Int32)
    end

    def self.none : Span
      new(0, 0)
    end

    def join(other : Span) : Span
      Span.new(start, other.finish)
    end
  end

  class Diagnostic
    getter code : String
    getter message : String
    getter span : Span
    getter notes : Array(String)

    def initialize(@code : String, @message : String, @span : Span = Span.none, @notes = [] of String)
    end

    def render(source : String) : String
      before = source[0, span.start]? || ""
      line = before.count('\n') + 1
      column = before.size - (before.rindex('\n') || -1)
      "#{code}: #{message} at #{line}:#{column}" + notes.map { |n| "\n  note: #{n}" }.join
    end
  end
end
