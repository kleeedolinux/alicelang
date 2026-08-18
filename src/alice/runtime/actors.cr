module Alice::Runtime
  class Actor
    getter id : UInt64
    getter inbox : Array(Alice::Interop::ForeignHandle | String)

    def initialize(@id)
      @inbox = [] of Alice::Interop::ForeignHandle | String
    end

    def send(message : Alice::Interop::ForeignHandle | String)
      if message.is_a?(Alice::Interop::ForeignHandle)
        message.assert_live
      end
      @inbox << message
    end

    def receive : Alice::Interop::ForeignHandle | String | Nil
      @inbox.shift?
    end
  end
end
