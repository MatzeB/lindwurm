// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    Constant, DataLayout, GepError, IrError, Module, Opcode, Type, decompose_gep,
    decompose_gep_constant,
};
use llparse::llvm_transform::lower_scalar_geps_in_module;
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/gep_folded_indices.ll");
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    let canonical = llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&canonical).unwrap()).unwrap(),
        canonical
    );
    text
}
fn constant_gep(module: &Module) -> llparse::llvm_ir::ValueId {
    let (_, global) = module.globals().nth(1).unwrap();
    module
        .operand(global.initializer.unwrap())
        .unwrap()
        .value
        .unwrap()
}

#[test]
fn struct_selectors_and_offsets_use_folded_values_without_rewriting_inputs() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let before = stable(&module);
    let layout = DataLayout::for_module(&module);
    let constant = constant_gep(&module);
    let offset = decompose_gep_constant(&module, constant, &layout).unwrap();
    assert!(offset.terms.is_empty());
    assert_eq!(offset.constant.to_string(), "6");
    let (_, f) = module.functions().next().unwrap();
    let gep = module.block(f.blocks()[0]).unwrap().instructions()[1];
    let offset = decompose_gep(&module, gep, &layout).unwrap();
    assert_eq!(offset.constant.to_string(), "-124");
    assert_eq!(offset.terms.len(), 1);
    assert_eq!(offset.terms[0].index, f.arguments()[1]);
    assert_eq!(offset.terms[0].stride.to_string(), "8");
    assert_eq!(stable(&module), before);
    let narrow = llvm_parse::parse_module("target datalayout = \"e-p3:64:64:64:16\"\ndefine ptr addrspace(3) @f(ptr addrspace(3) %p) {\nentry:\n %q = getelementptr i32, ptr addrspace(3) %p, i128 add (i128 65536, i128 1)\n ret ptr addrspace(3) %q\n}\n").unwrap();
    let (_, f) = narrow.functions().next().unwrap();
    let gep = narrow.block(f.blocks()[0]).unwrap().instructions()[0];
    let offset = decompose_gep(&narrow, gep, &DataLayout::for_module(&narrow)).unwrap();
    assert_eq!(offset.index_bits, 16);
    assert_eq!(offset.constant.to_string(), "4");
    assert!(offset.terms.is_empty());
}

#[cfg(debug_assertions)]
#[test]
fn fixed_vector_selectors_require_equal_folded_i32_lanes() {
    let source = "%S = type { i32, [4 x i8] }\n@g = global %S zeroinitializer\n@p = global <2 x ptr> getelementptr (%S, ptr @g, i64 0, <2 x i32> <i32 add (i32 0, i32 1), i32 sub (i32 3, i32 2)>)\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let gep = constant_gep(&module);
    let Some(Constant::GetElementPtr { operands, .. }) = &module.value(gep).unwrap().constant
    else {
        panic!()
    };
    let selector = module.operand(operands[2]).unwrap().value.unwrap();
    assert_eq!(module.gep_struct_index(selector), Ok(1));
    assert_eq!(
        decompose_gep_constant(&module, gep, &DataLayout::for_module(&module)),
        Err(GepError::VectorResult)
    );
    stable(&module);
    assert!(
        llvm_parse::parse_module(source.replace("sub (i32 3, i32 2)", "sub (i32 3, i32 3)"))
            .is_err()
    );
    for selector in [
        "i32 undef",
        "i32 poison",
        "i64 1",
        "i32 sub (i32 0, i32 1)",
        "i32 add (i32 1, i32 1)",
    ] {
        let source = format!(
            "%S = type {{ i32, i32 }}\ndefine ptr @f(ptr %p) {{\nentry:\n %q = getelementptr %S, ptr %p, i64 0, {selector}\n ret ptr %q\n}}\n"
        );
        assert!(llvm_parse::parse_module(&source).is_err(), "{selector}");
    }
    let mut module = Module::new();
    let negative = module.add_integer_constant(Type::Integer(32), -1).unwrap();
    assert_eq!(module.gep_struct_index(negative), Ok(u32::MAX as usize));
    let scalable = module
        .add_constant_value(
            Type::Vector {
                count: 2,
                scalable: true,
                element: TypeRef::I32,
            },
            Constant::ZeroInitializer,
        )
        .unwrap();
    assert_eq!(module.gep_struct_index(scalable), Err(IrError::InvalidGep));
    let mut other = Module::new();
    let foreign = other.add_integer_constant(Type::Integer(32), 0).unwrap();
    assert_eq!(
        module.gep_struct_index(foreign),
        Err(IrError::ForeignHandle)
    );
}

