use llparse::llvm_ir::{FunctionId, InstructionData, IntegerFlags, IrError, Module, Opcode};
use llparse::llvm_passes::{
    form_lcssa, lower_scalar_geps, reduce_scaled_address_loop, remove_trivial_phis, simplify_loop,
    x86_default_data_layout,
};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/strength_reduce_scaled_address.ll");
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
    let layout = x86_default_data_layout().clone();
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
fn loads_and_stores_match_python_apart_from_reused_counter_flags() {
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
            let expected = match (bits, load) {
                (16, false) => include_str!("../fixtures/python_passes/scaled_store_i16.ll"),
                (16, true) => include_str!("../fixtures/python_passes/scaled_load_i16.ll"),
                (32, false) => include_str!("../fixtures/python_passes/scaled_store_i32.ll"),
                (32, true) => include_str!("../fixtures/python_passes/scaled_load_i32.ll"),
                (64, false) => include_str!("../fixtures/python_passes/scaled_store_i64.ll"),
                (64, true) => include_str!("../fixtures/python_passes/scaled_load_i64.ll"),
                _ => unreachable!(),
            };
            let expected = llvm_parse::parse_module(expected).unwrap();
            // Python's general expander drops flags when reusing this counter
            // (PY-017). This pattern rewrite adds no counter uses, so retaining
            // its source promises is valid. Check that exact difference before
            // normalizing this one instruction for the remaining IR comparison.
            let flags = module
                .instruction(body[4])
                .unwrap()
                .integer_flags()
                .unwrap();
            assert!(flags.nuw && flags.nsw);
            let expected_loop = expected.function(function(&expected)).unwrap().blocks()[1];
            let expected_update = expected.block(expected_loop).unwrap().instructions()[4];
            assert_eq!(
                expected.instruction(expected_update).unwrap().opcode,
                Opcode::Add
            );
            assert_eq!(
                expected
                    .instruction(expected_update)
                    .unwrap()
                    .integer_flags(),
                Some(IntegerFlags::default())
            );
            module
                .set_integer_flags(body[4], IntegerFlags::default())
                .unwrap();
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
        prepared.replace("mul i64 %i, 4", "mul i64 %i, -1"),
        prepared.replace("mul i64 %i, 4", "mul i64 %i, %n"),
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

#[test]
fn prepared_branching_loads_compose_with_lcssa_and_phi_cleanup() {
    let mut module = llvm_parse::parse_module(include_str!(
        "../fixtures/strength_reduce_branching_scaled_load.ll"
    ))
    .unwrap();
    let f = function(&module);
    let header = module.function(f).unwrap().blocks()[2];
    assert_eq!(
        simplify_loop(&mut module, header).unwrap().unwrap().len(),
        1
    );
    let order = module.function(f).unwrap().blocks().to_vec();
    let added = form_lcssa(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 1);
    lower_scalar_geps(&mut module, f, x86_default_data_layout()).unwrap();
    let body = module.block(header).unwrap().instructions().to_vec();
    let load = body[3];
    let result = module.instruction(load).unwrap().result;
    assert!(reduce_scaled_address_loop(&mut module, f).unwrap());
    assert_eq!(remove_trivial_phis(&mut module, &added).unwrap(), 1);
    assert_eq!(module.function(f).unwrap().blocks(), order);
    assert_eq!(module.instruction(load).unwrap().result, result);
    assert_eq!(module.instruction(body[1]).unwrap().opcode, Opcode::Shl);
    module.verify().unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    assert!(!reduce_scaled_address_loop(&mut module, f).unwrap());
}

#[test]
fn every_eligible_scaled_loop_is_reduced_with_surrounding_code_unchanged() {
    let mut module = prepare(include_str!(
        "../fixtures/strength_reduce_sequential_scaled_addresses.ll"
    ));
    let f = function(&module);
    let blocks = module.function(f).unwrap().blocks().to_vec();
    let outside: Vec<_> = [blocks[0], blocks[2], blocks[4]]
        .into_iter()
        .flat_map(|b| module.block(b).unwrap().instructions().iter().copied())
        .map(|id| {
            (
                id,
                module.instruction(id).unwrap().data().clone(),
                module
                    .instruction(id)
                    .unwrap()
                    .operands()
                    .iter()
                    .map(|&slot| (slot, module.operand(slot).unwrap().value))
                    .collect::<Vec<_>>(),
            )
        })
        .collect();
    assert!(reduce_scaled_address_loop(&mut module, f).unwrap());
    for header in [blocks[1], blocks[3]] {
        assert_eq!(
            module
                .instruction(module.block(header).unwrap().instructions()[1])
                .unwrap()
                .opcode,
            Opcode::Shl
        );
    }
    assert_eq!(module.function(f).unwrap().blocks(), blocks);
    for (id, data, inputs) in outside {
        assert_eq!(module.instruction(id).unwrap().data(), &data);
        for (slot, value) in inputs {
            assert_eq!(module.operand(slot).unwrap().value, value);
        }
    }
    assert!(!reduce_scaled_address_loop(&mut module, f).unwrap());
    module.verify().unwrap();
}

#[test]
fn an_unsupported_scale_does_not_prevent_other_loops_from_being_reduced() {
    let source = llvm_print::print_module(&prepare(include_str!(
        "../fixtures/strength_reduce_sequential_scaled_addresses.ll"
    )))
    .unwrap()
    .replace("mul i64 %i1, 4", "mul i64 %i1, 3");
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let f = function(&module);
    let blocks = module.function(f).unwrap().blocks().to_vec();
    let first_scale = module.block(blocks[1]).unwrap().instructions()[1];
    let second_scale = module.block(blocks[3]).unwrap().instructions()[1];
    assert!(reduce_scaled_address_loop(&mut module, f).unwrap());
    assert_eq!(module.instruction(first_scale).unwrap().opcode, Opcode::Mul);
    assert_eq!(
        module.instruction(second_scale).unwrap().opcode,
        Opcode::Shl
    );
    module.verify().unwrap();
}

#[test]
fn nonzero_start_and_nonunit_step_with_escaped_values_match_python() {
    let mut module =
        llvm_parse::parse(include_str!("../fixtures/strength_reduce_lcssa.ll")).unwrap();
    let f = function(&module);
    let report = llparse::llvm_passes::x86_strength_reduce(&mut module, f).unwrap();
    // The general formula solution makes the address counter, as in Python.
    assert!(report.changed());
    assert_eq!(report.loops[0].temporary_phis, 1);
    assert_eq!(report.loops[0].removed_phis, 1);
    let text = llvm_print::print_module(&module).unwrap();
    module.verify().unwrap();
    let expected =
        llvm_parse::parse(include_str!("../fixtures/python_passes/nonunit_address.ll")).unwrap();
    assert_eq!(without_names(module), without_names(expected));
    assert!(text.contains("shl i64 %i, 3"));
    assert!(text.contains("%r = mul i64 %i.next, 7"));
}

#[test]
fn multiple_address_scales_and_unrelated_instructions_keep_identity_and_swap_exit_once() {
    let source = "declare void @observe()\ndefine void @f(ptr %p, i64 %n) {\nentry:\n br label %loop\nloop:\n %i = phi i64 [5, %entry], [%next, %loop]\n %extra = xor i64 %i, %n\n %a = mul i64 %i, 4\n call void @observe()\n %pa = getelementptr i8, ptr %p, i64 %a\n %x = load i32, ptr %pa\n %b = mul i64 8, %i\n %pb = getelementptr i8, ptr %p, i64 %b\n store i64 0, ptr %pb\n %next = add i64 %i, 3\n %stop = icmp eq i64 %next, %n\n br i1 %stop, label %exit, label %loop\nexit:\n ret void\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let f = function(&module);
    let body = module
        .block(module.function(f).unwrap().blocks()[1])
        .unwrap()
        .instructions()
        .to_vec();
    let before: Vec<_> = body
        .iter()
        .map(|&id| {
            (
                id,
                module.instruction(id).unwrap().result,
                module.instruction(id).unwrap().operands().to_vec(),
            )
        })
        .collect();
    assert!(reduce_scaled_address_loop(&mut module, f).unwrap());
    for (id, result, slots) in before {
        assert_eq!(module.instruction(id).unwrap().result, result);
        assert_eq!(module.instruction(id).unwrap().operands(), slots);
    }
    assert_eq!(
        body.iter()
            .filter(|&&id| module.instruction(id).unwrap().opcode == Opcode::Shl)
            .count(),
        2
    );
    let compare = module.instruction(body[body.len() - 2]).unwrap();
    assert_eq!(
        module.operand(compare.operands()[0]).unwrap().value,
        Some(module.function(f).unwrap().arguments()[1])
    );
    module.verify().unwrap();
    let text = llvm_print::print_module(&module).unwrap();
    assert!(!reduce_scaled_address_loop(&mut module, f).unwrap());
    assert_eq!(llvm_print::print_module(&module).unwrap(), text);
}

#[test]
fn casts_separate_latches_extra_users_and_arbitrary_exit_predicates_are_supported() {
    let source = "define void @f(ptr %p, i64 %n, i64 %start) {\nentry:\n br label %loop\nloop:\n %i = phi i64 [%start, %entry], [%next, %latch]\n br label %work\nwork:\n %index = trunc i64 %i to i32\n %scaled = mul nsw i32 %index, 4\n %address = getelementptr i8, ptr %p, i32 %scaled\n store atomic volatile i32 0, ptr %address monotonic, align 4\n %extra = add i32 %scaled, 7\n br label %latch\nlatch:\n %next = add nuw i64 %i, 2\n %stop = icmp ult i64 %next, %n\n br i1 %stop, label %loop, label %exit\nexit:\n ret void\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let f = function(&module);
    let before: Vec<_> = module
        .function(f)
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .map(|&id| {
            (
                id,
                module.instruction(id).unwrap().data().clone(),
                module.instruction(id).unwrap().result,
            )
        })
        .collect();
    let scale = before
        .iter()
        .find(|(id, _, _)| module.instruction(*id).unwrap().opcode == Opcode::Mul)
        .unwrap()
        .0;
    assert!(reduce_scaled_address_loop(&mut module, f).unwrap());
    for (id, data, result) in before {
        assert_eq!(module.instruction(id).unwrap().result, result);
        if id != scale {
            assert_eq!(module.instruction(id).unwrap().data(), &data);
        }
    }
    assert_eq!(module.instruction(scale).unwrap().opcode, Opcode::Shl);
    module.verify().unwrap();
    let source = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&source).unwrap()).unwrap(),
        source
    );
}

