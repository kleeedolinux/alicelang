module Alice::Driver
  def self.run
    command = ARGV.shift? || "help"
    case command
    when "resolve"
      root = ARGV.shift? || "."; packages = Alice::Packages::Resolver.new.resolve(root); Alice::Packages::Lockfile.write(File.join(root, "alice.lock"), packages); puts "locked #{packages.size} package(s)"
    when "bundle"
      root = ARGV.shift? || "."; output = ARGV.shift? || File.join(root, "#{Alice::Packages::Manifest.read(File.join(root, "alice.toml")).name.gsub("/", "-")}.alb"); Alice::Packages::Bundle.create(root, output); puts "bundled #{output}"
    when "check-lock"
      root = ARGV.shift? || "."
      abort "lockfile does not match resolved source graph" unless Alice::Packages::Lockfile.verify(root)
      puts "lockfile verified"
    when "verify-bundle"
      path = ARGV.shift? || abort "usage: alice verify-bundle <archive.alb>"
      abort "invalid bundle: #{path}" unless Alice::Packages::Bundle.verify(path)
      puts "verified #{path}"
    when "parse", "check", "mir"
      path = ARGV.shift? || abort "usage: alice #{command} <file>"
      source = File.read(path); lexer = Alice::Frontend::Lexer.new(source); tokens = lexer.lex; parser = Alice::Frontend::Parser.new(tokens); program = parser.parse
      diagnostics = lexer.diagnostics + parser.diagnostics
      if diagnostics.empty?
        if command == "parse"
          puts "parsed #{program.declarations.size} declarations"
        else
          analyzer = Alice::Semantic::Analyzer.new(program); typed = analyzer.analyze; diagnostics += analyzer.diagnostics
          if diagnostics.empty?
            mir = Alice::Ownership::Lowerer.new(typed).lower
            mir.functions.each { |function| verifier = Alice::Mir::Verifier.new(function); verifier.verify; diagnostics += verifier.diagnostics }
            command == "mir" ? print_mir(mir) : puts("checked #{mir.functions.size} function(s)") if diagnostics.empty?
          end
        end
      end
      unless diagnostics.empty?
        diagnostics.each { |d| STDERR.puts d.render(source) }; exit 1
      end
    else
      puts "Alice #{Alice::VERSION}\ncommands: parse, check, mir, resolve, bundle, check-lock, verify-bundle"
    end
  end

  private def self.print_mir(module_ : Alice::Mir::Module)
    module_.functions.each do |fn|
      puts "fn #{fn.name} modes=[#{fn.parameter_modes.join(", ")}]"
      fn.blocks.each { |block| block.instructions.each { |instruction| puts "  #{instruction.class.name.split("::").last}" } }
    end
  end
end
