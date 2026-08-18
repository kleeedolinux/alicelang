module Alice::Interop
  enum HandleOwnership
    Borrowed; Owned; Shared
  end

  class ForeignError < Exception
    getter kind : String; getter detail : String

    def initialize(@kind, @detail)
      super("#{kind}: #{detail}")
    end
  end

  class ForeignHandle
    getter bridge : String; getter ownership : HandleOwnership; getter payload : UInt64
    getter released : Bool

    def initialize(@bridge, @payload, @ownership = HandleOwnership::Owned)
      @released = false
    end

    def release
      raise ForeignError.new("lifecycle", "handle already released") if @released; @released = true
    end

    def assert_live
      raise ForeignError.new("lifecycle", "handle used after release") if @released
    end
  end

  class CFunction
    getter library : String; getter name : String; getter argument_ownership : Array(HandleOwnership); getter return_ownership : HandleOwnership

    def initialize(@library, @name, @argument_ownership, @return_ownership); end

    def validate_call(arguments : Array(ForeignHandle))
      raise ForeignError.new("c", "#{name} expects #{argument_ownership.size} arguments") unless arguments.size == argument_ownership.size
      arguments.each(&.assert_live)
    end
  end

  class JavaVm
    getter classpath : Array(String); getter options : Array(String); getter running : Bool

    def initialize(@classpath, @options)
      @running = true
    end

    def shutdown
      @running = false
    end

    def handle(payload : UInt64) : ForeignHandle
      raise ForeignError.new("java", "JVM is shut down") unless @running; ForeignHandle.new("java", payload, HandleOwnership::Owned)
    end
  end

  class PythonRuntime
    getter version : String; getter gil_owner : UInt64?

    def initialize(@version)
      @running = true; @gil_owner = nil
    end

    def acquire_gil(thread : UInt64)
      raise ForeignError.new("python", "runtime finalized") unless @running; raise ForeignError.new("python", "GIL held by another thread") if @gil_owner && @gil_owner != thread; @gil_owner = thread
    end

    def release_gil(thread : UInt64)
      raise ForeignError.new("python", "GIL is not owned by this thread") unless @gil_owner == thread; @gil_owner = nil
    end

    def handle(payload : UInt64, thread : UInt64) : ForeignHandle
      acquire_gil(thread) unless @gil_owner == thread; ForeignHandle.new("python", payload, HandleOwnership::Owned)
    end

    def finalize
      raise ForeignError.new("python", "cannot finalize while GIL is held") if @gil_owner; @running = false
    end
  end

  class BeamClient
    getter schema_version : String

    def initialize(@schema_version)
      @sequence = 0_u64
    end

    def encode(method : String, payload : String) : String
      @sequence += 1; "#{schema_version}|#{@sequence}|#{method.bytesize}:#{method}#{payload.bytesize}:#{payload}"
    end

    def decode(message : String) : {UInt64, String, String}
      version, sequence, rest = message.split("|", 3); raise ForeignError.new("beam", "schema mismatch") unless version == schema_version; method_length, rest = rest.split(":", 2); method = rest.byte_slice(0, method_length.to_i); payload_length, payload = rest.byte_slice(method_length.to_i, rest.bytesize - method_length.to_i).split(":", 2); raise ForeignError.new("beam", "invalid payload") unless payload.bytesize == payload_length.to_i; {sequence.to_u64, method, payload}
    end
  end
end