#[test]
fn narrow_and_wide_cast_indices_use_unsigned_scale_bits_without_overshifting() {
    use num_traits::ToPrimitive;
    for (bits, factor, shift) in [(2, 2, 1), (3, 4, 2), (4, 8, 3), (7, 8, 3), (128, 8, 3)] {
        let access = factor * 8;
        let source = format!(
            "define void @f(ptr %p, i64 %n) {{\nentry:\n br label %loop\nloop:\n %i = phi i64 [0, %entry], [%next, %loop]\n %index = trunc i64 %i to i{bits}\n %scaled = mul i{bits} %index, {factor}\n %address = getelementptr i8, ptr %p, i{bits} %scaled\n store i{access} 0, ptr %address\n %next = add i64 %i, 3\n %stop = icmp eq i64 %next, %n\n br i1 %stop, label %exit, label %loop\nexit:\n ret void\n}}\n"
        );
        let source = if bits > 64 {
            source.replace("trunc i64", "sext i64")
        } else {
            source
        };
        let mut module = llvm_parse::parse(&source).unwrap();
        let f = function(&module);
        let scale = module
            .block(module.function(f).unwrap().blocks()[1])
            .unwrap()
            .instructions()[2];
        assert!(reduce_scaled_address_loop(&mut module, f).unwrap());
        let instruction = module.instruction(scale).unwrap();
        assert_eq!(instruction.opcode, Opcode::Shl);
        let amount = module
            .operand(instruction.operands()[1])
            .unwrap()
            .value
            .unwrap();
        let llparse::llvm_ir::IntegerConstantFold::Value(amount) =
            module.fold_integer_constant(amount).unwrap()
        else {
            panic!("expected shift")
        };
        assert_eq!(amount.to_bigint().to_u32(), Some(shift));
        if bits <= 7 {
            let mask = (1_u64 << bits) - 1;
            for index in 0..=mask {
                assert_eq!(
                    index.wrapping_mul(factor as u64) & mask,
                    index.wrapping_shl(shift) & mask
                );
            }
        }
        module.verify().unwrap();
    }
}

