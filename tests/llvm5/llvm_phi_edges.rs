use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    Constant, FastMathFlags, InstructionData, IrError, Module, Opcode, OperandId, PhiIncomingEdge,
    Type,
};
use llparse::{llvm_parse, llvm_print, llvm_transform};

fn stable(m: &Module) -> String {
    m.verify().unwrap();
    let text = llvm_print::print_module(m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn llvm_check(text: &str, execute: bool) {
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let path = std::env::temp_dir().join(format!(
        "llparse-phi-edges-{}-{}.ll",
        std::process::id(),
        NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
    ));
    std::fs::write(&path, text).unwrap();
    let result = std::process::Command::new(&opt)
        .args(["-passes=verify", "-disable-output"])
        .arg(&path)
        .output()
        .unwrap();
    assert!(
        result.status.success(),
        "{}",
        String::from_utf8_lossy(&result.stderr)
    );
    if execute {
        let result = std::process::Command::new(std::path::Path::new(&opt).with_file_name("lli"))
            .arg(&path)
            .output()
            .unwrap();
        assert!(
            result.status.success(),
            "exit {:?}: {}",
            result.status.code(),
            String::from_utf8_lossy(&result.stderr)
        );
    }
    std::fs::remove_file(path).unwrap();
}

#[test]
fn native_construction_and_phi_slot_splitting_keep_all_existing_identities() {
    let mut m = Module::new();
    let f = m.add_function_with_type("f", Type::Integer(32)).unwrap();
    let c = m
        .add_argument(f, Type::Integer(1), Some("c".into()))
        .unwrap();
    let x = m
        .add_argument(f, Type::Integer(32), Some("x".into()))
        .unwrap();
    let entry = m.append_block(f, Some("entry".into())).unwrap();
    let other = m.append_block(f, Some("other".into())).unwrap();
    let join = m.append_block(f, Some("join".into())).unwrap();
    let e = m.block(entry).unwrap().value;
    let o = m.block(other).unwrap().value;
    let j = m.block(join).unwrap().value;
    let zero = m.add_integer_constant(Type::Integer(32), 0).unwrap();
    let branch = m
        .append_instruction_with_operands(
            entry,
            Opcode::Br,
            None,
            InstructionData::Plain,
            &[c, j, o],
        )
        .unwrap();
    m.append_instruction_with_operands(other, Opcode::Br, None, InstructionData::Plain, &[j])
        .unwrap();
    let phi = m
        .append_instruction_with_operands(
            join,
            Opcode::Phi,
            Some((TypeRef::I32, Some("result".into()))),
            InstructionData::Phi(FastMathFlags::default()),
            &[x, e, zero, o],
        )
        .unwrap();
    let result = m.instruction(phi).unwrap().result.unwrap();
    m.append_instruction_with_operands(join, Opcode::Ret, None, InstructionData::Plain, &[result])
        .unwrap();
    m.verify().unwrap();
    let slots = m.instruction(phi).unwrap().operands().to_vec();
    let branch_slots = m.instruction(branch).unwrap().operands().to_vec();
    assert_eq!(
        m.phi_incoming_edge(slots[0]).unwrap(),
        PhiIncomingEdge {
            source: entry,
            destination: join,
            successor_index: 0
        }
    );
    let split = m
        .split_phi_incoming_edge(slots[0], Some("edge".into()))
        .unwrap();
    assert_eq!(m.instruction(phi).unwrap().result, Some(result));
    assert_eq!(m.instruction(phi).unwrap().operands(), slots);
    assert_eq!(m.instruction(branch).unwrap().operands(), branch_slots);
    assert_eq!(m.operand(slots[0]).unwrap().value, Some(x));
    assert_eq!(
        m.operand(slots[1]).unwrap().value,
        Some(m.block(split).unwrap().value)
    );
    assert_eq!(m.operand_use_block(slots[0]).unwrap(), split);
    assert_eq!(m.successors(entry).unwrap(), [split, other]);
    llvm_check(&stable(&m), false);
}

#[test]
fn parallel_edge_resolution_uses_occurrences_not_phi_pair_order_across_sources() {
    let source = "define i32 @f(i32 %tag,i32 %x,i1 %c){\nentry:\n br i1 %c,label %switch,label %other\nswitch:\n switch i32 %tag,label %join [i32 0,label %join i32 1,label %join]\nother:\n br label %join\njoin:\n %p=phi i32 [%x,%switch],[0,%other],[%x,%switch],[%x,%switch]\n %q=phi i32 [0,%other],[%x,%switch],[%x,%switch],[%x,%switch]\n %sum=add i32 %p,%q\n ret i32 %sum\n}\n";
    for occurrence in 0..3 {
        let mut m = llvm_parse::parse_module(source).unwrap();
        let f = m.functions().next().unwrap().1;
        let switch = f.blocks()[1];
        let join = f.blocks()[3];
        let p = m.block(join).unwrap().instructions()[0];
        let q = m.block(join).unwrap().instructions()[1];
        let ps = m.instruction(p).unwrap().operands().to_vec();
        let qs = m.instruction(q).unwrap().operands().to_vec();
        let index = [0, 4, 6][occurrence];
        let slot = ps[index];
        assert_eq!(
            m.phi_incoming_edge(slot).unwrap().successor_index,
            occurrence
        );
        let split = m.split_phi_incoming_edge(slot, None).unwrap();
        assert_eq!(
            m.successors(switch)
                .unwrap()
                .iter()
                .position(|&b| b == split),
            Some(occurrence)
        );
        assert_eq!(
            m.operand(ps[index + 1]).unwrap().value,
            Some(m.block(split).unwrap().value)
        );
        assert_eq!(
            m.operand(qs[3 + occurrence * 2]).unwrap().value,
            Some(m.block(split).unwrap().value)
        );
        assert_eq!(m.instruction(p).unwrap().operands(), ps);
        assert_eq!(m.instruction(q).unwrap().operands(), qs);
        llvm_check(&stable(&m), false);
    }
}

#[test]
fn staged_value_slots_resolve_but_label_and_non_phi_slots_are_rejected() {
    let mut m=llvm_parse::parse_module("define i32 @f(i32 %x){\nentry:\n br label %join\njoin:\n %p=phi i32 [%x,%entry]\n ret i32 %p\n}\n").unwrap();
    let f = m.functions().next().unwrap().1;
    let entry = f.blocks()[0];
    let join = f.blocks()[1];
    let phi = m.block(join).unwrap().instructions()[0];
    let ret = m.block(join).unwrap().instructions()[1];
    let slots = m.instruction(phi).unwrap().operands().to_vec();
    let ret_slot = m.instruction(ret).unwrap().operands()[0];
    let x = m.clear_operand(slots[0]).unwrap().unwrap();
    assert_eq!(m.phi_incoming_edge(slots[0]).unwrap().source, entry);
    assert_eq!(m.phi_incoming_edge(slots[1]), Err(IrError::InvalidPhi));
    assert_eq!(m.phi_incoming_edge(ret_slot), Err(IrError::InvalidPhi));
    let zero = m.add_integer_constant(Type::Integer(32), 0).unwrap();
    let aggregate = m
        .add_aggregate_constant(
            Type::Array {
                count: 1,
                element: TypeRef::I32,
            },
            vec![zero],
        )
        .unwrap();
    let Some(Constant::Aggregate(ref values)) = m.value(aggregate).unwrap().constant else {
        panic!()
    };
    assert_eq!(m.phi_incoming_edge(values[0]), Err(IrError::InvalidPhi));
    m.set_operand(slots[0], x).unwrap();
    let before = format!("{m:?}");
    assert_eq!(
        m.split_phi_incoming_edge(slots[0], Some("entry".into())),
        Err(IrError::DuplicateName)
    );
    assert_eq!(format!("{m:?}"), before);
}

#[test]
fn callbr_default_edges_split_but_indirect_edges_remain_unchanged() {
    let mut m=llvm_parse::parse_module("define i32 @f(){\nentry:\n %r=callbr i32 asm \"\",\"=r,!i\"() to label %normal [label %indirect]\nnormal:\n %p=phi i32 [%r,%entry]\n ret i32 %p\nindirect:\n %q=phi i32 [%r,%entry]\n ret i32 %q\n}\n").unwrap();
    let f = m.functions().next().unwrap().1;
    let normal = f.blocks()[1];
    let indirect = f.blocks()[2];
    let p = m.block(normal).unwrap().instructions()[0];
    let q = m.block(indirect).unwrap().instructions()[0];
    let slot = m.instruction(p).unwrap().operands()[0];
    let unsupported = m.instruction(q).unwrap().operands()[0];
    let before = format!("{m:?}");
    assert_eq!(
        m.split_phi_incoming_edge(unsupported, None),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(format!("{m:?}"), before);
    m.split_phi_incoming_edge(slot, None).unwrap();
    llvm_check(&stable(&m), false);
}

const INVOKE: &str = include_str!("../fixtures/lsr_invoke_phi_edge.ll");

fn apply_widened_phi(
    m: &mut Module,
    slot: OperandId,
) -> Result<
    llparse::llvm_transform::lsr_expand::ApplicationReport,
    llparse::llvm_transform::lsr_expand::ApplicationError,
> {
    use llparse::llvm_analysis::{
        lsr_fixups::{Fixup, FixupGroup},
        lsr_formula::Formula,
        lsr_policy::X86StrengthReductionPolicy,
        lsr_uses::UseKind,
        recurrence::LoopRecurrences,
    };
    use llparse::llvm_transform::lsr_expand::{
        ApplicationPlan, ExpansionInputs, ExpressionExpander,
    };
    let edge = m.phi_incoming_edge(slot).unwrap();
    let f = m.block(edge.source).unwrap().parent;
    let header = *m
        .function(f)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| m.name_str(m.block(b).unwrap().value).unwrap() == Some("loop"))
        .unwrap();
    let llparse::llvm_ir::OperandOwner::Instruction(phi) = m.operand(slot).unwrap().owner else {
        panic!()
    };
    let operand = m.operand(slot).unwrap().value.unwrap();
    let layout = llvm_transform::x86_default_data_layout();
    let mut analysis = LoopRecurrences::new(m, f, layout).unwrap();
    let expression = analysis.describe_any(header, operand).unwrap().unwrap();
    let wide = analysis
        .describe_extended_any(header, operand, false, 64)
        .unwrap()
        .unwrap();
    let group = FixupGroup {
        expression,
        kind: UseKind::Basic,
        access: None,
        fixups: vec![Fixup {
            user: phi,
            slot,
            slots: vec![slot],
            operand,
            post_increment: false,
            offset: 0,
            fully_outside_loop: false,
        }],
        min_offset: 0,
        max_offset: 0,
        all_fixups_outside_loop: false,
    };
    let selected = [(
        group,
        Formula {
            base_regs: vec![wide],
            ..Formula::default()
        },
    )];
    let plan = ApplicationPlan::prepare(
        &mut analysis,
        header,
        &selected,
        &X86StrengthReductionPolicy::default(),
    )?;
    let inputs = ExpansionInputs::capture(analysis)?;
    ExpressionExpander::new(m, f, layout, &inputs)?.apply(&plan)
}

#[test]
fn invoke_results_can_feed_real_expansion_after_normal_edge_preparation() {
    let mut m = llvm_parse::parse_module(INVOKE).unwrap();
    let (f, data) = m
        .functions()
        .find(|(_, f)| m.name_str(f.value).unwrap() == Some("f"))
        .unwrap();
    let source = data.blocks()[1];
    let join = data.blocks()[2];
    let unwind = data.blocks()[3];
    let invoke = m.block(source).unwrap().instructions()[1];
    let result = m.instruction(invoke).unwrap().result.unwrap();
    let phi = m.block(join).unwrap().instructions()[0];
    let slot = m.instruction(phi).unwrap().operands()[0];
    let before = stable(&m);
    assert!(matches!(
        apply_widened_phi(&mut m, slot),
        Err(
            llparse::llvm_transform::lsr_expand::ApplicationError::Expansion(
                llparse::llvm_transform::lsr_expand::ExpansionError::UnavailableValue { .. }
            )
        )
    ));
    assert_eq!(stable(&m), before);
    // The formula reads the invoke's result: its normal edge is split (Python's `_rewrite_phi`).
    let reads = llparse::hash::HashSet::from_iter([slot]);
    let prepared =
        llvm_transform::prepare_lsr_phi_edges_reading(&mut m, f, &[slot], &reads).unwrap();
    assert_eq!(prepared.len(), 1);
    let split = prepared[0];
    assert_eq!(m.successors(source).unwrap(), [split, unwind]);
    let anchor = *m.block(split).unwrap().instructions().last().unwrap();
    assert!(
        m.dominance_info(f)
            .unwrap()
            .value_available_before(result, anchor)
            .unwrap()
    );
    let report = apply_widened_phi(&mut m, slot).unwrap();
    assert_eq!(report.rewritten_slots, 1);
    assert_eq!(report.inserted.len(), 2);
    assert!(
        report
            .inserted
            .iter()
            .all(|&i| m.instruction(i).unwrap().parent == split)
    );
    let mut text = stable(&m);
    text.push_str(&INVOKE.replace('@', "@original_"));
    text.push_str("\ndefine i32 @main(){\nentry:\n");
    let values = [i32::MIN, i32::MIN + 1, -1, 0, 1, 42, i32::MAX - 1, i32::MAX];
    for (i, value) in values.into_iter().enumerate() {
        text.push_str(&format!(" %old{i}=call i32 @original_f(i32 {value})\n %new{i}=call i32 @f(i32 {value})\n %ok{i}=icmp eq i32 %old{i},%new{i}\n %all{i}=and i1 {},%ok{i}\n",if i==0 {"true".into()}else{format!("%all{}",i-1)}));
    }
    text.push_str(" %status=select i1 %all7,i32 0,i32 1\n ret i32 %status\n}\n");
    llvm_check(&text, true);
}

#[test]
fn unwind_phi_edges_are_resolved_and_rejected_without_mutation() {
    let source = INVOKE.replace(
        "  %exception = landingpad",
        "  %incoming = phi i32 [%x, %loop]\n  %exception = landingpad",
    );
    let mut m = llvm_parse::parse_module(&source).unwrap();
    let f = m
        .functions()
        .find(|(_, f)| m.name_str(f.value).unwrap() == Some("f"))
        .unwrap()
        .0;
    let phi = m
        .block(m.function(f).unwrap().blocks()[3])
        .unwrap()
        .instructions()[0];
    let slot = m.instruction(phi).unwrap().operands()[0];
    assert_eq!(m.phi_incoming_edge(slot).unwrap().successor_index, 1);
    let before = format!("{m:?}");
    assert!(
        llvm_transform::prepare_lsr_phi_edges(&mut m, f, &[slot])
            .unwrap()
            .is_empty()
    );
    assert_eq!(
        m.split_phi_incoming_edge(slot, None),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(format!("{m:?}"), before);
    llvm_check(&stable(&m), false);
}