#[test]
fn expression_edits_revalidate_full_gep_paths_and_rollback_invalid_selectors() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let gep = constant_gep(&module);
    let Some(Constant::GetElementPtr { operands, .. }) = &module.value(gep).unwrap().constant
    else {
        panic!()
    };
    let selector_slot = operands[2];
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let selector = module
        .add_binary_constant(
            Type::Integer(32),
            Opcode::Add,
            Default::default(),
            [zero, one],
        )
        .unwrap();
    module.set_operand(selector_slot, selector).unwrap();
    let Some(Constant::Binary { operands, .. }) = module.value(selector).unwrap().constant else {
        panic!()
    };
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let uses = module.value(one).unwrap().uses().to_vec();
    let before = stable(&module);
    assert_eq!(
        module.set_operand(operands[1], zero),
        Err(IrError::InvalidGep)
    );
    assert_eq!(module.gep_struct_index(selector), Ok(1));
    assert_eq!(module.value(one).unwrap().uses(), uses);
    assert_eq!(stable(&module), before);
    module
        .set_operands(&[(operands[0], one), (operands[1], zero)])
        .unwrap();
    assert_eq!(module.gep_struct_index(selector), Ok(1));
    stable(&module);
}

#[test]
fn lowering_handles_folded_constant_indices_and_preserves_shared_global_users() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let original = constant_gep(&module);
    let layout = DataLayout::for_module(&module);
    assert!(lower_scalar_geps_in_module(&mut module, &layout).unwrap());
    let output = stable(&module);
    assert!(output.contains("load i8, ptr getelementptr (i8, ptr @g, i64 6)"));
    assert!(output.contains("mul i64 %index, 8"));
    assert!(output.contains("i64 -124"));
    assert_eq!(constant_gep(&module), original);
    assert!(!lower_scalar_geps_in_module(&mut module, &layout).unwrap());
    assert_eq!(stable(&module), output);
    assert!(
        module
            .functions()
            .flat_map(|(_, f)| f.blocks())
            .flat_map(|&block| module.block(block).unwrap().instructions())
            .all(
                |&id| module.instruction(id).unwrap().opcode != Opcode::GetElementPtr
                    || module
                        .instruction(id)
                        .unwrap()
                        .gep_properties()
                        .unwrap()
                        .source_element_type
                        == TypeRef::I8
            )
    );
}

#[test]
fn undecidable_sequential_constants_keep_their_original_offset_terms() {
    for index in ["undef", "poison", "ptrtoint (ptr @g to i64)"] {
        let source = format!(
            "@g = global i32 0\ndefine ptr @f(ptr %p) {{\nentry:\n %q = getelementptr i32, ptr %p, i64 {index}\n ret ptr %q\n}}\n"
        );
        let module = llvm_parse::parse_module(&source).unwrap();
        let (_, function) = module.functions().next().unwrap();
        let gep = module.block(function.blocks()[0]).unwrap().instructions()[0];
        let slot = module
            .instruction(gep)
            .unwrap()
            .gep_operands()
            .unwrap()
            .indices[0];
        let original = module.operand(slot).unwrap().value.unwrap();
        let offset = decompose_gep(&module, gep, &DataLayout::for_module(&module)).unwrap();
        assert_eq!(offset.constant.to_string(), "0");
        assert_eq!(offset.terms.len(), 1);
        assert_eq!(offset.terms[0].index, original);
        assert_eq!(offset.terms[0].stride.to_string(), "4");
        stable(&module);
    }
}