#[test]
fn nonunit_starts_and_inequality_tests_are_positive_matches_not_layout_restrictions() {
    let prepared = llvm_print::print_module(&prepare(SOURCE)).unwrap();
    for source in [
        prepared.replace("icmp eq", "icmp ne"),
        prepared.replace("[ 0, %entry ]", "[ 1, %entry ]"),
        prepared.replace("add nuw nsw i64 %i, 1", "add i64 %i, -3"),
    ] {
        let mut module = llvm_parse::parse(&source).unwrap();
        let f = function(&module);
        assert!(reduce_scaled_address_loop(&mut module, f).unwrap());
        module.verify().unwrap();
    }
}

#[test]
fn nested_loop_scopes_process_only_the_selected_induction_region() {
    let source = "define void @f(ptr %p, i64 %n) {\nentry:\n br label %outer\nouter:\n %i = phi i64 [0, %entry], [%next, %latch]\n %outer_scale = mul i64 %i, 4\n %op = getelementptr i8, ptr %p, i64 %outer_scale\n store i32 0, ptr %op\n br label %innerpre\ninnerpre:\n br label %inner\ninner:\n %j = phi i64 [0, %innerpre], [%jn, %inner]\n %inner_scale = mul i64 %j, 8\n %ip = getelementptr i8, ptr %p, i64 %inner_scale\n store i64 0, ptr %ip\n %jn = add i64 %j, 1\n %again = icmp ult i64 %jn, %n\n br i1 %again, label %inner, label %latch\nlatch:\n %next = add i64 %i, 1\n %done = icmp eq i64 %next, %n\n br i1 %done, label %exit, label %outer\nexit:\n ret void\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let f = function(&module);
    let blocks = module.function(f).unwrap().blocks().to_vec();
    let (outer, inner) = (blocks[1], blocks[3]);
    let os = module.block(outer).unwrap().instructions()[1];
    let ins = module.block(inner).unwrap().instructions()[1];
    assert!(llparse::llvm_passes::reduce_scaled_address_in_loop(&mut module, outer).unwrap());
    assert_eq!(module.instruction(os).unwrap().opcode, Opcode::Shl);
    assert_eq!(module.instruction(ins).unwrap().opcode, Opcode::Mul);
    assert!(llparse::llvm_passes::reduce_scaled_address_in_loop(&mut module, inner).unwrap());
    assert_eq!(module.instruction(ins).unwrap().opcode, Opcode::Shl);
    assert!(!reduce_scaled_address_loop(&mut module, f).unwrap());
    module.verify().unwrap();
}

