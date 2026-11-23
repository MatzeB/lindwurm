use llparse::llvm_ir::{
    DataLayout, FunctionId, InstructionId, IntegerConstantFold, IntegerFlags, Module, Opcode, Type,
    ValueId, ValueKind,
};
use llparse::llvm_passes::{
    LoopStageOutcome, analyze_affine_recurrences, form_lcssa, lower_scalar_geps, run_lsr_stages,
    simplify_loop, x86_default_data_layout,
};
use llparse::{llvm_parse, llvm_print};

fn function(module: &Module) -> FunctionId {
    module.functions().find(|(_, f)| !f.declaration).unwrap().0
}
fn block(module: &Module, name: &str) -> llparse::llvm_ir::BlockId {
    module
        .function(function(module))
        .unwrap()
        .blocks()
        .iter()
        .copied()
        .find(|&b| module.name(module.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
fn value(module: &Module, name: &str) -> ValueId {
    module
        .values()
        .find(|(id, v)| {
            matches!(
                v.kind,
                ValueKind::Instruction(_) | ValueKind::Argument { .. } | ValueKind::Block(_)
            ) && module.name(*id).unwrap() == Some(name)
        })
        .unwrap()
        .0
}
fn instruction(module: &Module, name: &str) -> InstructionId {
    let ValueKind::Instruction(id) = module.value(value(module, name)).unwrap().kind else {
        panic!("expected instruction")
    };
    id
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn normalized(mut module: Module) -> String {
    let locals: Vec<_> = module
        .values()
        .filter(|(_, v)| {
            matches!(
                v.kind,
                ValueKind::Argument { .. } | ValueKind::Block(_) | ValueKind::Instruction(_)
            )
        })
        .map(|(id, _)| id)
        .collect();
    for id in locals {
        module.set_name(id, None).unwrap();
    }
    stable(&module)
}
// These fixtures exercise the counter/address pattern subpipeline. The default
// general driver has separate entry-point and execution coverage.
fn reduce_patterns(module: &mut Module) -> llparse::llvm_passes::LsrPipelineReport {
    let f = function(module);
    let layout = DataLayout::for_module_with_default(module, x86_default_data_layout());
    run_lsr_stages(module, f, &layout).unwrap()
}
fn lower(module: &mut Module) -> bool {
    let layout = DataLayout::for_module_with_default(module, x86_default_data_layout());
    let f = function(module);
    lower_scalar_geps(module, f, &layout).unwrap()
}
fn golden(module: Module, expected: &str) {
    assert_eq!(
        normalized(module),
        normalized(llvm_parse::parse(expected).unwrap())
    );
}
fn countdown(source: &str, expected: &str) {
    let mut module = llvm_parse::parse(source).unwrap();
    let report = reduce_patterns(&mut module);
    assert!(report.changed());
    assert!(report.loops.iter().any(|l| l.countdown_reduced));
    assert!(!reduce_patterns(&mut module).changed());
    golden(module, expected);
}

#[test]
fn loop_free_first_stage_matches_python_no_change() {
    let source = "define i32 @choose(i1 %c, i32 %x) {\nentry:\n  br i1 %c, label %yes, label %no\nyes:\n  br label %exit\nno:\n  br label %exit\nexit:\n  %r = phi i32 [%x, %yes], [0, %no]\n  ret i32 %r\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let before = stable(&module);
    let report = reduce_patterns(&mut module);
    assert!(!report.changed());
    assert!(report.loops.is_empty());
    assert_eq!(stable(&module), before);
}

#[test]
fn reachable_loop_is_reported_instead_of_silently_skipped() {
    let source = "define void @f() {\nentry:\n  br label %loop\nloop:\n  br label %loop\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let before = stable(&module);
    let report = reduce_patterns(&mut module);
    assert!(!report.changed());
    assert_eq!(report.loops.len(), 1);
    assert_eq!(report.loops[0].outcome, LoopStageOutcome::PreparedOnly);
    assert_eq!(stable(&module), before);
}

#[test]
fn unreachable_cycle_does_not_block_first_stage() {
    let source = "define void @f() {\nentry:\n  ret void\ndead:\n  br label %dead\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let before = stable(&module);
    let report = reduce_patterns(&mut module);
    assert!(!report.changed());
    assert!(report.loops.is_empty());
    assert_eq!(stable(&module), before);
}

#[test]
fn simple_count_up_loop_becomes_countdown() {
    countdown(
        include_str!("../fixtures/strength_reduce_countdown.ll"),
        include_str!("../fixtures/python_passes/countdown.ll"),
    );
}

#[test]
fn two_block_count_up_loop_becomes_countdown() {
    countdown(
        include_str!("../fixtures/strength_reduce_two_block_countdown.ll"),
        include_str!("../fixtures/python_passes/two_block_countdown.ll"),
    );
}

#[test]
fn branching_entry_countdown_splits_preheader_then_rewrites() {
    countdown(
        include_str!("../fixtures/strength_reduce_branching_countdown.ll"),
        include_str!("../fixtures/python_passes/branching_countdown.ll"),
    );
}

#[test]
fn countdown_rewrites_each_distance_user() {
    countdown(
        include_str!("../fixtures/strength_reduce_two_calls.ll"),
        include_str!("../fixtures/python_passes/two_calls.ll"),
    );
}

#[test]
fn countdown_supports_narrow_integer_widths() {
    for (source, expected) in [
        (
            include_str!("../fixtures/strength_reduce_countdown_i16.ll"),
            include_str!("../fixtures/python_passes/countdown_i16.ll"),
        ),
        (
            include_str!("../fixtures/strength_reduce_countdown_i32.ll"),
            include_str!("../fixtures/python_passes/countdown_i32.ll"),
        ),
    ] {
        countdown(source, expected);
    }
}

#[test]
fn local_use_rewrite_uses_handles_and_preserves_inline_assembly() {
    let source = "define i64 @f(i64 %x) {\nentry:\n  %z = add i64 %x, 1\n  %a = add i64 %z, 2\n  %ab = add i64 %a, 3\n  call void asm sideeffect \"literal %a\", \"\"()\n  ret i64 %a\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let a = value(&module, "a");
    let z = value(&module, "z");
    let before = stable(&module);
    let mut other = Module::new();
    let foreign = other.add_integer_constant(Type::Integer(64), 1).unwrap();
    assert!(module.replace_all_uses(a, foreign).is_err());
    assert_eq!(stable(&module), before);
    let bad_type = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    assert!(module.replace_all_uses(a, bad_type).is_err());
    assert_eq!(stable(&module), before);
    assert_eq!(module.value_uses(a).unwrap().len(), 2);
    module.replace_all_uses(a, z).unwrap();
    assert!(module.value_uses(a).unwrap().is_empty());
    let printed = stable(&module);
    assert!(printed.contains("%a = add i64 %z, 2"));
    assert!(printed.contains("%ab = add i64 %z, 3"));
    assert!(printed.contains("literal %a"));
    assert!(printed.contains("ret i64 %z"));
}

#[test]
fn simple_scalar_gep_is_prepared_inside_loop() {
    let source = include_str!("../fixtures/strength_reduce_gep_loop.ll");
    let mut module = llvm_parse::parse(source).unwrap();
    assert!(lower(&mut module));
    assert!(!lower(&mut module));
    let printed = stable(&module);
    assert!(printed.contains("%gep.prep.0 = mul i64 %i, 4"));
    assert!(printed.contains("%a = getelementptr i8, ptr %p, i64 %gep.prep.0"));
}

#[test]
fn narrow_inbounds_gep_sign_extends_before_scaling() {
    let source = include_str!("../fixtures/strength_reduce_gep_flags.ll");
    let mut module = llvm_parse::parse(source).unwrap();
    assert!(lower(&mut module));
    assert!(!lower(&mut module));
    let printed = stable(&module);
    assert!(printed.contains("%gep.prep.0 = sext i32 %i to i64"));
    assert!(printed.contains("%gep.prep.1 = mul nsw i64 %gep.prep.0, 8"));
    assert!(printed.contains("%a = getelementptr i8, ptr %p, i64 %gep.prep.1"));
}

#[test]
fn aggregate_gep_combines_struct_and_array_offsets() {
    let source = include_str!("../fixtures/strength_reduce_aggregate_gep.ll");
    let mut module = llvm_parse::parse(source).unwrap();
    assert!(lower(&mut module));
    assert!(!lower(&mut module));
    let printed = stable(&module);
    assert!(printed.contains("%gep.prep.0 = mul i64 %i, 40"));
    assert!(printed.contains("%gep.prep.1 = getelementptr i8, ptr %p, i64 %gep.prep.0"));
    assert!(printed.contains("%a = getelementptr i8, ptr %gep.prep.1, i64 24"));
}

#[test]
fn scalar_gep_stage_rewrites_constant_expression_operands() {
    let source = "@a = global [4 x i64] zeroinitializer\ndefine ptr @f() {\nentry:\n  %q = getelementptr i8, ptr getelementptr inbounds ([4 x i64], ptr @a, i64 0, i64 2), i64 1\n  ret ptr %q\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    assert!(lower(&mut module));
    assert!(!lower(&mut module));
    let printed = stable(&module);
    assert!(
        printed.contains("%q = getelementptr i8, ptr getelementptr (i8, ptr @a, i64 16), i64 1")
    );
}

#[test]
fn aggregate_gep_keeps_two_variable_terms_in_order() {
    let source = include_str!("../fixtures/strength_reduce_two_indices.ll");
    let mut module = llvm_parse::parse(source).unwrap();
    assert!(lower(&mut module));
    assert!(!lower(&mut module));
    let printed = stable(&module);
    assert!(printed.contains("%gep.prep.0 = mul i64 %i, 24"));
    assert!(printed.contains("%gep.prep.2 = mul i64 %j, 4"));
    assert!(printed.contains("%a = getelementptr i8, ptr %gep.prep.1, i64 %gep.prep.2"));
}

#[test]
fn gep_preparation_keeps_names_unique_across_instructions() {
    let source = include_str!("../fixtures/strength_reduce_gep_loop.ll").replace(
        "  store i32 1, ptr %a",
        "  %b = getelementptr i64, ptr %p, i64 %i\n  store i32 1, ptr %a\n  store i64 2, ptr %b",
    );
    let mut module = llvm_parse::parse(&source).unwrap();
    assert!(lower(&mut module));
    assert!(!lower(&mut module));
    let printed = stable(&module);
    assert!(printed.contains("%gep.prep.0 = mul i64 %i, 4"));
    assert!(printed.contains("%gep.prep.2 = mul i64 %i, 8"));
}

#[test]
fn zero_offset_gep_chain_uses_its_original_base() {
    let source = include_str!("../fixtures/strength_reduce_zero_gep.ll");
    let mut module = llvm_parse::parse(source).unwrap();
    assert!(lower(&mut module));
    assert!(!lower(&mut module));
    let printed = stable(&module);
    assert!(!printed.contains("getelementptr"));
    assert!(printed.contains("store i32 1, ptr %p"));
}

#[test]
fn zero_offset_gep_can_alias_a_global() {
    let source = format!(
        "@g = global i32 0\n{}",
        include_str!("../fixtures/strength_reduce_zero_gep.ll")
            .replace("define void @f(ptr %p, i1 %c)", "define void @f(i1 %c)")
            .replace("ptr %p, i64 0", "ptr @g, i64 0")
    );
    let mut module = llvm_parse::parse(&source).unwrap();
    assert!(lower(&mut module));
    assert!(!lower(&mut module));
    assert!(stable(&module).contains("store i32 1, ptr @g"));
}

#[test]
fn self_loop_with_shared_exit_gets_dedicated_exit() {
    let source = include_str!("../fixtures/strength_reduce_exit_split.ll");
    let mut module = llvm_parse::parse(source).unwrap();
    let body = block(&module, "body");
    let exit = block(&module, "exit");
    let f = function(&module);
    let report = reduce_patterns(&mut module);
    assert!(report.changed());
    assert!(!reduce_patterns(&mut module).changed());
    let info = module.loop_info(f).unwrap();
    let natural = info.loops().iter().find(|l| l.header() == body).unwrap();
    assert!(natural.has_dedicated_exits());
    assert_eq!(natural.exit_blocks().len(), 1);
    let bridge = natural.exit_blocks()[0];
    assert_ne!(bridge, exit);
    assert_eq!(module.successors(bridge).unwrap(), [exit]);
    assert!(module.successors(body).unwrap().contains(&bridge));
    stable(&module);
}

#[test]
fn branching_entry_gets_a_dedicated_loop_preheader() {
    let source = include_str!("../fixtures/strength_reduce_preheader.ll");
    let mut module = llvm_parse::parse(source).unwrap();
    let header = block(&module, "loop");
    let f = function(&module);
    let phi = instruction(&module, "i");
    let result = module.instruction(phi).unwrap().result;
    let added = simplify_loop(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 1);
    assert_eq!(simplify_loop(&mut module, header).unwrap(), Some(vec![]));
    let info = module.loop_info(f).unwrap();
    let preheader = info
        .loops()
        .iter()
        .find(|l| l.header() == header)
        .unwrap()
        .preheader()
        .unwrap();
    assert_eq!(preheader, added[0]);
    assert_eq!(module.successors(preheader).unwrap(), [header]);
    assert!(
        module
            .successors(block(&module, "entry"))
            .unwrap()
            .contains(&preheader)
    );
    assert_eq!(module.instruction(phi).unwrap().result, result);
    assert!(
        module
            .instruction(phi)
            .unwrap()
            .phi_incomings()
            .unwrap()
            .any(
                |incoming| module.operand(incoming.predecessor).unwrap().value
                    == Some(module.block(preheader).unwrap().value)
            )
    );
    stable(&module);
}

#[test]
fn exit_reads_a_loop_value_through_lcssa_phi() {
    let source = include_str!("../fixtures/strength_reduce_lcssa.ll");
    let mut module = llvm_parse::parse(source).unwrap();
    let header = block(&module, "loop");
    assert_eq!(form_lcssa(&mut module, header).unwrap().unwrap().len(), 1);
    assert_eq!(form_lcssa(&mut module, header).unwrap(), Some(vec![]));
    golden(
        module,
        include_str!("../fixtures/python_passes/lcssa_one.ll"),
    );
}

#[test]
fn multiple_exit_uses_get_separate_lcssa_phis() {
    let source = include_str!("../fixtures/strength_reduce_lcssa.ll")
        .replace("%r = mul i64 %i.next, 7", "%r = add i64 %i.next, %x");
    let mut module = llvm_parse::parse(&source).unwrap();
    let header = block(&module, "loop");
    assert_eq!(form_lcssa(&mut module, header).unwrap().unwrap().len(), 2);
    assert_eq!(form_lcssa(&mut module, header).unwrap(), Some(vec![]));
    golden(
        module,
        include_str!("../fixtures/python_passes/lcssa_two.ll"),
    );
}

#[test]
fn recognizes_integer_affine_recurrences() {
    for (source,bits,step,header,latch,constant_start) in [
        (include_str!("../fixtures/strength_reduce_countdown_i32.ll").to_owned(),32,"1","loop","loop",true),
        ("define void @f(i64 %n) {\nentry:\n br label %loop\nloop:\n %i = phi i64 [%n, %entry], [%next, %loop]\n %next = sub nsw i64 %i, 3\n br label %loop\n}\n".to_owned(),64,"-3","loop","loop",false),
        ("define void @f(i64 %n) {\nentry:\n br label %header\nheader:\n %i = phi i64 [0, %entry], [%next, %latch]\n %keep = icmp ult i64 %i, %n\n br i1 %keep, label %latch, label %exit\nlatch:\n %next = add i64 %i, 2\n br label %header\nexit:\n ret void\n}\n".to_owned(),64,"2","header","latch",true),
    ] {
        let module=llvm_parse::parse(&source).unwrap(); let f=function(&module);
        let facts=analyze_affine_recurrences(&module,f).unwrap(); assert_eq!(facts.len(),1);
        let fact=&facts[0]; assert_eq!(fact.bits,bits); assert_eq!(fact.step.to_string(),step);
        assert_eq!(fact.header,block(&module,header)); assert_eq!(fact.latch,block(&module,latch));
        assert_eq!(fact.preheader,block(&module,"entry")); assert_eq!(fact.phi,instruction(&module,"i"));
        if constant_start { assert!(matches!(module.fold_integer_constant(fact.start).unwrap(),IntegerConstantFold::Value(n) if n.to_bigint()==0.into())); }
        else { assert_eq!(fact.start,module.function(f).unwrap().arguments()[0]); }
        stable(&module);
    }
}

#[test]
fn scaled_store_address_uses_a_shift() {
    let source = include_str!("../fixtures/strength_reduce_scaled_address.ll");
    let mut module = llvm_parse::parse(source).unwrap();
    let report = reduce_patterns(&mut module);
    assert!(report.loops.iter().any(|l| l.scaled_address_reduced));
    let instructions: Vec<_> = module
        .function(function(&module))
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .collect();
    let shifts: Vec<_> = instructions
        .iter()
        .copied()
        .filter(|&i| module.instruction(i).unwrap().opcode == Opcode::Shl)
        .collect();
    assert_eq!(shifts.len(), 1);
    let shift = module.instruction(shifts[0]).unwrap();
    assert_eq!(
        module.operand(shift.operands()[0]).unwrap().value,
        Some(value(&module, "i"))
    );
    let amount = module.operand(shift.operands()[1]).unwrap().value.unwrap();
    assert!(
        matches!(module.fold_integer_constant(amount).unwrap(),IntegerConstantFold::Value(n) if n.to_bigint()==2.into())
    );
    stable(&module);
}

#[test]
fn scaled_load_address_uses_a_shift_without_add_flags() {
    let source = include_str!("../fixtures/strength_reduce_scaled_address.ll")
        .replace("store i32 0, ptr %a", "%x = load i32, ptr %a")
        .replace("add nuw nsw", "add");
    let mut module = llvm_parse::parse(&source).unwrap();
    let report = reduce_patterns(&mut module);
    assert!(report.loops.iter().any(|l| l.scaled_address_reduced));
    let instructions: Vec<_> = module
        .function(function(&module))
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .collect();
    let shifts: Vec<_> = instructions
        .iter()
        .copied()
        .filter(|&i| module.instruction(i).unwrap().opcode == Opcode::Shl)
        .collect();
    assert_eq!(shifts.len(), 1);
    let shift = module.instruction(shifts[0]).unwrap();
    assert_eq!(
        module.operand(shift.operands()[0]).unwrap().value,
        Some(value(&module, "i"))
    );
    let amount = module.operand(shift.operands()[1]).unwrap().value.unwrap();
    assert!(
        matches!(module.fold_integer_constant(amount).unwrap(),IntegerConstantFold::Value(n) if n.to_bigint()==2.into())
    );
    assert_eq!(
        module
            .instruction(instruction(&module, "i.next"))
            .unwrap()
            .integer_flags(),
        Some(IntegerFlags::default())
    );
    stable(&module);
}
