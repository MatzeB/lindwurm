use llparse::llvm_ir::{
    DataLayout, GepError, IrError, Module, Opcode, Type, decompose_gep, decompose_gep_constant,
};
use llparse::{llvm_parse, llvm_print};

fn geps(module: &Module) -> Vec<llparse::llvm_ir::InstructionId> {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&block| module.block(block).unwrap().instructions())
        .copied()
        .filter(|&id| module.instruction(id).unwrap().opcode == Opcode::GetElementPtr)
        .collect()
}

#[test]
fn decomposition_keeps_symbolic_indices_and_named_aggregate_layout() {
    let source = include_str!("../fixtures/strength_reduce_aggregate_gep.ll");
    let mut module = llvm_parse::parse(source).unwrap();
    let layout = DataLayout::for_module_with_default(
        &module,
        llparse::llvm_transform::x86_default_data_layout(),
    );
    let gep = geps(&module)[0];
    let (_, function) = module.functions().next().unwrap();
    let base = function.arguments()[0];
    let index = function.arguments()[1];
    let offset = decompose_gep(&module, gep, &layout).unwrap();
    assert_eq!(offset.base, base);
    assert_eq!(offset.index_bits, 64);
    assert_eq!(offset.constant.to_string(), "24");
    assert_eq!(offset.terms.len(), 1);
    assert_eq!(offset.terms[0].index, index);
    assert_eq!(offset.terms[0].stride.to_string(), "40");
    let before = llvm_print::print_module(&module).unwrap();
    assert_eq!(decompose_gep(&module, gep, &layout).unwrap(), offset);
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    module.set_name(index, Some("renamed".into())).unwrap();
    assert_eq!(decompose_gep(&module, gep, &layout).unwrap(), offset);
}

#[test]
fn decomposition_retains_index_arithmetic_and_term_order() {
    let source = "define ptr @f(ptr %p, i8 %i, i16 %j) {\nentry:\n  %next = add i8 %i, 1\n  %q = getelementptr [2 x [3 x i64]], ptr %p, i8 %next, i16 %j, i32 2\n  ret ptr %q\n}\n";
    let module = llvm_parse::parse(source).unwrap();
    let layout = DataLayout::for_module_with_default(
        &module,
        &llvm_parse::parse_data_layout("e-i64:64").unwrap(),
    );
    let (_, function) = module.functions().next().unwrap();
    let next = module
        .instruction(module.block(function.blocks()[0]).unwrap().instructions()[0])
        .unwrap()
        .result
        .unwrap();
    let offset = decompose_gep(&module, geps(&module)[0], &layout).unwrap();
    assert_eq!(
        offset
            .terms
            .iter()
            .map(|term| (term.index, term.stride.to_string()))
            .collect::<Vec<_>>(),
        vec![(next, "48".into()), (function.arguments()[2], "24".into())]
    );
    assert_eq!(offset.constant.to_string(), "16");
}

#[test]
fn indices_use_address_space_index_width_and_signed_booleans() {
    let source = "target datalayout = \"e-p:64:64-p3:64:64:64:16\"\ndefine ptr addrspace(3) @f(ptr addrspace(3) %p, i128 %i) {\nentry:\n  %q = getelementptr [3 x i32], ptr addrspace(3) %p, i128 %i, i1 true\n  ret ptr addrspace(3) %q\n}\n";
    let module = llvm_parse::parse(source).unwrap();
    let layout = DataLayout::for_module(&module);
    let offset = decompose_gep(&module, geps(&module)[0], &layout).unwrap();
    assert_eq!(layout.pointer_size_bits(3).unwrap(), 64);
    assert_eq!(offset.index_bits, 16);
    assert_eq!(offset.terms[0].stride.to_string(), "12");
    assert_eq!(offset.constant.to_string(), "-4");
}

