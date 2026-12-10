use llparse::llvm_ir::{
    DataLayout, FunctionId, InstructionId, IntegerConstantFold, Module, Type, ValueId, ValueKind,
};
use llparse::llvm_transform::{
    analyze_affine_recurrences, form_lcssa, lower_scalar_geps, simplify_loop,
    x86_default_data_layout,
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
        .find(|&b| module.name_str(module.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
fn value(module: &Module, name: &str) -> ValueId {
    module
        .values()
        .find(|(id, v)| {
            matches!(
                v.kind,
                ValueKind::Instruction(_) | ValueKind::Argument { .. } | ValueKind::Block(_)
            ) && module.name_str(*id).unwrap() == Some(name)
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
