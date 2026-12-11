// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::{IrError, Opcode};
use llparse::llvm_transform::eliminate_dead_code;
use llparse::{llvm_parse, llvm_print};

#[test]
fn graph_dce_discards_use_hints_when_constant_visibility_changes() {
    let source = "@base = global [4 x i32] zeroinitializer\n@keep = global ptr getelementptr ([4 x i32], ptr @base, i64 0, i64 1)\ndefine void @f() {\nentry:\n  %dead = ptrtoint ptr getelementptr ([4 x i32], ptr @base, i64 0, i64 2) to i64\n  ret void\n}\nuselistorder ptr @base, { 1, 0 }\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let function = module.functions().next().unwrap().0;
    assert_eq!(eliminate_dead_code(&mut module, function).unwrap(), 1);
    let output = llvm_print::print_module(&module).unwrap();
    assert!(!output.contains("uselistorder"));
    assert!(llvm_parse::parse_module(&output).is_ok());
}

#[test]
fn graph_dce_removes_dead_cycles_and_updates_debug_values() {
    let source = "define i32 @f(i32 %x) {\nentry:\n  %dead = mul i32 %x, 7\n  #dbg_value(i32 %dead, !0, !DIExpression(), !1)\n  %live = add i32 %x, 1\n  br label %loop\nloop:\n  %a = phi i32 [ 0, %entry ], [ %b, %loop ]\n  %b = add i32 %a, %a\n  br i1 true, label %exit, label %loop\nexit:\n  ret i32 %live\n}\n!0 = !{!\"variable\"}\n!1 = !{!\"location\"}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let function = module.functions().next().unwrap().0;
    assert_eq!(eliminate_dead_code(&mut module, function).unwrap(), 3);
    let output = llvm_print::print_module(&module).unwrap();
    assert!(!output.contains("mul i32"));
    assert!(!output.contains("phi i32"));
    assert!(output.contains("#dbg_value(i32 undef,"));
    assert!(output.contains("%live = add i32 %x, 1"));
    assert!(output.contains("br i1 true, label %exit, label %loop"));
    assert_eq!(eliminate_dead_code(&mut module, function).unwrap(), 0);
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn graph_dce_preserves_memory_effects_calls_and_their_operand_trees() {
    let source = "declare i32 @callee(i32)\ndefine void @effects(ptr %p, ptr %ap, i32 %x) {\nentry:\n  %plain = load i32, ptr %p, align 4\n  %volatile = load volatile i32, ptr %p, align 4\n  %atomic = load atomic i32, ptr %p acquire, align 4\n  %allocation = alloca i32, align 4\n  %argument = add i32 %x, 1\n  %call = call i32 @callee(i32 %argument)\n  %next = va_arg ptr %ap, i32\n  store i32 %x, ptr %p, align 4\n  fence seq_cst\n  ret void\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let function = module.functions().nth(1).unwrap().0;
    assert_eq!(eliminate_dead_code(&mut module, function).unwrap(), 2);
    let output = llvm_print::print_module(&module).unwrap();
    assert!(!output.contains("%plain"));
    assert!(!output.contains("alloca"));
    for retained in [
        "load volatile",
        "load atomic",
        "%argument = add",
        "call i32",
        "va_arg",
        "store i32",
        "fence seq_cst",
        "ret void",
    ] {
        assert!(output.contains(retained), "{retained}");
    }
    assert!(llvm_parse::parse_module(&output).is_ok());
}

#[test]
fn graph_dce_follows_call_metadata_values_and_cyclic_attachments() {
    let source = "declare void @llvm.dbg.value(metadata, metadata, metadata)\ndefine void @f(i32 %x) {\nentry:\n  %needed = add i32 %x, 1\n  %dead = mul i32 %x, 2\n  call void @llvm.dbg.value(metadata !DIArgList(i32 %needed), metadata !0, metadata !DIExpression())\n  ret void, !annotation !1\n}\n!0 = !{!\"variable\"}\n!1 = distinct !{!2}\n!2 = distinct !{!1}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let function = module.functions().nth(1).unwrap().0;
    assert_eq!(eliminate_dead_code(&mut module, function).unwrap(), 1);
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("%needed = add"));
    assert!(output.contains("!DIArgList(i32 %needed)"));
    assert!(!output.contains("%dead"));
    assert!(llvm_parse::parse_module(&output).is_ok());
}

#[cfg(debug_assertions)]
#[test]
fn graph_dce_retains_exception_structure_and_checks_inputs_before_editing() {
    let source = include_str!("../fixtures/value_graph_landingpad.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    let function = module
        .functions()
        .find(|(_, data)| !data.declaration)
        .unwrap()
        .0;
    assert_eq!(eliminate_dead_code(&mut module, function).unwrap(), 0);
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let mut other = llparse::llvm_ir::Module::new();
    let foreign = other.add_function("foreign");
    assert_eq!(
        eliminate_dead_code(&mut module, foreign),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let data = module.function(function).unwrap();
    let invoke = module.block(data.blocks()[0]).unwrap().instructions()[0];
    assert_eq!(module.instruction(invoke).unwrap().opcode, Opcode::Invoke);
}
