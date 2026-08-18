require "./spec_helper"

private def compile(source : String)
  lexer = Alice::Frontend::Lexer.new(source); parser = Alice::Frontend::Parser.new(lexer.lex); program = parser.parse
  analyzer = Alice::Semantic::Analyzer.new(program); typed = analyzer.analyze; mir = Alice::Ownership::Lowerer.new(typed).lower
  {lexer.diagnostics + parser.diagnostics + analyzer.diagnostics, typed, mir}
end

describe "Alice front end through MIR" do
  it "parses Pratt precedence and block expressions" do
    errors, _, _ = compile("fn calculate(): Int\n  1 + 2 * 3\nend\n")
    errors.should be_empty
  end
  it "checks unknown names" do
    errors, _, _ = compile("fn bad(): Int\n  missing\nend\n")
    errors.map(&.code).should contain("E0207")
  end
  it "moves owned temporaries into bindings and emits complete cleanup" do
    errors, _, mir = compile("fn greeting(): String\n  message = \"Alice\"\n  message\nend\n")
    errors.should be_empty
    function = mir.functions.first
    function.blocks.first.instructions.any?(&.is_a?(Alice::Mir::Move)).should be_true
    Alice::Mir::Verifier.new(function).verify.should be_true
  end
  it "lowers early return with cleanup and never evaluates unreachable source" do
    errors, _, mir = compile("fn unsafe(): String\n  return \"first\"\n  \"second\"\nend\n")
    errors.should be_empty
    verifier = Alice::Mir::Verifier.new(mir.functions.first)
    verifier.verify.should be_true
    mir.functions.first.blocks.first.instructions.count(&.is_a?(Alice::Mir::Assign)).should eq(1)
  end
  it "requires exported interfaces to be fully typed" do
    errors, _, _ = compile("pub fn visible(value)\n  value\nend\n")
    errors.map(&.code).should contain("E0217")
  end
  it "freezes a consuming parameter mode in MIR" do
    errors, typed, mir = compile("fn take(value: String): String\n  return value\nend\nfn use(value: String): String\n  take(value)\nend\n")
    errors.should be_empty
    typed.signatures["take"].modes.should eq([Alice::Semantic::ParameterMode::Move])
    verifier = Alice::Mir::Verifier.new(mir.functions.last); verifier.verify.should be_true
    mir.functions.last.locals.first.abi_type.should eq(Alice::Mir::AbiType::String)
    mir.functions.last.locals.first.kind.should eq(Alice::Mir::ValueKind::Owned)
  end
  it "rejects use after a consuming call" do
    errors, _, mir = compile("fn take(value: String): String\n  return value\nend\nfn bad(value: String): String\n  take(value)\n  value\nend\n")
    errors.should be_empty
    verifier = Alice::Mir::Verifier.new(mir.functions.last); verifier.verify.should be_false
    verifier.diagnostics.map(&.code).should contain("E0301")
  end
  it "parses sum-type patterns and reports non-exhaustive matches" do
    errors, _, _ = compile("type Shape\n  Circle(radius: Float)\n  Point\nend\nfn area(value: Shape): Int\n  match value\n    Circle(radius) => 1\n  end\nend\n")
    errors.map(&.code).should contain("E0215")
  end
  it "rejects a drop while a read borrow is live" do
    span = Alice::Span.none
    locals = [Alice::Mir::Local.new(0, "text", Alice::Mir::ValueKind::Owned, false), Alice::Mir::Local.new(1, "view", Alice::Mir::ValueKind::Copy, false)]
    block = Alice::Mir::BasicBlock.new(0, [Alice::Mir::Borrow.new(0, 1, Alice::Mir::BorrowKind::Read, span), Alice::Mir::Drop.new(0, span), Alice::Mir::Return.new(nil, span)] of Alice::Mir::Instruction)
    verifier = Alice::Mir::Verifier.new(Alice::Mir::Function.new("bad", locals, [block], [] of Alice::Semantic::ParameterMode))
    verifier.verify.should be_false
    verifier.diagnostics.map(&.code).should contain("E0302")
  end
  it "rejects owning borrow references and incomplete call ownership metadata" do
    span = Alice::Span.none
    locals = [
      Alice::Mir::Local.new(0, "text", Alice::Mir::ValueKind::Owned, true, Alice::Mir::AbiType::String),
      Alice::Mir::Local.new(1, "reference", Alice::Mir::ValueKind::Owned, false, Alice::Mir::AbiType::Handle),
    ]
    malformed_borrow = Alice::Mir::BasicBlock.new(0, [Alice::Mir::Borrow.new(0, 1, Alice::Mir::BorrowKind::Read, span), Alice::Mir::EndBorrow.new(1, span), Alice::Mir::Return.new(0, span)] of Alice::Mir::Instruction)
    empty_modes = [] of Alice::Semantic::ParameterMode
    borrow_verifier = Alice::Mir::Verifier.new(Alice::Mir::Function.new("bad_borrow", locals, [malformed_borrow], empty_modes, Alice::Mir::AbiType::String))
    borrow_verifier.verify.should be_false
    borrow_verifier.diagnostics.map(&.code).should contain("E0319")
    bad_call = Alice::Mir::BasicBlock.new(0, [Alice::Mir::Call.new("consume", [0], [] of Alice::Semantic::ParameterMode, nil, span), Alice::Mir::Return.new(0, span)] of Alice::Mir::Instruction)
    call_verifier = Alice::Mir::Verifier.new(Alice::Mir::Function.new("bad_call", [locals[0]], [bad_call], empty_modes, Alice::Mir::AbiType::String))
    call_verifier.verify.should be_false
    call_verifier.diagnostics.map(&.code).should contain("E0311")
  end
  it "rejects every unsafe MIR exit and uninitialized use before LLVM sees it" do
    span = Alice::Span.none
    locals = [Alice::Mir::Local.new(0, "resource", Alice::Mir::ValueKind::Owned, false), Alice::Mir::Local.new(1, "result", Alice::Mir::ValueKind::Copy, false)]
    block = Alice::Mir::BasicBlock.new(0, [Alice::Mir::Assign.new(1, "1", span), Alice::Mir::Return.new(1, span)] of Alice::Mir::Instruction)
    verifier = Alice::Mir::Verifier.new(Alice::Mir::Function.new("leak", locals, [block], [] of Alice::Semantic::ParameterMode))
    verifier.verify.should be_true
    bad = Alice::Mir::BasicBlock.new(0, [Alice::Mir::Return.new(0, span), Alice::Mir::Assign.new(1, "late", span)] of Alice::Mir::Instruction)
    rejected = Alice::Mir::Verifier.new(Alice::Mir::Function.new("bad", locals, [bad], [] of Alice::Semantic::ParameterMode))
    rejected.verify.should be_false
    rejected.diagnostics.map(&.code).should contain("E0301")
    rejected.diagnostics.map(&.code).should contain("E0312")
  end
  it "lowers a terminal if to explicit, cleanup-checked CFG" do
    errors, _, mir = compile("fn choose(flag: Bool): Int\n  if flag\n    1\n  else\n    2\n  end\nend\n")
    errors.should be_empty
    verifier = Alice::Mir::Verifier.new(mir.functions.first)
    verifier.verify.should be_true
    mir.functions.first.blocks.size.should eq(3)
  end
  it "lowers pure copy-valued if expressions to checked Select MIR" do
    errors, _, mir = compile("fn choose(flag: Bool): Int\n  value = if flag\n    1\n  else\n    2\n  end\n  value\nend\n")
    errors.should be_empty
    verifier = Alice::Mir::Verifier.new(mir.functions.first)
    verifier.verify.should be_true
    mir.functions.first.blocks.first.instructions.any?(&.is_a?(Alice::Mir::Select)).should be_true
  end
  it "lowers owned conditional results through a checked ownership Phi" do
    errors, _, mir = compile("fn choose(flag: Bool, left: String, right: String): String\n  chosen = if flag\n    left\n  else\n    right\n  end\n  chosen\nend\n")
    errors.should be_empty
    verifier = Alice::Mir::Verifier.new(mir.functions.first)
    verifier.verify.should be_true
    mir.functions.first.blocks.last.instructions.first.should be_a(Alice::Mir::Phi)
  end
  it "moves effectful owned conditional arms through CFG before continuing" do
    errors, _, mir = compile("fn make(): String\n  \"Alice\"\nend\nfn choose(flag: Bool): String\n  chosen = if flag\n    make()\n  else\n    make()\n  end\n  chosen\nend\n")
    errors.should be_empty
    function = mir.functions.last
    function.blocks.size.should eq(4)
    function.blocks.last.instructions.first.should be_a(Alice::Mir::Phi)
    Alice::Mir::Verifier.new(function).verify.should be_true
  end
  it "moves effectful owned Boolean match arms through the same checked CFG" do
    errors, _, mir = compile("fn make(): String\n  \"Alice\"\nend\nfn choose(flag: Bool): String\n  chosen = match flag\n    true => make()\n    false => make()\n  end\n  chosen\nend\n")
    errors.should be_empty
    function = mir.functions.last
    function.blocks.size.should eq(4)
    function.blocks.last.instructions.first.should be_a(Alice::Mir::Phi)
    Alice::Mir::Verifier.new(function).verify.should be_true
  end
  it "lowers pure Boolean match arms to checked Select MIR" do
    errors, _, mir = compile("fn choose(flag: Bool): Int\n  value = match flag\n    true => 1\n    false => 2\n  end\n  value\nend\n")
    errors.should be_empty
    verifier = Alice::Mir::Verifier.new(mir.functions.first)
    verifier.verify.should be_true
    mir.functions.first.blocks.first.instructions.any?(&.is_a?(Alice::Mir::Select)).should be_true
  end
  it "does not resurrect a moved parameter on a CFG successor" do
    span = Alice::Span.none
    locals = [Alice::Mir::Local.new(0, "value", Alice::Mir::ValueKind::Owned, true), Alice::Mir::Local.new(1, "flag", Alice::Mir::ValueKind::Copy, true)]
    entry = Alice::Mir::BasicBlock.new(0, [Alice::Mir::Call.new("take", [0], [Alice::Semantic::ParameterMode::Move], nil, span), Alice::Mir::Branch.new(1, 1, 2, span)] of Alice::Mir::Instruction, [1, 2])
    left = Alice::Mir::BasicBlock.new(1, [Alice::Mir::Return.new(0, span)] of Alice::Mir::Instruction)
    right = Alice::Mir::BasicBlock.new(2, [Alice::Mir::Return.new(0, span)] of Alice::Mir::Instruction)
    verifier = Alice::Mir::Verifier.new(Alice::Mir::Function.new("bad_branch", locals, [entry, left, right], [] of Alice::Semantic::ParameterMode))
    verifier.verify.should be_false
    verifier.diagnostics.map(&.code).should contain("E0301")
  end
  it "rejects divergent ownership states at a control-flow join" do
    span = Alice::Span.none
    locals = [Alice::Mir::Local.new(0, "value", Alice::Mir::ValueKind::Owned, true), Alice::Mir::Local.new(1, "flag", Alice::Mir::ValueKind::Copy, true)]
    entry = Alice::Mir::BasicBlock.new(0, [Alice::Mir::Branch.new(1, 1, 2, span)] of Alice::Mir::Instruction, [1, 2])
    moved = Alice::Mir::BasicBlock.new(1, [Alice::Mir::Call.new("take", [0], [Alice::Semantic::ParameterMode::Move], nil, span), Alice::Mir::Branch.new(1, 3, 3, span)] of Alice::Mir::Instruction, [3, 3])
    kept = Alice::Mir::BasicBlock.new(2, [Alice::Mir::Branch.new(1, 3, 3, span)] of Alice::Mir::Instruction, [3, 3])
    join = Alice::Mir::BasicBlock.new(3, [Alice::Mir::Return.new(1, span)] of Alice::Mir::Instruction)
    verifier = Alice::Mir::Verifier.new(Alice::Mir::Function.new("bad_join", locals, [entry, moved, kept, join], [] of Alice::Semantic::ParameterMode))
    verifier.verify.should be_false
    verifier.diagnostics.map(&.code).should contain("E0317")
  end
  it "rejects MIR operations with incompatible LLVM-facing ABI layouts" do
    span = Alice::Span.none
    locals = [Alice::Mir::Local.new(0, "text", Alice::Mir::ValueKind::Owned, true, Alice::Mir::AbiType::String), Alice::Mir::Local.new(1, "number", Alice::Mir::ValueKind::Copy, false, Alice::Mir::AbiType::I64)]
    block = Alice::Mir::BasicBlock.new(0, [Alice::Mir::Move.new(0, 1, span), Alice::Mir::Return.new(0, span)] of Alice::Mir::Instruction)
    verifier = Alice::Mir::Verifier.new(Alice::Mir::Function.new("bad_layout", locals, [block], [] of Alice::Semantic::ParameterMode))
    verifier.verify.should be_false
    verifier.diagnostics.map(&.code).should contain("E0319")
  end
  it "rejects malformed and representation-changing ownership Phi nodes" do
    span = Alice::Span.none
    locals = [
      Alice::Mir::Local.new(0, "left", Alice::Mir::ValueKind::Owned, true, Alice::Mir::AbiType::String),
      Alice::Mir::Local.new(1, "right", Alice::Mir::ValueKind::Owned, true, Alice::Mir::AbiType::String),
      Alice::Mir::Local.new(2, "flag", Alice::Mir::ValueKind::Copy, true, Alice::Mir::AbiType::Bool),
      Alice::Mir::Local.new(3, "result", Alice::Mir::ValueKind::Copy, false, Alice::Mir::AbiType::I64),
    ]
    entry = Alice::Mir::BasicBlock.new(0, [Alice::Mir::Branch.new(2, 1, 2, span)] of Alice::Mir::Instruction, [1, 2])
    left = Alice::Mir::BasicBlock.new(1, [Alice::Mir::Jump.new(3, span)] of Alice::Mir::Instruction, [3])
    right = Alice::Mir::BasicBlock.new(2, [Alice::Mir::Jump.new(3, span)] of Alice::Mir::Instruction, [3])
    join = Alice::Mir::BasicBlock.new(3, [Alice::Mir::Phi.new(3, [{1, 0}] of {Int32, Int32}, span), Alice::Mir::Return.new(3, span)] of Alice::Mir::Instruction)
    modes = [] of Alice::Semantic::ParameterMode
    verifier = Alice::Mir::Verifier.new(Alice::Mir::Function.new("bad_phi", locals, [entry, left, right, join], modes, Alice::Mir::AbiType::I64))
    verifier.verify.should be_false
    verifier.diagnostics.map(&.code).should contain("E0310")
    verifier.diagnostics.map(&.code).should contain("E0319")
  end
  it "consumes owned aggregate fields and rejects unchecked field projection" do
    span = Alice::Span.none
    locals = [
      Alice::Mir::Local.new(0, "field", Alice::Mir::ValueKind::Owned, true, Alice::Mir::AbiType::String),
      Alice::Mir::Local.new(1, "record", Alice::Mir::ValueKind::Owned, false, Alice::Mir::AbiType::Aggregate),
    ]
    aggregate = Alice::Mir::BasicBlock.new(0, [Alice::Mir::Aggregate.new(1, [0], span), Alice::Mir::Return.new(0, span)] of Alice::Mir::Instruction)
    modes = [] of Alice::Semantic::ParameterMode
    aggregate_verifier = Alice::Mir::Verifier.new(Alice::Mir::Function.new("double_owner", locals, [aggregate], modes, Alice::Mir::AbiType::String))
    aggregate_verifier.verify.should be_false
    aggregate_verifier.diagnostics.map(&.code).should contain("E0301")
    projection = Alice::Mir::BasicBlock.new(0, [Alice::Mir::Project.new(1, 0, 0, span), Alice::Mir::Return.new(1, span)] of Alice::Mir::Instruction)
    projection_verifier = Alice::Mir::Verifier.new(Alice::Mir::Function.new("project", locals, [projection], modes, Alice::Mir::AbiType::Aggregate))
    projection_verifier.verify.should be_false
    projection_verifier.diagnostics.map(&.code).should contain("E0320")
  end
  it "requires every return to match the frozen function ABI" do
    span = Alice::Span.none
    locals = [Alice::Mir::Local.new(0, "text", Alice::Mir::ValueKind::Owned, true, Alice::Mir::AbiType::String)]
    block = Alice::Mir::BasicBlock.new(0, [Alice::Mir::Return.new(0, span)] of Alice::Mir::Instruction)
    modes = [] of Alice::Semantic::ParameterMode
    verifier = Alice::Mir::Verifier.new(Alice::Mir::Function.new("bad_return", locals, [block], modes, Alice::Mir::AbiType::I64))
    verifier.verify.should be_false
    verifier.diagnostics.map(&.code).should contain("E0321")
  end
end
