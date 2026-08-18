module Alice::Semantic
  class Interface
    getter package_name : String
    getter functions : Array(FunctionSignature)

    def initialize(@package_name, @functions); end

    def canonical : String
      (["alice-interface = 1", "package = #{package_name}"] + functions.sort_by(&.name).map { |sig| "fn #{sig.name}(#{sig.parameters.join(",")}) -> #{sig.return_type} modes=#{sig.modes.join(",")}" }).join("\n") + "\n"
    end

    def digest : String
      Digest::SHA256.hexdigest(canonical)
    end

    def self.from_typed(package_name : String, typed : TypedModule) : Interface
      new(package_name, typed.signatures.values.select(&.public))
    end
  end
end
