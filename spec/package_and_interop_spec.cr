require "./spec_helper"

describe "Alice package and interop pre-LLVM layers" do
  it "resolves local dependency graphs, locks them, and produces deterministic ALB archives" do
    root = File.join(Dir.tempdir, "alice-package-#{Random.rand(1_000_000)}")
    library_path = File.join(root, "lib")
    Dir.mkdir_p(File.join(library_path, "src")); Dir.mkdir_p(File.join(root, "src"))
    File.write(File.join(library_path, "alice.toml"), "[package]\nname = \"acme/lib\"\nversion = \"1.0.0\"\n")
    File.write(File.join(library_path, "src", "lib.alice"), "pub fn answer(): Int = 42\n")
    File.write(File.join(root, "alice.toml"), "[package]\nname = \"acme/app\"\nversion = \"1.0.0\"\n[dependencies]\n\"acme/lib\" = \"path:lib\"\n")
    resolved = Alice::Packages::Resolver.new.resolve(root); resolved.map(&.name).should eq(["acme/app", "acme/lib"])
    Alice::Packages::Lockfile.write(File.join(root, "alice.lock"), resolved); File.read(File.join(root, "alice.lock")).should contain("acme/lib")
    Alice::Packages::Lockfile.verify(root).should be_true
    original_digest = resolved.find { |package| package.name == "acme/lib" }.not_nil!.digest
    File.write(File.join(library_path, "src", "lib.alice"), "pub fn answer(): Int = 7\n")
    Alice::Packages::Resolver.new.resolve(root).find { |package| package.name == "acme/lib" }.not_nil!.digest.should_not eq(original_digest)
    Alice::Packages::Lockfile.verify(root).should be_false
    File.write(File.join(library_path, "src", "lib.alice"), "pub fn answer(): Int = 42\n")
    first = File.join(root, "a.alb"); second = File.join(root, "b.alb"); Alice::Packages::Bundle.create(library_path, first); Alice::Packages::Bundle.create(library_path, second)
    File.read(first).should eq(File.read(second)); Alice::Packages::Bundle.entries(first).keys.should contain("checksums.txt")
    Alice::Packages::Bundle.entries(first)["interface.ali"].should contain("fn answer() -> Int")
    Alice::Packages::Bundle.verify(first).should be_true
    tampered = File.join(root, "tampered.alb"); File.write(tampered, File.read(first).sub("answer", "answer!")); Alice::Packages::Bundle.verify(tampered).should be_false
    File.write(tampered, File.read(first).sub("interface_digest=", "interface_digest=x")); Alice::Packages::Bundle.verify(tampered).should be_false
    File.write(tampered, File.read(first).sub("name=acme/lib", "name=acme/fake")); Alice::Packages::Bundle.verify(tampered).should be_false
  ensure
    FileUtils.rm_rf(root) if root
  end
  it "enforces foreign handle, JVM, CPython GIL, and BEAM protocol lifecycles" do
    handle = Alice::Interop::ForeignHandle.new("c", 1_u64); handle.release; expect_raises(Alice::Interop::ForeignError) { handle.assert_live }
    vm = Alice::Interop::JavaVm.new(["tool.jar"], [] of String); vm.shutdown; expect_raises(Alice::Interop::ForeignError) { vm.handle(1_u64) }
    python = Alice::Interop::PythonRuntime.new("3.12"); python.acquire_gil(1_u64); expect_raises(Alice::Interop::ForeignError) { python.acquire_gil(2_u64) }; python.release_gil(1_u64); python.finalize
    beam = Alice::Interop::BeamClient.new("v1"); sequence, method, payload = beam.decode(beam.encode("sum", "[1,2]")); sequence.should eq(1_u64); method.should eq("sum"); payload.should eq("[1,2]")
  end
  it "rejects conflicting versions of one package identity" do
    root = File.join(Dir.tempdir, "alice-conflict-#{Random.rand(1_000_000)}")
    first = File.join(root, "first"); second = File.join(root, "second"); old = File.join(root, "old")
    [second, old].each_with_index do |path, index|
      Dir.mkdir_p(path); File.write(File.join(path, "alice.toml"), "[package]\nname = \"acme/shared\"\nversion = \"#{index + 1}.0.0\"\n")
    end
    Dir.mkdir_p(first)
    resolver = Alice::Packages::Resolver.new
    File.write(File.join(first, "alice.toml"), "[package]\nname = \"acme/first\"\nversion = \"1.0.0\"\n[dependencies]\n\"acme/shared\" = \"path:../old\"\n")
    File.write(File.join(root, "alice.toml"), "[package]\nname = \"acme/root\"\nversion = \"1.0.0\"\n[dependencies]\n\"acme/first\" = \"path:first\"\n\"acme/shared\" = \"path:second\"\n")
    expect_raises(Exception, /version conflict/) { resolver.resolve(root) }
  ensure
    FileUtils.rm_rf(root) if root
  end
  it "builds and runs the pure-C embedding ABI fixture" do
    root = File.expand_path("..", __DIR__); output = File.join(Dir.tempdir, "alice-embed-#{Random.rand(1_000_000)}")
    result = Process.run("cc", ["-std=c11", "-Wall", "-Werror", "-Isrc/alice/runtime/embed", "src/alice/runtime/embed/alice_runtime.c", "tests/integration/embed_runtime.c", "-o", output], chdir: root, output: Process::Redirect::Pipe, error: Process::Redirect::Pipe)
    result.success?.should be_true
    Process.run(output).success?.should be_true
  ensure
    File.delete(output) if output && File.exists?(output)
  end
  it "models actor isolation as an ownership-changing MIR operation" do
    span = Alice::Span.none
    locals = [Alice::Mir::Local.new(0, "actor", Alice::Mir::ValueKind::Shared, false), Alice::Mir::Local.new(1, "message", Alice::Mir::ValueKind::Owned, false)]
    block = Alice::Mir::BasicBlock.new(0, [Alice::Mir::ActorSend.new(0, 1, span), Alice::Mir::Return.new(1, span)] of Alice::Mir::Instruction)
    verifier = Alice::Mir::Verifier.new(Alice::Mir::Function.new("send", locals, [block], [] of Alice::Semantic::ParameterMode))
    verifier.verify.should be_false
    verifier.diagnostics.map(&.code).should contain("E0301")
  end
  it "records consuming foreign-handle ownership in MIR" do
    span = Alice::Span.none
    locals = [Alice::Mir::Local.new(0, "handle", Alice::Mir::ValueKind::Owned, true, Alice::Mir::AbiType::Handle)]
    block = Alice::Mir::BasicBlock.new(0, [Alice::Mir::ForeignCall.new("c", "free_handle", [0], [Alice::Semantic::ParameterMode::Move], nil, span), Alice::Mir::Return.new(0, span)] of Alice::Mir::Instruction)
    verifier = Alice::Mir::Verifier.new(Alice::Mir::Function.new("bad_ffi", locals, [block], [] of Alice::Semantic::ParameterMode))
    verifier.verify.should be_false
    verifier.diagnostics.map(&.code).should contain("E0301")
  end
end
