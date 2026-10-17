use llparse::llvm_ir::{
    DataLayout, FunctionId, InstructionData, IntegerFlags, IrError, Module, Opcode,
};
use llparse::llvm_passes::{
    X86_DEFAULT_DATA_LAYOUT, lower_scalar_geps, reduce_scaled_address_loop,
    x86_strength_reduce_with_layout,
};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("fixtures/strength_reduce_scaled_address.ll");
fn function(module: &Module) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name(f.value).unwrap() == Some("f"))
        .unwrap()
        .0
}
fn prepare(source: &str) -> Module {
    let mut module = llvm_parse::parse_module(source).unwrap();
    let f = function(&module);
    let layout = DataLayout::new(X86_DEFAULT_DATA_LAYOUT).unwrap();
    lower_scalar_geps(&mut module, f, &layout).unwrap();
    module
}
fn without_names(mut module: Module) -> String {
    let f = function(&module);
    let values: Vec<_> = module
        .function(f)
        .unwrap()
        .arguments()
        .iter()
        .copied()
        .chain(module.function(f).unwrap().blocks().iter().flat_map(|&b| {
            let block = module.block(b).unwrap();
            std::iter::once(block.value).chain(
                block
                    .instructions()
                    .iter()
                    .filter_map(|&i| module.instruction(i).unwrap().result),
            )
        }))
        .collect();
    for value in values {
        module.set_name(value, None).unwrap();
    }
    llvm_print::print_module(&module).unwrap()
}

#[test]
fn loads_and_stores_match_legacy_strength_reduction_with_stable_handles() {
    for bits in [16, 32, 64] {
        for load in [false, true] {
            let source = SOURCE.replace("i32", &format!("i{bits}"));
            let source = if load {
                source.replace(
                    &format!("store i{bits} 0, ptr %a"),
                    &format!("%x = load i{bits}, ptr %a"),
                )
            } else {
                source
            };
            let mut module = prepare(&source);
            let f = function(&module);
            let blocks = module.function(f).unwrap().blocks().to_vec();
            let body = module.block(blocks[1]).unwrap().instructions().to_vec();
            let identities: Vec<_> = body
                .iter()
                .map(|&id| {
                    let i = module.instruction(id).unwrap();
                    (id, i.result, i.operands().to_vec())
                })
                .collect();
            assert!(reduce_scaled_address_loop(&mut module, f).unwrap());
            assert_eq!(module.function(f).unwrap().blocks(), blocks);
            for (id, result, slots) in identities {
                let instruction = module.instruction(id).unwrap();
                assert_eq!(instruction.result, result);
                assert_eq!(instruction.operands(), slots);
            }
            assert_eq!(module.instruction(body[1]).unwrap().opcode, Opcode::Shl);
            let printed = llvm_print::print_module(&module).unwrap();
            assert_eq!(
                llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
                printed
            );
            assert!(!reduce_scaled_address_loop(&mut module, f).unwrap());
            assert_eq!(llvm_print::print_module(&module).unwrap(), printed);
            let mut legacy = llvm_parse::syntax::parse(&source).unwrap();
            let f = legacy
                .items
                .iter_mut()
                .find_map(|item| match item {
                    llparse::llvm_ir::syntax::Item::Function(f) => Some(f),
                    _ => None,
                })
                .unwrap();
            assert!(
                x86_strength_reduce_with_layout(
                    f,
                    &DataLayout::new(X86_DEFAULT_DATA_LAYOUT).unwrap()
                )
                .unwrap()
            );
            let expected =
                llvm_parse::parse_module(&llvm_print::syntax::print_module(&legacy)).unwrap();
            assert_eq!(without_names(module), without_names(expected));
        }
    }
}

#[test]
fn memory_properties_and_metadata_survive_while_multiply_flags_are_dropped() {
    let prepared = llvm_print::print_module(&prepare(SOURCE)).unwrap();
    let source = prepared
        .replace("mul i64", "mul nuw nsw i64")
        .replace(
            "store i32 0, ptr %a",
            "store atomic volatile i32 0, ptr %a monotonic, align 4, !custom !{}",
        )
        .replace("icmp eq", "icmp samesign eq");
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let f = function(&module);
    let body = module
        .block(module.function(f).unwrap().blocks()[1])
        .unwrap()
        .instructions()
        .to_vec();
    let properties = module.instruction(body[3]).unwrap().data().clone();
    let metadata = module.instruction(body[3]).unwrap().metadata().to_vec();
    let next_properties = module.instruction(body[4]).unwrap().data().clone();
    let compare_properties = module.instruction(body[5]).unwrap().data().clone();
    assert!(reduce_scaled_address_loop(&mut module, f).unwrap());
    assert_eq!(
        module.instruction(body[1]).unwrap().data(),
        &InstructionData::IntegerArithmetic(IntegerFlags::default())
    );
    assert_eq!(module.instruction(body[3]).unwrap().data(), &properties);
    assert_eq!(module.instruction(body[3]).unwrap().metadata(), metadata);
    assert_eq!(
        module.instruction(body[4]).unwrap().data(),
        &next_properties
    );
    assert_eq!(
        module.instruction(body[5]).unwrap().data(),
        &compare_properties
    );
    module.verify().unwrap();
}

#[test]
fn unprepared_and_nonmatching_loops_are_unchanged() {
    let prepared = llvm_print::print_module(&prepare(SOURCE)).unwrap();
    for source in [
        SOURCE.into(),
        prepared.replace("mul i64 %i, 4", "mul i64 %i, 3"),
        prepared.replace("store i32 0", "store i16 0"),
        prepared.replace("icmp eq", "icmp ne"),
        prepared.replace("[ 0, %entry ]", "[ 1, %entry ]"),
    ] {
        let mut module = llvm_parse::parse_module(&source).unwrap();
        let f = function(&module);
        let before = llvm_print::print_module(&module).unwrap();
        assert!(
            !reduce_scaled_address_loop(&mut module, f).unwrap(),
            "{source}"
        );
        assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    }
}

#[test]
fn commuted_multiply_unnamed_values_and_nonstandard_layout_work() {
    let prepared = llvm_print::print_module(&prepare(SOURCE))
        .unwrap()
        .replace("mul i64 %i, 4", "mul i64 4, %i");
    let mut module = llvm_parse::parse_module(&prepared).unwrap();
    let f = function(&module);
    let blocks = module.function(f).unwrap().blocks().to_vec();
    module
        .set_block_order(f, &[blocks[0], blocks[2], blocks[1]])
        .unwrap();
    let mut module = llvm_parse::parse_module(&without_names(module)).unwrap();
    let f = function(&module);
    assert!(reduce_scaled_address_loop(&mut module, f).unwrap());
    module.verify().unwrap();
    // Index width and pointer address space come from the typed graph, rather
    // than hard-coded i64/AS0 assumptions in the original syntax matcher.
    let source = prepared
        .replace("i64", "i32")
        .replace("ptr %", "ptr addrspace(3) %");
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let f = function(&module);
    assert!(reduce_scaled_address_loop(&mut module, f).unwrap());
    module.verify().unwrap();
}

#[test]
fn foreign_function_is_rejected_before_mutation() {
    let mut module = prepare(SOURCE);
    let other = prepare(SOURCE);
    let before = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        reduce_scaled_address_loop(&mut module, function(&other)),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
}
