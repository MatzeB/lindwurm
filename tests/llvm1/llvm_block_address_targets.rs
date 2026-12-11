// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    Constant, FastMathFlags, InstructionData, IrError, Module, Opcode, Type, ValueId,
};
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/block_address_targets.ll");
fn value(m: &Module, name: &str) -> ValueId {
    for (_, function) in m.functions() {
        for &argument in function.arguments() {
            if m.name_str(argument).unwrap() == Some(name) {
                return argument;
            }
        }
        for &block in function.blocks() {
            for &id in m.block(block).unwrap().instructions() {
                if let Some(value) = m.instruction(id).unwrap().result
                    && m.name_str(value).unwrap() == Some(name)
                {
                    return value;
                }
            }
        }
    }
    panic!("missing value {name}")
}
fn check(m: &Module) {
    m.verify().unwrap();
    let text = llvm_print::print_module(m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    let mut child = std::process::Command::new(opt)
        .args(["-passes=verify", "-disable-output", "-"])
        .stdin(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped())
        .spawn()
        .unwrap();
    use std::io::Write;
    child
        .stdin
        .take()
        .unwrap()
        .write_all(text.as_bytes())
        .unwrap();
    let out = child.wait_with_output().unwrap();
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
}
#[test]
fn selects_and_grounded_cycles_resolve_block_identity_in_operand_order() {
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    check(&m);
    let before = format!("{m:?}");
    let f = m.functions().next().unwrap().0;
    let left = m.function(f).unwrap().blocks()[3];
    let right = m.function(f).unwrap().blocks()[4];
    for name in ["choice", "target"] {
        let targets = m.block_address_targets(value(&m, name)).unwrap();
        assert_eq!(targets.blocks, [left, right]);
        assert!(targets.is_complete());
    }
    let dispatch = m.function(f).unwrap().blocks()[2];
    let branch = m
        .instruction(m.block(dispatch).unwrap().instructions()[0])
        .unwrap();
    let Some(llparse::llvm_ir::InstructionOperands::IndirectBranch { address, .. }) =
        branch.operand_roles()
    else {
        panic!("not an indirect branch")
    };
    let address = m.operand(address).unwrap().value.unwrap();
    assert_eq!(
        m.block_address_targets(address).unwrap().blocks,
        m.successors(dispatch).unwrap()
    );
    let cast = m.block_address_targets(value(&m, "cast")).unwrap();
    assert_eq!(cast.blocks, [left]);
    assert!(cast.is_complete());
    assert_eq!(format!("{m:?}"), before);
}
#[test]
fn loads_freeze_and_integer_roundtrips_remain_explicit_unknowns() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = m.functions().next().unwrap().0;
    let left = m.function(f).unwrap().blocks()[3];
    let right = m.function(f).unwrap().blocks()[4];
    let mixed = m.block_address_targets(value(&m, "mixed")).unwrap();
    assert_eq!(mixed.blocks, [left, right]);
    assert_eq!(mixed.unknown, [value(&m, "loaded")]);
    assert!(!mixed.is_complete());
    for name in ["argument", "loaded", "frozen", "roundtrip"] {
        let v = value(&m, name);
        let targets = m.block_address_targets(v).unwrap();
        assert!(targets.blocks.is_empty());
        assert_eq!(targets.unknown, [v]);
    }
    for constant in [Constant::Null, Constant::Undef, Constant::Poison] {
        let v = m
            .add_constant_value(Type::Pointer { address_space: 0 }, constant)
            .unwrap();
        assert_eq!(m.block_address_targets(v).unwrap().unknown, [v]);
    }
    check(&m);
}
#[test]
fn cycles_without_any_grounded_leaf_are_not_reported_complete() {
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    let x = value(&m, "x");
    let y = value(&m, "y");
    let targets = m.block_address_targets(x).unwrap();
    assert!(targets.blocks.is_empty());
    assert_eq!(targets.unknown, [x, y]);
    assert!(!targets.is_complete());
    let mixed = m.block_address_targets(value(&m, "with_seed")).unwrap();
    assert_eq!(mixed.blocks.len(), 1);
    assert_eq!(mixed.unknown, [x, y]);
    assert!(!mixed.is_complete());
}
#[test]
fn native_shared_dags_are_iterative_and_deduplicate_repeated_block_addresses() {
    let mut m = Module::new();
    let f = m.add_function_with_type("f", Type::Void).unwrap();
    let c = m
        .add_argument(f, Type::Integer(1), Some("c".into()))
        .unwrap();
    let entry = m.append_block(f, Some("entry".into())).unwrap();
    let target = m.append_block(f, Some("target".into())).unwrap();
    let address = m.add_block_address_constant(f, target).unwrap();
    let mut root = address;
    for _ in 0..4096 {
        let id = m
            .append_instruction_with_operands(
                entry,
                Opcode::Select,
                Some((TypeRef::PTR, None)),
                InstructionData::Select(FastMathFlags::default()),
                &[c, root, root],
            )
            .unwrap();
        root = m.instruction(id).unwrap().result.unwrap();
    }
    m.append_instruction_with_operands(
        entry,
        Opcode::Br,
        None,
        InstructionData::Plain,
        &[m.block(target).unwrap().value],
    )
    .unwrap();
    m.append_instruction_with_operands(target, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    m.verify().unwrap();
    let targets = m.block_address_targets(root).unwrap();
    assert_eq!(targets.blocks, [target]);
    assert!(targets.is_complete());
    let cast = m
        .add_cast_constant(
            Type::Pointer { address_space: 1 },
            Opcode::AddrSpaceCast,
            address,
        )
        .unwrap();
    assert_eq!(m.block_address_targets(cast).unwrap().blocks, [target]);
}
#[cfg(debug_assertions)]
#[test]
fn foreign_nonpointer_and_unfilled_inputs_return_errors_without_changes() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let other = llvm_parse::parse_module(SOURCE).unwrap();
    let before = format!("{m:?}");
    assert_eq!(
        m.block_address_targets(value(&other, "choice")),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        m.block_address_targets(value(&m, "integer")),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(format!("{m:?}"), before);
    let f = m.functions().next().unwrap().0;
    let staged = m.append_block(f, Some("staged".into())).unwrap();
    let id = m
        .append_instruction(staged, Opcode::Select, Some((TypeRef::PTR, None)), 3)
        .unwrap();
    let root = m.instruction(id).unwrap().result.unwrap();
    let before = format!("{m:?}");
    assert_eq!(m.block_address_targets(root), Err(IrError::BrokenLink));
    assert_eq!(format!("{m:?}"), before);
}

#[test]
fn completeness_does_not_claim_same_function_destination_validity() {
    let mut m = Module::new();
    let f = m.add_function_with_type("f", Type::Void).unwrap();
    let g = m.add_function_with_type("g", Type::Void).unwrap();
    let c = m
        .add_argument(f, Type::Integer(1), Some("c".into()))
        .unwrap();
    let f_entry = m.append_block(f, Some("entry".into())).unwrap();
    let f_target = m.append_block(f, Some("target".into())).unwrap();
    let g_entry = m.append_block(g, Some("entry".into())).unwrap();
    let g_target = m.append_block(g, Some("target".into())).unwrap();
    let a = m.add_block_address_constant(f, f_target).unwrap();
    let b = m.add_block_address_constant(g, g_target).unwrap();
    let select = m
        .append_instruction_with_operands(
            f_entry,
            Opcode::Select,
            Some((TypeRef::PTR, None)),
            InstructionData::Select(FastMathFlags::default()),
            &[c, a, b],
        )
        .unwrap();
    for (entry, target) in [(f_entry, f_target), (g_entry, g_target)] {
        m.append_instruction_with_operands(
            entry,
            Opcode::Br,
            None,
            InstructionData::Plain,
            &[m.block(target).unwrap().value],
        )
        .unwrap();
        m.append_instruction_with_operands(target, Opcode::Ret, None, InstructionData::Plain, &[])
            .unwrap();
    }
    let root = m.instruction(select).unwrap().result.unwrap();
    let targets = m.block_address_targets(root).unwrap();
    assert_eq!(targets.blocks, [f_target, g_target]);
    assert!(targets.is_complete());
    assert_ne!(
        m.block(f_target).unwrap().parent,
        m.block(g_target).unwrap().parent
    );
    check(&m);
}
