use llparse::llvm_ir::IrError;
use llparse::{llvm_parse, llvm_print};

#[test]
fn entry_blocks_cannot_have_reachable_or_unreachable_predecessors() {
    for source in [
        "define void @f() {\nentry:\n  br label %entry\n}\n",
        "define void @f() {\nentry:\n  br label %body\nbody:\n  br label %entry\n}\n",
        "define void @f() {\nentry:\n  ret void\ndead:\n  br label %entry\n}\n",
        "define void @f(i1 %c) {\nentry:\n  br i1 %c, label %entry, label %entry\n}\n",
        "define void @f() {\n0:\n  br label %0\n}\n",
    ] {
        let module = llvm_parse::parse_module_unverified(source).unwrap();
        module.verify_links().unwrap();
        assert_eq!(module.verify(), Err(IrError::InvalidEntryBlock), "{source}");
        assert!(llvm_parse::parse(source).is_err(), "{source}");
    }
}

#[test]
fn entry_identity_follows_function_order_and_other_blocks_may_have_backedges() {
    for source in [
        "declare void @declaration()\ndefine void @f() {\nstart:\n  br label %entry\nentry:\n  br label %entry\n}\n",
        "define void @f() {\nstart:\n  ret void\ndead:\n  br label %dead\n}\n",
        "define void @f() {\n0:\n  br label %1\n1:\n  br label %1\n}\n",
    ] {
        let module = llvm_parse::parse(source).unwrap();
        module.verify().unwrap();
        let text = llvm_print::print_module(&module).unwrap();
        assert_eq!(
            llvm_print::print_module(&llvm_parse::parse(&text).unwrap()).unwrap(),
            text
        );
    }
}

#[test]
fn native_operand_edits_may_stage_cfg_changes_and_verification_catches_entry_edges() {
    let source = "define void @f() {\nentry:\n  br label %exit\nexit:\n  ret void\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let entry = function.blocks()[0];
    let exit = function.blocks()[1];
    let branch = module.block(entry).unwrap().instructions()[0];
    let slot = module.instruction(branch).unwrap().operands()[0];
    module
        .set_operand(slot, module.block(entry).unwrap().value)
        .unwrap();
    module.verify_links().unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidEntryBlock));
    module
        .set_operand(slot, module.block(exit).unwrap().value)
        .unwrap();
    module.verify().unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
}