#[test]
fn byte_offset_rewrites_are_independent_of_memory_access_type_and_width() {
    let prepared = llvm_print::print_module(&prepare(SOURCE)).unwrap();
    for replacement in [
        "store i16 0",
        "store float 0.0",
        "store <2 x i16> zeroinitializer",
        "store ptr null",
    ] {
        let source = prepared.replace("store i32 0", replacement);
        let mut module = llvm_parse::parse(&source).unwrap();
        let f = function(&module);
        let body = module
            .block(module.function(f).unwrap().blocks()[1])
            .unwrap()
            .instructions()
            .to_vec();
        let memory = body
            .iter()
            .copied()
            .find(|&id| module.instruction(id).unwrap().opcode == Opcode::Store)
            .unwrap();
        let slots = module.instruction(memory).unwrap().operands().to_vec();
        let properties = module.instruction(memory).unwrap().data().clone();
        assert!(reduce_scaled_address_loop(&mut module, f).unwrap());
        assert_eq!(module.instruction(memory).unwrap().operands(), slots);
        assert_eq!(module.instruction(memory).unwrap().data(), &properties);
        module.verify().unwrap();
        let text = llvm_print::print_module(&module).unwrap();
        assert_eq!(
            llvm_print::print_module(&llvm_parse::parse(&text).unwrap()).unwrap(),
            text
        );
    }
}
