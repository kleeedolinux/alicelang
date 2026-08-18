module Alice::Packages
  class Manifest
    getter name : String
    getter version : String
    getter dependencies : Hash(String, String)

    def initialize(@name, @version, @dependencies = {} of String => String); end

    def self.read(path : String) : Manifest
      parse(File.read(path))
    end

    def self.parse(content : String) : Manifest
      section = ""; name = ""; version = ""; dependencies = {} of String => String
      content.each_line do |line|
        text = line.strip; next if text.empty? || text.starts_with?("#")
        if text.starts_with?("[") && text.ends_with?("]")
          section = text[1...-1]; next
        end
        key, raw = text.split("=", 2).map(&.strip); value = raw.strip.gsub(/\A"|"\z/, "")
        if section == "package"
          name = value if key == "name"; version = value if key == "version"
        elsif section == "dependencies"
          dependencies[key.gsub(/\A"|"\z/, "")] = value
        end
      end
      raise "alice.toml needs package.name" if name.empty?; raise "alice.toml needs package.version" if version.empty?
      new(name, version, dependencies)
    end
  end

  class Resolved
    getter name : String; getter version : String; getter digest : String; getter source : String

    def initialize(@name, @version, @digest, @source); end
  end

  class Resolver
    def resolve(root : String) : Array(Resolved)
      result = [] of Resolved; visiting = Set(String).new; visited = Set(String).new
      visit(File.expand_path(root), result, visiting, visited)
      result.group_by(&.name).each do |name, matches|
        versions = matches.map(&.version).uniq
        raise "dependency version conflict for #{name}: #{versions.join(", ")}" if versions.size > 1
      end
      result.sort_by(&.name)
    end

    private def visit(path, result, visiting, visited)
      manifest_path = File.join(path, "alice.toml"); manifest = Manifest.read(manifest_path); identity = "#{manifest.name}@#{manifest.version}"
      raise "dependency cycle: #{identity}" if visiting.includes?(identity); return if visited.includes?(identity)
      visiting << identity
      manifest.dependencies.each do |name, source|
        unless source.starts_with?("path:")
          raise "only local path dependencies are supported before registry transport: #{name}"
        end
        child = File.expand_path(source[5..], path)
        child_manifest = Manifest.read(File.join(child, "alice.toml"))
        raise "dependency key #{name} does not match package #{child_manifest.name}" unless name == child_manifest.name
        visit(child, result, visiting, visited)
      end
      digest = digest_tree(path)
      result << Resolved.new(manifest.name, manifest.version, digest, path); visiting.delete(identity); visited << identity
    end

    private def digest_tree(path : String) : String
      files = [File.join(path, "alice.toml")] + Dir.glob(File.join(path, "src", "**", "*")).select { |entry| File.file?(entry) }
      canonical = files.sort.map { |file| relative = file.sub(path + "/", ""); "#{relative}\0#{Digest::SHA256.hexdigest(File.read(file))}\n" }.join
      Digest::SHA256.hexdigest(canonical)
    end
  end

  module Lockfile
    def self.write(path : String, packages : Array(Resolved))
      content = packages.sort_by(&.name).map { |p| "[[package]]\nname = \"#{p.name}\"\nversion = \"#{p.version}\"\nsource = \"#{p.source}\"\ndigest = \"#{p.digest}\"\n" }.join("\n")
      File.write(path, content)
    end

    def self.verify(root : String) : Bool
      path = File.join(root, "alice.lock")
      return false unless File.exists?(path)
      expected = parse(path)
      actual = Resolver.new.resolve(root).map { |package| {package.name, package.version, package.source, package.digest} }.sort
      expected.sort == actual
    rescue
      false
    end

    private def self.parse(path : String) : Array({String, String, String, String})
      records = [] of {String, String, String, String}; fields = {} of String => String
      File.each_line(path) do |line|
        text = line.strip
        if text == "[[package]]"
          records << {fields["name"], fields["version"], fields["source"], fields["digest"]} unless fields.empty?
          fields = {} of String => String
        elsif parts = text.split("=", 2)
          fields[parts[0].strip] = parts[1].strip.gsub(/\A"|"\z/, "") if parts.size == 2
        end
      end
      records << {fields["name"], fields["version"], fields["source"], fields["digest"]} unless fields.empty?
      records
    end
  end

  module Bundle
    MAGIC = "ALB1\n"

    def self.create(root : String, output : String)
      manifest = Manifest.read(File.join(root, "alice.toml")); entries = {"manifest.toml" => File.read(File.join(root, "alice.toml"))} of String => String
      Dir.glob(File.join(root, "src", "**", "*")).sort.each { |path| entries[path.sub(root + "/", "")] = File.read(path) if File.file?(path) }
      interface = compile_interface(root, manifest.name)
      entries["interface.ali"] = interface.canonical
      checksums = entries.to_a.sort_by(&.[0]).map { |name, content| "#{Digest::SHA256.hexdigest(content)}  #{name}" }.join("\n") + "\n"; entries["checksums.txt"] = checksums
      File.open(output, "w") do |file|
        file << MAGIC; file << "name=#{manifest.name}\nversion=#{manifest.version}\ninterface_digest=#{interface.digest}\nentries=#{entries.size}\n\n"
        entries.to_a.sort_by(&.[0]).each { |name, content| file << "#{name.bytesize}:#{content.bytesize}\n" << name << content }
      end
    end

    private def self.compile_interface(root : String, package_name : String) : Alice::Semantic::Interface
      declarations = [] of Alice::Frontend::Decl
      Dir.glob(File.join(root, "src", "**", "*.alice")).sort.each do |path|
        source = File.read(path); lexer = Alice::Frontend::Lexer.new(source); parser = Alice::Frontend::Parser.new(lexer.lex); program = parser.parse
        raise "cannot bundle #{path}: #{lexer.diagnostics.first?.try(&.message) || parser.diagnostics.first?.try(&.message)}" unless lexer.diagnostics.empty? && parser.diagnostics.empty?
        declarations.concat(program.declarations)
      end
      typed = Alice::Semantic::Analyzer.new(Alice::Frontend::Program.new(declarations)).analyze
      Alice::Semantic::Interface.from_typed(package_name, typed)
    end

    def self.entries(path : String) : Hash(String, String)
      data = File.read(path); raise "not an ALB bundle" unless data.starts_with?(MAGIC); offset = data.index("\n\n", MAGIC.bytesize) || raise "invalid ALB header"; cursor = offset + 2; result = {} of String => String
      while cursor < data.bytesize
        newline = data.index('\n', cursor) || raise "invalid ALB entry"; sizes = data[cursor...newline].split(":").map(&.to_i); cursor = newline + 1; name = data.byte_slice(cursor, sizes[0]); cursor += sizes[0]; content = data.byte_slice(cursor, sizes[1]); cursor += sizes[1]; result[name] = content
      end; result
    end

    def self.verify(path : String) : Bool
      data = File.read(path)
      archive = entries(path); checksums = archive["checksums.txt"]? || return false
      expected = checksums.lines.each_with_object({} of String => String) do |line, result|
        digest, name = line.strip.split("  ", 2)
        result[name] = digest if name
      end
      header_digest = data[/^interface_digest=([^\n]+)$/m, 1]
      header_name = data[/^name=([^\n]+)$/m, 1]; header_version = data[/^version=([^\n]+)$/m, 1]
      manifest = Manifest.parse(archive["manifest.toml"])
      expected.all? { |name, digest| name != "checksums.txt" && archive[name]? && Digest::SHA256.hexdigest(archive[name]) == digest } && expected.size == archive.size - 1 && header_digest == Digest::SHA256.hexdigest(archive["interface.ali"]) && header_name == manifest.name && header_version == manifest.version
    rescue
      false
    end
  end
end
