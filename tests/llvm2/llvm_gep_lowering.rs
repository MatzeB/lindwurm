// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::{DataLayout, GepError, IrError, Module, Opcode};
use llparse::llvm_transform::{
    GepPreparationError, lower_scalar_geps, lower_scalar_geps_in_module, x86_default_data_layout,
};
use llparse::{llvm_parse, llvm_print};

fn lower(source: &str) -> (Module, String) {
    let mut module = llvm_parse::parse(source).unwrap();
    let layout = DataLayout::for_module_with_default(&module, x86_default_data_layout());
    assert!(lower_scalar_geps_in_module(&mut module, &layout).unwrap());
    let output = llvm_print::print_module(&module).unwrap();
    assert!(!lower_scalar_geps_in_module(&mut module, &layout).unwrap());
    assert_eq!(llvm_print::print_module(&module).unwrap(), output);
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
    (module, output)
}

#[test]
fn linked_lowering_handles_aggregate_terms_casts_and_wrap_flags() {
    let (_, output) = lower(include_str!("../fixtures/strength_reduce_aggregate_gep.ll"));
    assert!(output.contains("%gep.prep.0 = mul i64 %i, 40"));
    assert!(output.contains("%a = getelementptr i8, ptr %gep.prep.1, i64 24"));
    let (_, output) = lower(include_str!("../fixtures/strength_reduce_gep_flags.ll"));
    assert!(output.contains("sext i32 %i to i64"));
    assert!(output.contains("mul nsw i64 %gep.prep.0, 8"));
    let (_, output) = lower(include_str!("../fixtures/strength_reduce_two_indices.ll"));
    assert!(output.contains("%gep.prep.0 = mul i64 %i, 24"));
    assert!(output.contains("%gep.prep.2 = mul i64 %j, 4"));
    assert!(output.contains("%a = getelementptr i8, ptr %gep.prep.1, i64 %gep.prep.2"));
}

#[test]
fn lowering_uses_pointer_index_width_and_arbitrary_precision_constants() {
    let source = "target datalayout = \"e-p:64:64-p3:128:128:128:16\"\ndefine ptr addrspace(3) @f(ptr addrspace(3) %p, i128 %i) {\nentry:\n  %q = getelementptr [3 x i32], ptr addrspace(3) %p, i128 %i, i1 true\n  ret ptr addrspace(3) %q\n}\n";
    let (_, output) = lower(source);
    assert!(output.contains("%gep.prep.0 = trunc i128 %i to i16"));
    assert!(output.contains("%gep.prep.1 = mul i16 %gep.prep.0, 12"));
    assert!(output.contains("%q = getelementptr i8, ptr addrspace(3) %gep.prep.2, i16 -4"));
    let source = "target datalayout = \"e-p:128:128:128:128\"\ndefine ptr @f(ptr %p) {\nentry:\n  %q = getelementptr i8, ptr %p, i256 -170141183460469231731687303715884105729\n  ret ptr %q\n}\n";
    let (_, output) = lower(source);
    assert!(
        output.contains(
            "%q = getelementptr i8, ptr %p, i128 170141183460469231731687303715884105727"
        )
    );
}

#[test]
fn function_local_constant_lowering_keeps_shared_globals_and_other_functions() {
    let source = "@a = global [4 x i64] zeroinitializer\n@keep = global ptr getelementptr inbounds ([4 x i64], ptr @a, i64 0, i64 2)\ndefine ptr @f() {\nentry:\n  %q = getelementptr i8, ptr getelementptr inbounds ([4 x i64], ptr @a, i64 0, i64 2), i64 1\n  ret ptr %q\n}\ndefine ptr @g() {\nentry:\n  ret ptr getelementptr inbounds ([4 x i64], ptr @a, i64 0, i64 2)\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let function = module.functions().next().unwrap().0;
    let layout = DataLayout::for_module_with_default(&module, x86_default_data_layout());
    let initializer_slot = module.globals().nth(1).unwrap().1.initializer.unwrap();
    let original = module.operand(initializer_slot).unwrap().value.unwrap();
    assert_eq!(module.value(original).unwrap().uses().len(), 3);
    assert!(lower_scalar_geps(&mut module, function, &layout).unwrap());
    assert_eq!(
        module.operand(initializer_slot).unwrap().value,
        Some(original)
    );
    let output = llvm_print::print_module(&module).unwrap();
    assert!(
        output.contains(
            "@keep = global ptr getelementptr inbounds ([4 x i64], ptr @a, i64 0, i64 2)"
        )
    );
    assert!(
        output.contains("%q = getelementptr i8, ptr getelementptr (i8, ptr @a, i64 16), i64 1")
    );
    assert!(output.contains("ret ptr getelementptr inbounds ([4 x i64], ptr @a, i64 0, i64 2)"));
    assert!(!lower_scalar_geps(&mut module, function, &layout).unwrap());
}

