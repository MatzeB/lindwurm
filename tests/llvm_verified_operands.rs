use llparse::llvm_ir::{Module, Opcode, Type};
use llparse::{llvm_parse, llvm_print};
fn named(m: &Module, name: &str) -> llparse::llvm_ir::ValueId {
    let f = m.functions().next().unwrap().1;
    f.arguments()
        .iter()
        .copied()
        .chain(f.blocks().iter().flat_map(|&b| {
            m.block(b)
                .unwrap()
                .instructions()
                .iter()
                .filter_map(|&i| m.instruction(i).unwrap().result)
        }))
        .find(|&v| m.name(v).unwrap() == Some(name))
        .unwrap()
}
#[test]
fn verification_failures_restore_exact_links_use_order_and_source() {
    let mut m=llvm_parse::parse_module("define i64 @f(i64 %a, i1 %choose) {\nentry:\n br i1 %choose, label %left, label %right\nleft:\n %x = add i64 %a, 1\n br label %merge\nright:\n %y = add i64 %a, 2\n br label %merge\nmerge:\n %p = phi i64 [ %x, %left ], [ %y, %right ]\n %r = add i64 %p, 3\n ret i64 %r\n uselistorder i64 %a, { 1, 0 }\n}").unwrap();
    let x = named(&m, "x");
    let y = named(&m, "y");
    let p = named(&m, "p");
    let inst = |m: &Module, v| match m.value(v).unwrap().kind {
        llparse::llvm_ir::ValueKind::Instruction(i) => i,
        _ => panic!(),
    };
    let xslot = m.instruction(inst(&m, x)).unwrap().operands()[0];
    let phislot = m.instruction(inst(&m, p)).unwrap().operands()[0];
    let before = format!("{m:?}");
    let text = llvm_print::print_module(&m).unwrap();
    assert!(text.contains("uselistorder"));
    assert!(m.set_operands_and_verify(&[(xslot, x)]).is_err());
    assert_eq!(format!("{m:?}"), before);
    assert!(m.set_operands_and_verify(&[(phislot, y)]).is_err());
    assert_eq!(format!("{m:?}"), before);
    assert_eq!(llvm_print::print_module(&m).unwrap(), text);
    m.verify().unwrap();
}
#[test]
fn related_pointer_compare_operands_commit_against_their_final_integer_types() {
    let mut m = llvm_parse::parse_module(
        "define i1 @f(ptr %a, ptr %b) {\nentry:\n %same = icmp eq ptr %a, %b\n ret i1 %same\n}",
    )
    .unwrap();
    let f = m.functions().next().unwrap().0;
    let block = m.function(f).unwrap().blocks()[0];
    let compare = m.block(block).unwrap().instructions()[0];
    assert_eq!(m.instruction(compare).unwrap().opcode, Opcode::ICmp);
    let slots = m.instruction(compare).unwrap().operands().to_vec();
    let one = m.add_integer_constant(Type::Integer(64), 1).unwrap();
    let zero = m.add_integer_constant(Type::Integer(64), 0).unwrap();
    let before = format!("{m:?}");
    assert!(m.set_operands_and_verify(&[(slots[0], one)]).is_err());
    assert_eq!(format!("{m:?}"), before);
    m.set_operands_and_verify(&[(slots[0], one), (slots[1], zero)])
        .unwrap();
    assert_eq!(m.value(one).unwrap().uses(), &[slots[0]]);
    assert_eq!(m.value(zero).unwrap().uses(), &[slots[1]]);
    m.verify().unwrap();
}
#[test]
fn completed_verification_is_distinct_from_staged_operand_assignment() {
    let mut m = Module::default();
    m.set_operands(&[]).unwrap();
    // An unresolved metadata node is legal during construction, not at commit.
    m.metadata_reference(0);
    let before = format!("{m:?}");
    assert!(m.set_operands_and_verify(&[]).is_err());
    assert_eq!(format!("{m:?}"), before);
    m.set_operands(&[]).unwrap();
}