#[test]
fn arbitrary_width_indices_and_offsets_do_not_use_host_integer_limits() {
    let source = "target datalayout = \"e-p:128:128:128:128\"\n@g = global i8 0\n@p = global ptr getelementptr (i8, ptr @g, i256 -170141183460469231731687303715884105729)\ndefine ptr @f(ptr %p) {\nentry:\n  %q = getelementptr i8, ptr %p, i256 -170141183460469231731687303715884105729\n  ret ptr %q\n}\n";
    let module = llvm_parse::parse(source).unwrap();
    let layout = DataLayout::for_module(&module);
    let constant = module
        .operand(module.globals().nth(1).unwrap().1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    for offset in [
        decompose_gep(&module, geps(&module)[0], &layout).unwrap(),
        decompose_gep_constant(&module, constant, &layout).unwrap(),
    ] {
        assert_eq!(offset.index_bits, 128);
        assert!(offset.terms.is_empty());
        assert_eq!(
            offset.constant.to_string(),
            "170141183460469231731687303715884105727"
        );
    }
}

#[test]
fn vector_element_stride_uses_store_size_and_rejects_bit_addressing() {
    let source = "define ptr @f(ptr %p, i64 %i) {\nentry:\n  %a = getelementptr [3 x i24], ptr %p, i32 0, i64 %i\n  %v = getelementptr <3 x i24>, ptr %p, i32 0, i64 %i\n  ret ptr %v\n}\n";
    let module = llvm_parse::parse(source).unwrap();
    let layout = DataLayout::for_module(&module);
    let ids = geps(&module);
    assert_eq!(
        decompose_gep(&module, ids[0], &layout).unwrap().terms[0]
            .stride
            .to_string(),
        "4"
    );
    assert_eq!(
        decompose_gep(&module, ids[1], &layout).unwrap().terms[0]
            .stride
            .to_string(),
        "3"
    );
    let module = llvm_parse::parse(source.replace("i24", "i1")).unwrap();
    assert_eq!(
        decompose_gep(&module, geps(&module)[1], &layout),
        Err(GepError::NonByteAddressableElement)
    );
}

#[cfg(debug_assertions)]
#[test]
fn unsupported_shapes_and_foreign_handles_fail_without_changes() {
    let source = "define <2 x ptr> @v(<2 x ptr> %p, i64 %i) {\nentry:\n  %q = getelementptr i32, <2 x ptr> %p, i64 %i\n  ret <2 x ptr> %q\n}\n";
    let module = llvm_parse::parse(source).unwrap();
    let layout = DataLayout::for_module(&module);
    let gep = geps(&module)[0];
    assert_eq!(
        decompose_gep(&module, gep, &layout),
        Err(GepError::VectorResult)
    );
    assert_eq!(
        decompose_gep(&Module::new(), gep, &layout),
        Err(GepError::Ir(IrError::ForeignHandle))
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let source = "define ptr @s(ptr %p) {\nentry:\n  %q = getelementptr <vscale x 2 x i32>, ptr %p, i32 1\n  ret ptr %q\n}\n";
    let module = llvm_parse::parse(source).unwrap();
    assert!(matches!(
        decompose_gep(&module, geps(&module)[0], &layout),
        Err(GepError::Layout(_))
    ));
}

#[test]
fn rebuilding_shared_constants_does_not_rewrite_existing_users() {
    let source = "@g = global i32 0\n@h = global i32 1\n@a = global [2 x ptr] [ptr @g, ptr @g]\n@b = global [2 x ptr] [ptr @g, ptr @g]\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let global = module.globals().nth(1).unwrap().1.value;
    let original = module
        .operand(module.globals().nth(2).unwrap().1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    let rebuilt = module
        .rebuild_constant(original, &[global, global])
        .unwrap();
    assert_ne!(rebuilt, original);
    assert_eq!(
        module.rebuild_constant(original, &[global, global]),
        Ok(rebuilt)
    );
    assert_eq!(module.value(original).unwrap().uses().len(), 2);
    assert!(module.value(rebuilt).unwrap().uses().is_empty());
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let one = module
        .add_constant_value(
            Type::Integer(32),
            llparse::llvm_ir::Constant::Integer(llvm_parse::parse_decimal_integer("1").unwrap()),
        )
        .unwrap();
    assert_eq!(
        module.rebuild_constant(original, &[one, one]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(
        module.rebuild_constant(original, &[global]),
        Err(IrError::InvalidOperandCount)
    );
    assert_eq!(module.verify(), Ok(()));
}