#[test]
fn zero_offset_cycles_in_unreachable_code_are_erased_without_live_self_uses() {
    for source in [
        include_str!("../fixtures/gep_unreachable_zero_cycle.ll"),
        "define void @f() {\nentry:\n  ret void\ndead:\n  %q = getelementptr i32, ptr %q, i64 0\n  ret void\n}\n",
        "define void @f() {\nentry:\n  ret void\ndead:\n  %a = getelementptr i32, ptr %b, i64 0\n  %b = getelementptr i32, ptr %a, i64 0\n  #dbg_value(ptr %b, !0, !DIExpression(), !1)\n  ret void\n}\n!0 = !{!\"variable\"}\n!1 = !{!\"location\"}\n",
    ] {
        let (_, output) = lower(source);
        assert!(!output.contains("getelementptr"));
        if source.contains("#dbg_value") {
            assert!(output.contains("#dbg_value(ptr undef,"));
        }
    }
}

#[test]
fn zero_offset_replacement_updates_debug_and_metadata_uses() {
    let source = "define ptr @f(ptr %p) {\nentry:\n  %q = getelementptr i32, ptr %p, i64 0\n  #dbg_value(ptr %q, !0, !DIExpression(), !1)\n  ret ptr %q\n}\n!0 = !{!\"variable\"}\n!1 = !{!\"location\"}\n";
    let (module, output) = lower(source);
    assert!(!output.contains("getelementptr"));
    assert!(output.contains("#dbg_value(ptr %p,"));
    assert!(output.contains("ret ptr %p"));
    let (_, function) = module.functions().next().unwrap();
    assert!(module.value(function.arguments()[0]).unwrap().uses().len() >= 2);
}

#[test]
fn generated_instructions_keep_debug_locations_and_avoid_existing_names() {
    let source = "define ptr @f(ptr %p, i32 %i) {\nentry:\n  %gep.prep.0 = add i32 %i, 1\n  %q = getelementptr nuw nusw i64, ptr %p, i32 %gep.prep.0, !dbg !0\n  ret ptr %q\n}\n!0 = !{!\"location\"}\n";
    let (module, output) = lower(source);
    assert!(output.contains("%gep.prep.1 = sext i32 %gep.prep.0 to i64, !dbg !0"));
    assert!(output.contains("%gep.prep.2 = mul nuw nsw i64 %gep.prep.1, 8, !dbg !0"));
    assert!(output.contains("%q = getelementptr i8, ptr %p, i64 %gep.prep.2, !dbg !0"));
    let (_, function) = module.functions().next().unwrap();
    let instructions = module.block(function.blocks()[0]).unwrap().instructions();
    assert_eq!(
        module.instruction(instructions[2]).unwrap().opcode,
        Opcode::Mul
    );
}

#[cfg(debug_assertions)]
#[test]
fn unsupported_decomposition_in_later_function_precedes_all_mutation() {
    let source = "define ptr @good(ptr %p, i64 %i) {\nentry:\n  %q = getelementptr i32, ptr %p, i64 %i\n  ret ptr %q\n}\ndefine ptr @scalable(ptr %p, i64 %i) {\nentry:\n  %q = getelementptr <vscale x 4 x i32>, ptr %p, i64 %i\n  ret ptr %q\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let layout = DataLayout::for_module(&module);
    assert!(matches!(
        lower_scalar_geps_in_module(&mut module, &layout),
        Err(GepPreparationError::Decomposition(GepError::Layout(_)))
    ));
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let source = "@a = global i32 0\ndefine ptr @f() {\nentry:\n  ret ptr getelementptr (i32, ptr @a, i64 ptrtoint (ptr @a to i64))\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    // As in Python, a constant GEP with a symbolic index stays a typed GEP.
    assert!(!lower_scalar_geps_in_module(&mut module, &layout).unwrap());
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let mut other = Module::new();
    let foreign = other.add_function("other");
    assert_eq!(
        lower_scalar_geps(&mut module, foreign, &layout),
        Err(GepPreparationError::Ir(IrError::ForeignHandle))
    );
}

#[test]
fn vector_geps_remain_and_shared_nested_aggregate_constants_are_rebuilt() {
    let source = "@a = global i32 0\n@keep = global [1 x ptr] [ptr getelementptr (i32, ptr @a, i32 2)]\ndeclare void @sink([1 x ptr])\ndefine <2 x ptr> @f(<2 x ptr> %p) {\nentry:\n  call void @sink([1 x ptr] [ptr getelementptr (i32, ptr @a, i32 2)])\n  %q = getelementptr i32, <2 x ptr> %p, i64 1\n  ret <2 x ptr> %q\n}\n";
    let (_, output) = lower(source);
    assert!(output.contains("@keep = global [1 x ptr] [ptr getelementptr (i32, ptr @a, i32 2)]"));
    assert!(output.contains("call void @sink([1 x ptr] [ptr getelementptr (i8, ptr @a, i64 8)])"));
    assert!(output.contains("%q = getelementptr i32, <2 x ptr> %p, i64 1"));
    let mut module = llvm_parse::parse("define <2 x ptr> @f(<2 x ptr> %p) {\nentry:\n  %q = getelementptr i32, <2 x ptr> %p, i64 1\n  ret <2 x ptr> %q\n}\n").unwrap();
    let layout = DataLayout::for_module(&module);
    assert!(!lower_scalar_geps_in_module(&mut module, &layout).unwrap());
}
