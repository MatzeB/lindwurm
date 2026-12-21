use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::TypeTable;
use llparse::llvm_ir::{
    Attribute, AttributeKind, CallingConvention, Constant, FastMathFlags, FcmpPredicate,
    FcmpProperties, InstructionForm, IrError, MetadataNodeData, MetadataValue, Module, Opcode,
    Type, ValueKind,
};
use llparse::{llvm_parse, llvm_print};

#[test]
fn module_layout_defaults_resolve_named_types_and_defer_to_explicit_layouts() {
    use llparse::llvm_ir::DataLayout;
    let mut module: Module = llvm_parse::parse("%Pair = type { i8, i64 }\n").unwrap();
    let fallback = llvm_parse::parse_data_layout("e-p:32:32-i64:32").unwrap();
    let pair = Type::Named("Pair".into());
    let layout = DataLayout::for_module_with_default(&module, &fallback);
    assert_eq!(layout.pointer_size_bits(0).unwrap(), 32);
    assert_eq!(layout.alloc_size(TypeTable::fixed(), &pair).unwrap(), 12);
    module.set_target_data_layout(llvm_parse::parse_data_layout("e-p:64:64-i64:64").unwrap());
    let layout = DataLayout::for_module_with_default(&module, &fallback);
    assert_eq!(layout.pointer_size_bits(0).unwrap(), 64);
    assert_eq!(layout.alloc_size(TypeTable::fixed(), &pair).unwrap(), 16);
    module.set_target_data_layout(DataLayout::default());
    let explicit = DataLayout::for_module_with_default(&module, &fallback);
    assert_eq!(explicit.alloc_size(TypeTable::fixed(), &pair).unwrap(), 12);
    assert_eq!(explicit.pointer_size_bits(0).unwrap(), 64);
    module.clear_target_data_layout();
    assert_eq!(
        DataLayout::for_module_with_default(&module, &fallback)
            .alloc_size(TypeTable::fixed(), &pair)
            .unwrap(),
        12
    );
}

#[test]
fn calls_accept_linked_constant_callees_and_symbol_wrappers() {
    let source = "define i32 @target(i32 %x) {\nentry:\n  ret i32 %x\n}\n@alias = alias i32 (i32), ptr @target\ndefine i32 @f(i32 %x) {\nentry:\n  %a = call i32 dso_local_equivalent @alias(i32 %x)\n  %b = call i32 no_cfi @target(i32 %a)\n  %c = call i32 inttoptr (i64 1234 to ptr)(i32 %b)\n  ret i32 %c\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let alias = module.indirect_symbols().next().unwrap().1.value;
    let target = module.functions().next().unwrap().1.value;
    let (_, function) = module.functions().nth(1).unwrap();
    let call = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let wrapper = module
        .operand(module.instruction(call).unwrap().operands()[0])
        .unwrap()
        .value
        .unwrap();
    let Constant::SymbolModifier { operand, .. } =
        module.value(wrapper).unwrap().constant().unwrap()
    else {
        panic!()
    };
    assert_eq!(module.operand(*operand).unwrap().value, Some(alias));
    module.replace_all_uses(alias, target).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("call i32 dso_local_equivalent @target(i32 %x)"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    assert!(
        llvm_parse::parse_module(
            "define void @bad(i32 %x) {\nentry:\n  call void %x()\n  ret void\n}\n"
        )
        .is_err()
    );
}

#[test]
fn symbol_modifiers_preserve_target_address_spaces_and_global_kinds() {
    use llparse::llvm_ir::SymbolModifierKind;
    let source = "@data = addrspace(3) global i32 1\n@wrapped = global ptr addrspace(3) no_cfi @data\ndeclare void @target() addrspace(3)\ndefine void @f() {\nentry:\n  call addrspace(3) void dso_local_equivalent @target()\n  ret void\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let global = module.globals().next().unwrap().1.value;
    assert_eq!(
        module.add_symbol_modifier_constant(SymbolModifierKind::DsoLocalEquivalent, global),
        Err(IrError::InvalidConstant)
    );
    let constant = module
        .add_symbol_modifier_constant(SymbolModifierKind::NoCfi, global)
        .unwrap();
    assert_eq!(
        module.value(constant).unwrap().ty,
        module
            .types()
            .lookup(&Type::Pointer { address_space: 3 })
            .unwrap()
    );
    let other = module
        .add_global_declaration("other", Type::Integer(32), false)
        .unwrap();
    let slot = module
        .value(constant)
        .unwrap()
        .constant()
        .unwrap()
        .operands()[0];
    assert_eq!(
        module.set_operand(slot, module.global(other).unwrap().value),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn alignments_cover_the_full_llvm_range_and_reject_larger_powers_of_two() {
    use llparse::llvm_ir::MAX_ALIGNMENT;
    let source = "@g = global i32 0, align 4294967296\ndefine i32 @f(ptr %p) align 4294967296 {\nentry:\n  %memory = alloca i32, align 4294967296\n  %load = load i32, ptr %p, align 4294967296\n  %atomic = atomicrmw add ptr %p, i32 1 seq_cst, align 4294967296\n  %cmp = cmpxchg ptr %p, i32 0, i32 1 seq_cst acquire, align 4294967296\n  store i32 %load, ptr %memory, align 4294967296\n  ret i32 %atomic\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let global = module.globals().next().unwrap().0;
    let (function, data) = module.functions().next().unwrap();
    let instructions = module
        .block(data.blocks()[0])
        .unwrap()
        .instructions()
        .to_vec();
    assert_eq!(data.properties().alignment, Some(MAX_ALIGNMENT));
    let mut function_properties = data.properties().clone();
    function_properties.alignment = Some(MAX_ALIGNMENT * 2);
    assert_eq!(
        module.set_function_properties(function, function_properties),
        Err(IrError::InvalidAlignment)
    );
    assert_eq!(
        module.set_global_alignment(global, Some(MAX_ALIGNMENT * 2)),
        Err(IrError::InvalidAlignment)
    );
    let mut alloca = module
        .instruction(instructions[0])
        .unwrap()
        .alloca_properties()
        .unwrap()
        .clone();
    assert_eq!(alloca.alignment, Some(MAX_ALIGNMENT));
    alloca.alignment = Some(MAX_ALIGNMENT * 2);
    assert_eq!(
        module.set_alloca_properties(instructions[0], alloca),
        Err(IrError::InvalidAlloca)
    );
    let mut load = module
        .instruction(instructions[1])
        .unwrap()
        .memory_properties()
        .unwrap();
    assert_eq!(load.alignment, Some(MAX_ALIGNMENT));
    load.alignment = Some(MAX_ALIGNMENT * 2);
    assert_eq!(
        module.set_memory_properties(instructions[1], load),
        Err(IrError::InvalidAlignment)
    );
    let mut atomic = module
        .instruction(instructions[2])
        .unwrap()
        .atomic_rmw_properties()
        .unwrap();
    assert_eq!(atomic.alignment, Some(MAX_ALIGNMENT));
    atomic.alignment = Some(MAX_ALIGNMENT * 2);
    assert_eq!(
        module.set_atomic_rmw_properties(instructions[2], atomic),
        Err(IrError::InvalidAlignment)
    );
    let mut cmp = module
        .instruction(instructions[3])
        .unwrap()
        .cmpxchg_properties()
        .unwrap();
    assert_eq!(cmp.alignment, Some(MAX_ALIGNMENT));
    cmp.alignment = Some(MAX_ALIGNMENT * 2);
    assert_eq!(
        module.set_cmpxchg_properties(instructions[3], cmp),
        Err(IrError::InvalidAlignment)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    assert!(llvm_parse::parse_module(source.replace("4294967296", "8589934592")).is_err());
}

#[test]
fn scalable_splats_link_scalar_values_and_reject_cycles_or_wrong_types() {
    let source = "@g = external global i32\n@h = external global i32\ndefine <vscale x 4 x ptr> @f() {\nentry:\n  ret <vscale x 4 x ptr> splat (ptr @g)\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let globals: Vec<_> = module.globals().map(|(_, global)| global.value).collect();
    let (_, function) = module.functions().next().unwrap();
    let ret = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let splat = module
        .operand(module.instruction(ret).unwrap().operands()[0])
        .unwrap()
        .value
        .unwrap();
    let Constant::Splat(slot) = *module.value(splat).unwrap().constant().unwrap() else {
        panic!()
    };
    assert_eq!(module.uses(globals[0]).unwrap(), &[slot]);
    module.replace_all_uses(globals[0], globals[1]).unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("splat (ptr @h)")
    );
    let wrong = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    assert_eq!(module.set_operand(slot, wrong), Err(IrError::TypeMismatch));
    let ty = Type::Vector {
        count: 2,
        scalable: true,
        element: TypeRef::I32,
    };
    let scalar = module.add_integer_constant(Type::Integer(32), 7).unwrap();
    let vector = module.add_splat_constant(ty.clone(), scalar).unwrap();
    let index = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let extracted = module
        .add_vector_operation_constant(
            Type::Integer(32),
            Opcode::ExtractElement,
            vec![vector, index],
        )
        .unwrap();
    let slot = module.value(vector).unwrap().constant().unwrap().operands()[0];
    assert_eq!(
        module.set_operand(slot, extracted),
        Err(IrError::InvalidConstant)
    );
    assert_eq!(
        module.add_splat_constant(Type::Integer(32), scalar),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(
        module.add_splat_constant(ty.clone(), wrong),
        Err(IrError::TypeMismatch)
    );
    let function = module
        .add_function_signature("local", Type::Void, false, true)
        .unwrap();
    let local = module
        .add_argument(function, Type::Integer(32), None)
        .unwrap();
    assert_eq!(
        module.add_splat_constant(ty, local),
        Err(IrError::CrossFunction)
    );
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn scalable_shuffle_masks_validate_scalar_edits_through_constant_users() {
    let source = "define <vscale x 4 x i32> @f(<vscale x 2 x i32> %x) {\nentry:\n  %r = shufflevector <vscale x 2 x i32> %x, <vscale x 2 x i32> poison, <vscale x 4 x i32> splat (i32 0)\n  ret <vscale x 4 x i32> %r\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let shuffle = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let mask = module
        .operand(module.instruction(shuffle).unwrap().operands()[2])
        .unwrap()
        .value
        .unwrap();
    let slot = module.value(mask).unwrap().constant().unwrap().operands()[0];
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    assert_eq!(
        module.set_operand(slot, one),
        Err(IrError::InvalidShuffleMask)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let ty = Type::Vector {
        count: 2,
        scalable: true,
        element: TypeRef::I32,
    };
    let first = module
        .add_constant_value(ty.clone(), Constant::Poison)
        .unwrap();
    let second = module.add_constant_value(ty, Constant::Undef).unwrap();
    module
        .add_vector_operation_constant(
            Type::Vector {
                count: 4,
                scalable: true,
                element: TypeRef::I32,
            },
            Opcode::ShuffleVector,
            vec![first, second, mask],
        )
        .unwrap();
    let result = module.instruction(shuffle).unwrap().result.unwrap();
    let undef = module
        .add_constant_value(module.value(result).unwrap().ty, Constant::Undef)
        .unwrap();
    module.replace_all_uses(result, undef).unwrap();
    module.erase_instruction(shuffle).unwrap();
    assert_eq!(module.uses(mask).unwrap().len(), 1);
    assert_eq!(
        module.set_operand(slot, one),
        Err(IrError::InvalidShuffleMask)
    );
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn instruction_order_edits_discard_use_permutations_without_changing_uses() {
    let source = "define void @f(i32 %x) {\nentry:\n  %a = add i32 %x, 1\n  %b = mul i32 %x, 2\n  ret void\n  uselistorder i32 %x, { 1, 0 }\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let x = function.arguments()[0];
    let order = function.use_list_orders()[0];
    let instructions = module
        .block(function.blocks()[0])
        .unwrap()
        .instructions()
        .to_vec();
    let uses = module.uses(x).unwrap().to_vec();
    module.set_operand(uses[0], x).unwrap();
    assert!(module.use_list_order_is_active(order).unwrap());
    module
        .move_instruction_before(instructions[1], instructions[0])
        .unwrap();
    assert_eq!(module.uses(x).unwrap(), uses);
    assert!(!module.use_list_order_is_active(order).unwrap());
    let output = llvm_print::print_module(&module).unwrap();
    assert!(!output.contains("uselistorder"));
    assert!(llvm_parse::parse_module(&output).is_ok());
}

#[test]
fn batch_erasure_preserves_external_debug_uses_until_explicit_replacement() {
    let source = "define void @f(i32 %x) {\nentry:\n  %a = add i32 %x, 1\n  #dbg_value(i32 %a, !0, !DIExpression(), !1)\n  ret void\n}\n!0 = !{!\"variable\"}\n!1 = !{!\"location\"}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let x = function.arguments()[0];
    let instruction = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let result = module.instruction(instruction).unwrap().result.unwrap();
    assert_eq!(
        module.erase_instructions(&[instruction]),
        Err(IrError::LiveUses)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    module.replace_all_uses(result, x).unwrap();
    module.erase_instructions(&[instruction]).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("#dbg_value(i32 %x,"));
    assert!(!printed.contains("add i32"));
    assert_eq!(module.verify(), Ok(()));
    assert!(llvm_parse::parse_module(&printed).is_ok());
}

#[cfg(debug_assertions)]
#[test]
fn batch_erasure_tears_down_dead_phi_cycles_and_stale_use_hints() {
    let source = "define void @cycle() {\nentry:\n  br label %loop\nloop:\n  %a = phi i32 [ 0, %entry ], [ %b, %loop ]\n  %b = add i32 %a, %a\n  br label %loop\n  uselistorder i32 %a, { 1, 0 }\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let loop_block = function.blocks()[1];
    let order = function.use_list_orders()[0];
    let instructions = module.block(loop_block).unwrap().instructions().to_vec();
    let a = instructions[0];
    let b = instructions[1];
    let a_value = module.instruction(a).unwrap().result.unwrap();
    let slots = module.instruction(a).unwrap().operands().to_vec();
    assert_eq!(module.erase_instruction(a), Err(IrError::LiveUses));
    let before = llvm_print::print_module(&module).unwrap();
    assert_eq!(module.erase_instructions(&[a]), Err(IrError::LiveUses));
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    let mut foreign = Module::new();
    let other = foreign.add_function("other");
    let block = foreign.append_block(other, None).unwrap();
    let foreign_instruction = foreign
        .append_instruction(block, Opcode::Ret, None, 0)
        .unwrap();
    assert_eq!(
        module.erase_instructions(&[a, foreign_instruction]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    module.erase_instructions(&[a, b, a]).unwrap();
    assert_eq!(
        module.block(loop_block).unwrap().instructions(),
        &[instructions[2]]
    );
    assert!(matches!(module.value(a_value), Err(IrError::InvalidHandle)));
    assert_eq!(module.clear_operand(slots[0]), Err(IrError::InvalidHandle));
    assert!(!module.use_list_order_is_active(order).unwrap());
    assert_eq!(module.verify(), Ok(()));
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(!printed.contains("phi "));
    assert!(!printed.contains("uselistorder"));
    assert!(llvm_parse::parse_module(&printed).is_ok());
}

#[test]
fn explicit_operand_disconnection_preserves_slots_and_reverse_uses() {
    let source = "define i32 @f(i32 %x) {\nentry:\n  %sum = add i32 %x, %x\n  ret i32 %sum\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let x = function.arguments()[0];
    let sum = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let slots = module.instruction(sum).unwrap().operands().to_vec();
    let owner = module.operand(slots[0]).unwrap().owner;
    assert_eq!(module.clear_operand(slots[0]).unwrap(), Some(x));
    assert_eq!(module.clear_operand(slots[0]).unwrap(), None);
    assert_eq!(module.operand(slots[0]).unwrap().owner, owner);
    assert_eq!(module.uses(x).unwrap(), &[slots[1]]);
    assert_eq!(module.verify_links(), Ok(()));
    assert!(module.verify().is_err());
    module.drop_instruction_references(sum).unwrap();
    assert!(module.uses(x).unwrap().is_empty());
    assert_eq!(module.instruction(sum).unwrap().operands(), slots);
    assert_eq!(module.erase_instruction(sum), Err(IrError::LiveUses));
    for slot in slots {
        module.set_operand(slot, x).unwrap();
    }
    assert_eq!(module.verify(), Ok(()));
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
}

#[test]
fn block_splits_keep_exception_edges_and_musttail_sequences_intact() {
    let source = include_str!("../fixtures/value_graph_landingpad.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (function, data) = module
        .functions()
        .find(|(_, data)| !data.declaration)
        .unwrap();
    let entry = data.blocks()[0];
    let normal = data.blocks()[1];
    let exception = data.blocks()[2];
    let invoke = module.block(entry).unwrap().instructions()[0];
    let landingpad = module.block(exception).unwrap().instructions()[0];
    let resume = module.block(exception).unwrap().instructions()[1];
    let continuation = module.split_block_before(invoke, None).unwrap();
    assert_eq!(module.predecessors(normal).unwrap(), [continuation]);
    assert_eq!(module.predecessors(exception).unwrap(), [continuation]);
    let before = llvm_print::print_module(&module).unwrap();
    let count = module.function(function).unwrap().blocks().len();
    assert_eq!(
        module.split_block_before(landingpad, None),
        Err(IrError::InvalidBlockSplit)
    );
    assert_eq!(module.function(function).unwrap().blocks().len(), count);
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    let resume_block = module.split_block_before(resume, None).unwrap();
    assert_eq!(module.instruction(landingpad).unwrap().parent, exception);
    assert_eq!(module.instruction(resume).unwrap().parent, resume_block);
    assert_eq!(module.verify(), Ok(()));
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(llvm_parse::parse_module(&printed).is_ok());

    let mut module = llvm_parse::parse_module("declare i32 @callee(i32)\ndefine i32 @caller(i32 %x) {\nentry:\n  %r = musttail call i32 @callee(i32 %x)\n  ret i32 %r\n}\n").unwrap();
    let (_, data) = module.functions().nth(1).unwrap();
    let block = data.blocks()[0];
    let instructions = module.block(block).unwrap().instructions().to_vec();
    let before = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        module.split_block_before(instructions[1], None),
        Err(IrError::InvalidBlockSplit)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    let target = module.split_block_before(instructions[0], None).unwrap();
    assert_eq!(module.block(target).unwrap().instructions(), instructions);
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn splitting_an_unterminated_block_fails_before_allocating_anything() {
    let mut module = llvm_parse::parse_module_unverified(
        "define i32 @unfinished(i32 %x) {\nentry:\n  %r = add i32 %x, 1\n}\n",
    )
    .unwrap();
    let (function, data) = module.functions().next().unwrap();
    let block = data.blocks()[0];
    let instruction = module.block(block).unwrap().instructions()[0];
    let before = llvm_print::print_module_unverified(&module).unwrap();
    assert_eq!(
        module.split_block_before(instruction, None),
        Err(IrError::InvalidBlockSplit)
    );
    assert_eq!(module.function(function).unwrap().blocks(), &[block]);
    assert_eq!(
        llvm_print::print_module_unverified(&module).unwrap(),
        before
    );
}

#[test]
fn splitting_blocks_preserves_handles_records_and_repeated_phi_edges() {
    use llparse::llvm_ir::BlockItem;
    let source = "define i32 @f(i32 %x, i32 %tag) {\nentry:\n  %first = add i32 %x, 1\n  #dbg_label(!0, !1)\n  %sum = mul i32 %first, 2\n  #dbg_label(!0, !1)\n  switch i32 %tag, label %join [ i32 0, label %join ]\njoin:\n  %result = phi i32 [ %sum, %entry ], [ %sum, %entry ]\n  ret i32 %result\n}\n!0 = !{!\"label\"}\n!1 = !{!\"location\"}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (function, data) = module.functions().next().unwrap();
    let entry = data.blocks()[0];
    let join = data.blocks()[1];
    let instructions = module.block(entry).unwrap().instructions().to_vec();
    let items = module.block(entry).unwrap().items().to_vec();
    let BlockItem::DebugRecord(before) = items[1] else {
        panic!()
    };
    let BlockItem::DebugRecord(after) = items[3] else {
        panic!()
    };
    let sum = instructions[1];
    let result = module.instruction(sum).unwrap().result.unwrap();
    let operands = module.instruction(sum).unwrap().operands().to_vec();
    let uses = module.uses(result).unwrap().to_vec();
    let phi = module.block(join).unwrap().instructions()[0];
    let phi_slots = module.instruction(phi).unwrap().operands().to_vec();
    let continuation = module.split_block_before(sum, None).unwrap();
    assert_eq!(
        module.function(function).unwrap().blocks(),
        &[entry, continuation, join]
    );
    assert_eq!(module.instruction(sum).unwrap().parent, continuation);
    assert_eq!(module.instruction(sum).unwrap().result, Some(result));
    assert_eq!(module.instruction(sum).unwrap().operands(), operands);
    assert_eq!(module.uses(result).unwrap(), uses);
    assert_eq!(module.instruction(phi).unwrap().operands(), phi_slots);
    for index in [1, 3] {
        assert_eq!(
            module.operand(phi_slots[index]).unwrap().value,
            Some(module.block(continuation).unwrap().value)
        );
    }
    assert_eq!(module.successors(entry).unwrap(), [continuation]);
    assert_eq!(module.successors(continuation).unwrap(), [join, join]);
    assert_eq!(
        module.predecessors(join).unwrap(),
        [continuation, continuation]
    );
    assert_eq!(module.debug_record(before).unwrap().parent, entry);
    assert_eq!(module.debug_record(after).unwrap().parent, continuation);
    assert_eq!(
        module.block(continuation).unwrap().items(),
        &[
            BlockItem::Instruction(sum),
            BlockItem::DebugRecord(after),
            BlockItem::Instruction(instructions[2])
        ]
    );
    assert_eq!(module.verify(), Ok(()));
    let printed = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
}

#[test]
fn block_splits_redirect_loop_phi_backedges_and_reject_phi_anchors() {
    let source = "define i32 @loop(i32 %x) {\nentry:\n  br label %loop\nloop:\n  %value = phi i32 [ %x, %entry ], [ %next, %loop ]\n  %next = add i32 %value, 1\n  %done = icmp eq i32 %next, 10\n  br i1 %done, label %exit, label %loop\nexit:\n  ret i32 %next\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (function, data) = module.functions().next().unwrap();
    let entry = data.blocks()[0];
    let loop_block = data.blocks()[1];
    let phi = module.block(loop_block).unwrap().instructions()[0];
    let next = module.block(loop_block).unwrap().instructions()[1];
    let continuation = module
        .split_block_before(next, Some("latch".into()))
        .unwrap();
    assert_eq!(
        module.predecessors(loop_block).unwrap(),
        [entry, continuation]
    );
    let slot = module.instruction(phi).unwrap().operands()[3];
    assert_eq!(
        module.operand(slot).unwrap().value,
        Some(module.block(continuation).unwrap().value)
    );
    assert_eq!(module.verify(), Ok(()));
    let before = llvm_print::print_module(&module).unwrap();
    let count = module.function(function).unwrap().blocks().len();
    assert_eq!(
        module.split_block_before(phi, None),
        Err(IrError::InvalidBlockSplit)
    );
    assert_eq!(module.function(function).unwrap().blocks().len(), count);
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
}

#[cfg(debug_assertions)]
#[test]
fn instruction_moves_preserve_operands_and_reject_cross_function_mutations() {
    let source = "define i32 @f(i32 %x) {\nentry:\n  %a = add i32 %x, 1\n  br label %body\nbody:\n  #dbg_label(!0, !1)\n  %b = mul i32 %a, 2\n  ret i32 %b\n}\n!0 = !{!\"label\"}\n!1 = !{!\"location\"}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (_, data) = module.functions().next().unwrap();
    let entry = data.blocks()[0];
    let body = data.blocks()[1];
    let a = module.block(entry).unwrap().instructions()[0];
    let branch = module.block(entry).unwrap().instructions()[1];
    let b = module.block(body).unwrap().instructions()[0];
    let ret = module.block(body).unwrap().instructions()[1];
    let operands = module.instruction(b).unwrap().operands().to_vec();
    let a_value = module.instruction(a).unwrap().result.unwrap();
    let uses = module.uses(a_value).unwrap().to_vec();
    module.move_instruction_before(b, branch).unwrap();
    assert_eq!(module.block(entry).unwrap().instructions(), &[a, b, branch]);
    assert_eq!(module.instruction(b).unwrap().parent, entry);
    assert_eq!(module.instruction(b).unwrap().operands(), operands);
    assert_eq!(module.uses(a_value).unwrap(), uses);
    assert_eq!(module.verify(), Ok(()));
    module.move_instruction_before(b, b).unwrap();
    module.move_instruction_to_end(b, body).unwrap();
    module.move_instruction_to_end(ret, body).unwrap();
    assert_eq!(module.verify(), Ok(()));
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let other = module.add_function("other");
    let other_block = module.append_block(other, None).unwrap();
    let other_ret = module
        .append_instruction(other_block, Opcode::Ret, None, 0)
        .unwrap();
    let before = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        module.move_instruction_before(b, other_ret),
        Err(IrError::CrossFunction)
    );
    let mut foreign = Module::new();
    let foreign_function = foreign.add_function("foreign");
    let foreign_block = foreign.append_block(foreign_function, None).unwrap();
    assert_eq!(
        module.move_instruction_to_end(b, foreign_block),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
}

#[test]
fn printer_derives_slots_after_names_are_removed_and_instructions_change() {
    let source = "declare i32 @callee(i32)\ndefine i32 @f(i32 %x) {\nentry:\n  %call = call i32 @callee(i32 %x)\n  %sum = add i32 %call, 1\n  ret i32 %sum\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let functions: Vec<_> = module
        .functions()
        .map(|(id, data)| (id, data.value))
        .collect();
    let data = module.function(functions[1].0).unwrap();
    let x = data.arguments()[0];
    let block = data.blocks()[0];
    let instructions = module.block(block).unwrap().instructions().to_vec();
    let call_result = module.instruction(instructions[0]).unwrap().result.unwrap();
    let sum_result = module.instruction(instructions[1]).unwrap().result.unwrap();
    for value in [
        functions[0].1,
        functions[1].1,
        x,
        module.block(block).unwrap().value,
        call_result,
        sum_result,
    ] {
        module.set_name(value, None).unwrap();
    }
    let inserted = module
        .insert_instruction_before(instructions[0], Opcode::Add, Some((TypeRef::I32, None)), 2)
        .unwrap();
    let result = module.instruction(inserted).unwrap().result.unwrap();
    let slots = module.instruction(inserted).unwrap().operands().to_vec();
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    module.set_operand(slots[0], x).unwrap();
    module.set_operand(slots[1], two).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("declare i32 @0(i32)\ndefine i32 @1(i32 %0) {\n1:\n  %2 = add i32 %0, 2\n  %3 = call i32 @0(i32 %0)\n  %4 = add i32 %3, 1\n  ret i32 %4"));
    assert_eq!(module.value_name(result).unwrap(), None);
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    module.erase_instruction(inserted).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("%2 = call i32 @0(i32 %0)\n  %3 = add i32 %2, 1\n  ret i32 %3"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
}

#[test]
fn empty_global_definitions_use_the_slot_after_explicit_numeric_gaps() {
    let source = "@5 = global i8 0\n@\"6\" = global i8 99\n@\"\" = global i8 1\n@\"\" = global i8 2\n@10 = alias i8, ptr @5\n@\"\" = alias i8, ptr @6\n@15 = ifunc ptr (), ptr @20\n@\"\" = ifunc ptr (), ptr @20\ndefine ptr @20() {\n  ret ptr null\n}\ndeclare void @25()\ndeclare ptr @\"\"(ptr)\ndefine void @check(ptr %p) {\nentry:\n  store ptr @6, ptr %p\n  store ptr @\"6\", ptr %p\n  store ptr @7, ptr %p\n  store ptr @11, ptr %p\n  store ptr @16, ptr %p\n  store ptr @26, ptr %p\n  ret void\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(
        output.contains(
            "@0 = global i8 0\n@\"6\" = global i8 99\n@1 = global i8 1\n@2 = global i8 2"
        )
    );
    assert!(output.contains("@4 = alias i8, ptr @1"));
    assert!(output.contains("@6 = ifunc ptr (), ptr @7"));
    assert!(output.contains("declare ptr @9(ptr)"));
    for slot in ["1", "\"6\"", "2", "4", "6", "9"] {
        assert!(output.contains(&format!("store ptr @{slot}, ptr %p")));
    }
    for (_, global) in module.globals() {
        assert!(
            module
                .value_name(global.value)
                .unwrap()
                .is_none_or(|name| name.as_bytes() == Some(b"6"))
        );
    }
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    for invalid in [
        "@5 = global i8 0\n@4 = global i8 1\n",
        "declare void @5()\n@4 = global i8 0\n",
        "@5 = global i8 0\n@\"\" = global i8 1\n@6 = global i8 2\n",
        "@18446744073709551615 = global i8 0\n",
        "@g = global ptr @\"\"\n@\"\" = global i8 0\n",
    ] {
        assert!(llvm_parse::parse_module(invalid).is_err());
    }
}

#[test]
fn empty_local_definitions_consume_argument_block_and_result_slots() {
    let source = "define i32 @f(i32 %\"\") {\n\"\":\n  %\"\" = add i32 %0, 1\n  br label %3\n\"\":\n  ret i32 %2\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        output,
        "define i32 @f(i32 %0) {\n1:\n  %2 = add i32 %0, 1\n  br label %3\n3:\n  ret i32 %2\n}\n"
    );
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    assert!(llvm_parse::parse_module(source.replace("add i32 %0", "add i32 %\"\"")).is_err());
}

#[test]
fn numeric_names_and_slots_have_distinct_identity_and_byte_names_roundtrip() {
    use llparse::llvm_ir::ValueName;
    let source = "@0 = external global i32\n@\"0\" = external global i32\n@ref = global ptr @\"0\"\n@\"\\FE\" = global i32 1\ndeclare i32 @\"\\FF\"(i32)\ndefine i32 @f(i32 %0, i32 %\"0\") {\nentry:\n  %\"\\FD\" = call i32 @\"\\FF\"(i32 %\"0\")\n  %1 = add i32 %0, %\"\\FD\"\n  ret i32 %1\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let globals: Vec<_> = module
        .globals()
        .map(|(_, global)| (global.value, global.initializer))
        .collect();
    assert_ne!(globals[0].0, globals[1].0);
    assert_eq!(
        module.operand(globals[2].1.unwrap()).unwrap().value,
        Some(globals[1].0)
    );
    assert_eq!(
        module.value_name(globals[3].0).unwrap().unwrap().as_bytes(),
        Some(&b"\xfe"[..])
    );
    let (_, function) = module.functions().nth(1).unwrap();
    let first = function.arguments()[0];
    let named_zero = function.arguments()[1];
    assert_ne!(first, named_zero);
    assert_eq!(module.name(first).unwrap(), None);
    assert_eq!(module.name_str(named_zero).unwrap(), Some("0"));
    let call = module.block(function.blocks()[0]).unwrap().instructions()[0];
    assert_eq!(
        module
            .operand(module.instruction(call).unwrap().operands()[1])
            .unwrap()
            .value,
        Some(named_zero)
    );
    module.set_name(named_zero, Some("9".into())).unwrap();
    module
        .set_value_name(globals[3].0, Some(ValueName::Named(vec![0xfc])))
        .unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("i32 %\"9\""));
    assert!(printed.contains("@\"\\FC\" = global i32 1"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
}

#[test]
fn numeric_named_blocks_do_not_alias_implicit_block_slots() {
    let source = "define void @labels() {\nentry:\n  br label %0\n  br label %\"0\"\n\"0\":\n  ret void\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let (function, data) = module.functions().next().unwrap();
    assert_eq!(data.blocks().len(), 3);
    let blocks = data.blocks().to_vec();
    assert_eq!(module.successors(blocks[0]).unwrap(), [blocks[1]]);
    assert_eq!(module.successors(blocks[1]).unwrap(), [blocks[2]]);
    assert_eq!(
        module
            .dominator_tree(function)
            .unwrap()
            .unwrap()
            .immediate_dominator(blocks[2]),
        Some(blocks[1])
    );
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("0:\n  br label %\"0\"\n\"0\":"));
    assert!(llvm_parse::parse_module(&printed).is_ok());
}

#[test]
fn untyped_alias_expressions_infer_pointer_address_spaces() {
    let source = "@g = internal addrspace(1) global i8 42\n@cast = internal alias ptr addrspace(2), addrspacecast(ptr addrspace(1) @g to ptr addrspace(3))\n@gep = internal alias i8, getelementptr(i8, ptr addrspace(1) @g, i64 0)\n@bits = internal alias i8, bitcast(ptr addrspace(1) @g to ptr addrspace(1))\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let aliases: Vec<_> = module
        .indirect_symbols()
        .map(|(_, symbol)| symbol)
        .collect();
    assert_eq!(
        module.value(aliases[0].value).unwrap().ty,
        module
            .types()
            .lookup(&Type::Pointer { address_space: 3 })
            .unwrap()
    );
    assert_eq!(
        module.value(aliases[1].value).unwrap().ty,
        module
            .types()
            .lookup(&Type::Pointer { address_space: 1 })
            .unwrap()
    );
    assert_eq!(
        module.value(aliases[2].value).unwrap().ty,
        module
            .types()
            .lookup(&Type::Pointer { address_space: 1 })
            .unwrap()
    );
    let target = module.operand(aliases[0].target).unwrap().value.unwrap();
    assert_eq!(
        module.value(target).unwrap().ty,
        module
            .types()
            .lookup(&Type::Pointer { address_space: 3 })
            .unwrap()
    );
    let constant = module.value(target).unwrap().constant().unwrap();
    let global = module.globals().next().unwrap().1.value;
    assert_eq!(
        module.operand(constant.operands()[0]).unwrap().value,
        Some(global)
    );
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains(
        "alias ptr addrspace(2), addrspacecast (ptr addrspace(1) @g to ptr addrspace(3))"
    ));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
}

#[test]
fn floating_class_masks_and_unwind_table_kinds_are_typed() {
    use llparse::llvm_ir::{FpClass, FpClassMask, UnwindTableKind};
    let source = "declare nofpclass(nan inf) double @f(double nofpclass(96)) uwtable(sync)\ndeclare void @g() uwtable(async)\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (function, data) = module.functions().next().unwrap();
    assert_eq!(
        data.return_attributes(),
        &[Attribute::NoFpClass(
            FpClassMask::NAN | FpClassMask::INFINITY
        )]
    );
    assert_eq!(
        data.attributes(),
        &[Attribute::UnwindTable(UnwindTableKind::Synchronous)]
    );
    let mask = FpClassMask::NAN | FpClassMask::from(FpClass::NegativeZero);
    assert!(mask.contains(FpClass::SignalingNan));
    assert!(mask.contains(FpClass::QuietNan));
    assert!(mask.contains(FpClass::NegativeZero));
    assert!(!mask.contains(FpClass::PositiveZero));
    module
        .set_return_attributes(function, vec![Attribute::NoFpClass(mask)])
        .unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(
        printed.contains(
            "declare nofpclass(nan nzero) double @f(double nofpclass(zero)) uwtable(sync)"
        )
    );
    assert!(printed.contains("declare void @g() uwtable\n"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    assert_eq!(
        module.set_return_attributes(function, vec![Attribute::NoFpClass(FpClassMask::default())]),
        Err(IrError::InvalidAttribute)
    );
    for mask in 1..=1023 {
        let mask = FpClassMask::from_bits(mask).unwrap();
        assert_eq!(
            llvm_parse::parse_fp_class_mask(llvm_print::format_fp_class_mask(mask)),
            Some(mask)
        );
    }
    for invalid in ["0", "1024", "-1", "none", "nan 4", "unknown"] {
        let text = format!("declare void @bad(float nofpclass({invalid}))\n");
        assert!(llvm_parse::parse_module(&text).is_err(), "{invalid}");
    }
    assert!(llvm_parse::parse_module("declare void @bad() uwtable(unsync)\n").is_err());
}

#[cfg(debug_assertions)]
#[test]
fn comparison_constants_link_operands_and_validate_predicate_edits() {
    use llparse::llvm_ir::{ConstantPredicate, IcmpPredicate};
    let source = include_str!("../fixtures/value_graph_compare_constants.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(
        llvm_print::print_module(&module).unwrap(),
        source.replace("shl nuw (i32 1, i32 2)", "4")
    );
    let globals: Vec<_> = module
        .globals()
        .map(|(_, global)| (global.value, global.initializer))
        .collect();
    let comparison = module
        .operand(globals[2].1.unwrap())
        .unwrap()
        .value
        .unwrap();
    let constant = module.value(comparison).unwrap().constant().unwrap();
    let operands = constant.operands().to_vec();
    assert_eq!(
        module.operand(operands[0]).unwrap().value,
        Some(globals[0].0)
    );
    assert_eq!(
        module.operand(operands[1]).unwrap().value,
        Some(globals[1].0)
    );
    module
        .set_constant_comparison_predicate(
            comparison,
            ConstantPredicate::Integer(IcmpPredicate::Ne),
        )
        .unwrap();
    assert_eq!(
        module.set_constant_comparison_predicate(
            comparison,
            ConstantPredicate::Floating(FcmpPredicate::Oeq)
        ),
        Err(IrError::TypeMismatch)
    );
    let wrong = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    assert_eq!(
        module.set_operand(operands[0], wrong),
        Err(IrError::TypeMismatch)
    );
    let before = module.uses(globals[0].0).unwrap().len();
    module.replace_all_uses(globals[0].0, globals[1].0).unwrap();
    assert!(before >= 2);
    assert!(module.uses(globals[0].0).unwrap().is_empty());
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("icmp ne (ptr @right, ptr @right)"));
    assert!(printed.contains("ptrtoint (ptr @right to i64)"));
    assert_eq!(module.verify(), Ok(()));
    assert!(llvm_parse::parse_module(&printed).is_ok());

    let truth = module
        .add_constant_value(Type::Integer(1), Constant::Bool(true))
        .unwrap();
    let boolean = module
        .add_compare_constant(
            ConstantPredicate::Integer(IcmpPredicate::Eq),
            [truth, truth],
        )
        .unwrap();
    let slot = module
        .value(boolean)
        .unwrap()
        .constant()
        .unwrap()
        .operands()[0];
    assert_eq!(
        module.set_operand(slot, boolean),
        Err(IrError::InvalidConstant)
    );
    assert_eq!(module.operand(slot).unwrap().value, Some(truth));
    let float = llvm_parse::add_literal_constant(&mut module, Type::Double, "1.0").unwrap();
    assert_eq!(
        module.add_compare_constant(
            ConstantPredicate::Integer(IcmpPredicate::Eq),
            [float, float]
        ),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(
        module.add_compare_constant(
            ConstantPredicate::Floating(FcmpPredicate::Oeq),
            [wrong, wrong]
        ),
        Err(IrError::TypeMismatch)
    );
    let other = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    assert_eq!(
        module.add_compare_constant(
            ConstantPredicate::Integer(IcmpPredicate::Eq),
            [wrong, other]
        ),
        Err(IrError::TypeMismatch)
    );
    let mut foreign = Module::new();
    let foreign_value = foreign.add_integer_constant(Type::Integer(32), 1).unwrap();
    assert_eq!(
        module.add_compare_constant(
            ConstantPredicate::Integer(IcmpPredicate::Eq),
            [wrong, foreign_value]
        ),
        Err(IrError::ForeignHandle)
    );
    let local_function = module.add_function("local");
    let local = module
        .add_argument(local_function, Type::Integer(32), Some("x".into()))
        .unwrap();
    assert_eq!(
        module.add_compare_constant(
            ConstantPredicate::Integer(IcmpPredicate::Eq),
            [local, local]
        ),
        Err(IrError::CrossFunction)
    );
}

#[test]
fn constant_expression_keyword_parentheses_need_no_space() {
    let source = "@x = external global i8\n@p = global ptr addrspace(1) addrspacecast(ptr @x to ptr addrspace(1))\n@g = global ptr getelementptr(i8, ptr @x, i64 1)\n@i = global i64 ptrtoint(ptr @x to i64)\n@m = global i32 mul(i32 2, i32 3)\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("addrspacecast (ptr @x"));
    assert!(printed.contains("getelementptr (i8"));
    assert!(printed.contains("@m = global i32 6"));
    assert!(llvm_parse::parse_module(&printed).is_ok());
    assert!(llvm_parse::parse_module("@bad = global i32 icmp eq (i32 1, i32 2)\n").is_err());
}

#[test]
fn multiline_statements_build_linked_ir_and_keep_source_error_locations() {
    let source = "@g = global [2 x i32] [\n  i32 1, ; comment\n  i32 2\n]\ndeclare i32 @callee(\n  i32 noundef\n)\n  memory(none)\ndefine i32 @f(\n  i32 %x\n) {\nentry:\n  %y = call i32 @callee(\n    i32 %x\n  ), !dbg !0\n  ret i32 %y\n}\n!named=!{\n  !0\n}\n!0=distinct !DILocation(\n  line:1, column: 2,\n  scope: !1\n)\n!1 = distinct !DISubprogram(name: \"colon:and;semicolon\")\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (_, function) = module.functions().nth(1).unwrap();
    let call = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let slot = module.instruction(call).unwrap().operands()[1];
    assert_eq!(
        module.operand(slot).unwrap().value,
        Some(function.arguments()[0])
    );
    let three = module.add_integer_constant(Type::Integer(32), 3).unwrap();
    module.set_operand(slot, three).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("call i32 @callee(i32 3), !dbg !0"));
    assert!(printed.contains("memory(none)"));
    assert!(printed.contains("line: 1, column: 2"));
    let reparsed = llvm_parse::parse_module(&printed).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), printed);
    let error =
        llvm_parse::parse_module("\n; comment\n!0 = !DILocation(\n  line: 1\n").unwrap_err();
    assert_eq!(error.line, 3);
    assert!(error.message.contains("end of stream"));
}

#[test]
fn numeric_gaps_advance_implicit_ids_and_terminators_start_implicit_blocks() {
    let source = "define i32 @f(i32 %10, i32) {\n  %20 = add i32 %10, %11\n  add i32 %20, 1\n  br label %30\n30:\n  ret i32 %21\n  ret i32 0\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("define i32 @f(i32 %0, i32 %1)"));
    assert!(
        printed.contains("%4 = add i32 %3, 1\n  br label %5\n5:\n  ret i32 %4\n6:\n  ret i32 0")
    );
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    assert!(
        llvm_parse::parse_module("define void @bad(i32 %10, i32 %9) {\n  ret void\n}\n").is_err()
    );
}

#[test]
fn name_separators_accept_spacing_and_quoted_delimiters() {
    let source = "$c\t= comdat any\n%S\t= type { i32 }\n@g   =global i32 0\n@\"g=2\"=global i32 1\ndefine i32 @f (i32 %x) {\nentry:\n  %\"x=2\"\t= add i32 %x, 1\n  ret i32 %\"x=2\"\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("@g = global i32 0"));
    assert!(printed.contains("@\"g=2\" = global i32 1"));
    assert!(llvm_parse::parse_module(&printed).is_ok());
}

#[test]
fn allocation_kinds_have_typed_flags_and_reject_conflicting_roles() {
    use llparse::llvm_ir::AllocationKind;
    let source = "declare ptr @malloc(i64) #0\nattributes #0 = { allockind(\"alloc,uninitialized\") allocsize(0) }\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    assert_eq!(
        module
            .attribute_group(function.attribute_groups()[0])
            .unwrap()
            .attributes
            .as_ref()
            .unwrap()[0],
        Attribute::AllocationKind(vec![
            AllocationKind::Allocate,
            AllocationKind::Uninitialized
        ])
    );
    for kinds in [
        "",
        "weird",
        "alloc,free",
        "free,aligned",
        "alloc,zeroed,uninitialized",
    ] {
        assert!(
            llvm_parse::parse_module(source.replace("alloc,uninitialized", kinds)).is_err(),
            "{kinds}"
        );
    }
}

#[test]
fn vector_splat_call_arguments_remain_values_after_attributes() {
    let source = "declare void @g(<2 x i32>)\ndefine void @f() {\nentry:\n  call void @g(<2 x i32> noundef splat (i32 1))\n  ret void\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("<2 x i32> noundef <i32 1, i32 1>"));
    assert!(llvm_parse::parse_module(&printed).is_ok());
}

#[test]
fn calls_keep_return_and_argument_attributes_separate_from_operand_values() {
    let source = "declare ptr @allocate(i64)\ndefine ptr @f(i64 %size) {\nentry:\n  %p = call noalias noundef ptr @allocate(i64 noundef range(i64 1, -1) %size) memory(inaccessiblemem: readwrite)\n  ret ptr %p\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().nth(1).unwrap();
    let size = function.arguments()[0];
    let call = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let instruction = module.instruction(call).unwrap();
    let mut properties = instruction.call_properties().unwrap().clone();
    assert_eq!(
        properties.return_attributes,
        [
            Attribute::Flag(AttributeKind::NoAlias),
            Attribute::Flag(AttributeKind::NoUndef)
        ]
    );
    assert_eq!(properties.argument_attributes[0].len(), 2);
    assert_eq!(
        module.operand(instruction.operands()[1]).unwrap().value,
        Some(size)
    );
    properties.return_attributes.clear();
    properties.argument_attributes[0].clear();
    module
        .set_call_properties(call, properties.clone())
        .unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("call ptr @allocate(i64 %size)")
    );
    properties.argument_attributes.clear();
    assert_eq!(
        module.set_call_properties(call, properties),
        Err(IrError::InvalidCall)
    );
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn effect_attributes_are_structured_editable_and_validate_ranges() {
    use llparse::llvm_ir::{
        CaptureComponent, CaptureLocation, InitializationRange, MemoryAccess, MemoryLocation,
    };
    let source = "define range(i32 0, 2) i32 @f(ptr captures(address_is_null, ret: address, provenance) initializes((-4, 0), (4, 8)) %p) memory(read, argmem: readwrite, errnomem: write) {\nentry:\n  ret i32 1\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (function, data) = module.functions().next().unwrap();
    let Attribute::Memory(effects) = &data.attributes()[0] else {
        panic!("memory effects expected");
    };
    assert_eq!(
        effects.access(MemoryLocation::Argument),
        MemoryAccess::ReadWrite
    );
    assert_eq!(effects.access(MemoryLocation::Errno), MemoryAccess::Write);
    assert_eq!(
        effects.access(MemoryLocation::Inaccessible),
        MemoryAccess::Read
    );
    let mut attributes = data.argument_attributes(0).unwrap().to_vec();
    let Attribute::Captures(clauses) = &attributes[0] else {
        panic!("captures expected");
    };
    assert_eq!(clauses[1].location, CaptureLocation::Return);
    assert_eq!(
        clauses[1].components,
        [CaptureComponent::Address, CaptureComponent::Provenance]
    );
    attributes[1] = Attribute::Initializes(vec![InitializationRange {
        lower: 0,
        upper: 16,
    }]);
    module
        .set_argument_attributes(function, 0, attributes.clone())
        .unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("initializes((0, 16))")
    );
    attributes[1] = Attribute::Initializes(vec![InitializationRange {
        lower: 16,
        upper: 0,
    }]);
    assert_eq!(
        module.set_argument_attributes(function, 0, attributes),
        Err(IrError::InvalidAttribute)
    );
    for invalid in [
        "captures(none, address)",
        "captures(ret: address, ret: provenance)",
        "initializes((0, 4), (4, 8))",
        "initializes((4, 0))",
        "range(i32 0, 0)",
        "range(i8 0, 256)",
        "memory(argmem: read, write)",
    ] {
        let text = format!("declare void @g(ptr {invalid} %p)\n");
        assert!(llvm_parse::parse_module(&text).is_err(), "{invalid}");
    }
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn literal_constants_share_identity_and_use_lists_across_spellings() {
    let source = "define i32 @f(i32 %x) {\nentry:\n  %a = add i32 %x, 1\n  %b = add i32 %a, 1\n  ret i32 %b\n}\nuselistorder i32 1, { 1, 0 }\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    assert_eq!(module.uses(one).unwrap().len(), 2);
    let uses = module.uses(one).unwrap().to_vec();
    assert_eq!(
        llvm_parse::add_literal_constant(&mut module, Type::Integer(32), "4294967297").unwrap(),
        one
    );
    assert_eq!(
        module
            .add_constant_value(
                Type::Integer(32),
                Constant::Integer(llvm_parse::parse_decimal_integer("4294967297").unwrap())
            )
            .unwrap(),
        one
    );
    let mut other = Module::new();
    assert_ne!(
        other.add_integer_constant(Type::Integer(32), 1).unwrap(),
        one
    );
    let zero = module
        .add_constant_value(Type::Integer(32), Constant::ZeroInitializer)
        .unwrap();
    assert_eq!(
        module.add_integer_constant(Type::Integer(32), 0).unwrap(),
        zero
    );
    module.replace_all_uses(one, zero).unwrap();
    assert!(module.uses(one).unwrap().is_empty());
    assert!(
        uses.iter()
            .all(|&slot| module.operand(slot).unwrap().value == Some(zero))
    );
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(!printed.contains("uselistorder"));
    assert!(printed.contains("%a = add i32 %x, 0"));
    assert!(llvm_parse::parse_module(&printed).is_ok());

    for (ty, spellings) in [
        (Type::Integer(1), vec!["true", "1", "-1"]),
        (Type::Integer(1), vec!["false", "0", "zeroinitializer"]),
        (Type::Float, vec!["0.0", "zeroinitializer"]),
        (
            Type::Pointer { address_space: 0 },
            vec!["null", "zeroinitializer"],
        ),
        (Type::Integer(64), vec!["undef", "undef"]),
        (Type::Integer(64), vec!["poison", "poison"]),
        (
            Type::Array {
                count: 1,
                element: TypeRef::I8,
            },
            vec!["c\"a\"", "c\"\\61\""],
        ),
    ] {
        let id = llvm_parse::add_literal_constant(&mut module, ty.clone(), spellings[0]).unwrap();
        for spelling in &spellings[1..] {
            assert_eq!(
                llvm_parse::add_literal_constant(&mut module, ty.clone(), spelling).unwrap(),
                id
            );
        }
    }
    let positive_zero = llvm_parse::add_literal_constant(&mut module, Type::Float, "0.0").unwrap();
    let negative_zero = llvm_parse::add_literal_constant(&mut module, Type::Float, "-0.0").unwrap();
    assert_ne!(positive_zero, negative_zero);
    assert_eq!(module.verify(), Ok(()));
}

#[cfg(debug_assertions)]
#[test]
fn summary_reference_access_is_typed_linked_and_editable() {
    use llparse::llvm_ir::{GlobalSummaryData, SummaryAccess, SummaryDefinition, SummaryReference};
    fn definition_refs(definition: &mut SummaryDefinition) -> &mut Vec<SummaryReference> {
        let SummaryDefinition::GlobalValue(value) = definition else {
            panic!()
        };
        let GlobalSummaryData::Function(function) = &mut value.summaries[0].data else {
            panic!()
        };
        &mut function.references
    }
    let source = format!(
        "{}^6 = gv: (name: \"g\", summaries: (variable: (module: ^0, flags: (linkage: external), varFlags: (readonly: 0))))\n",
        include_str!("../fixtures/value_graph_summaries.ll")
            .replace("refs: (^1)", "refs: (readonly ^6, writeonly ^1, ^1)")
    );
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let function = module.summary_reference(1);
    let global = module.summary_reference(6);
    let mut definition = module
        .summary_entry(function)
        .unwrap()
        .definition
        .clone()
        .unwrap();
    let refs = definition_refs(&mut definition);
    let expected = [
        (global, SummaryAccess::ReadOnly),
        (function, SummaryAccess::WriteOnly),
        (function, SummaryAccess::ReadWrite),
    ];
    assert_eq!(
        *refs,
        expected
            .iter()
            .map(|&(target, access)| SummaryReference { target, access })
            .collect::<Vec<_>>()
    );
    *refs = vec![SummaryReference {
        target: global,
        access: SummaryAccess::WriteOnly,
    }];
    module
        .set_summary_definition(function, definition.clone())
        .unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("refs: (writeonly ^6)"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );

    let mut other = Module::new();
    let foreign = other.summary_reference(6);
    let refs = definition_refs(&mut definition);
    *refs = vec![SummaryReference {
        target: foreign,
        access: SummaryAccess::ReadOnly,
    }];
    assert_eq!(
        module.set_summary_definition(function, definition),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), output);
    for invalid in [
        "readonly ^99",
        "readonly writeonly ^6",
        "writeonly nope",
        "readonly ^6 extra",
    ] {
        assert!(llvm_parse::parse_module(source.replace("readonly ^6", invalid)).is_err());
    }
}

#[cfg(debug_assertions)]
#[test]
fn summary_entries_have_typed_trees_and_linked_forward_references() {
    use llparse::llvm_ir::{
        FunctionSummary, GlobalSummary, GlobalSummaryData, GlobalSummaryFlags, GlobalValueIdentity,
        GlobalValueSummary, SummaryDefinition,
    };
    let source = include_str!("../fixtures/value_graph_summaries.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let entries: Vec<_> = module
        .summary_entries()
        .map(|(id, entry)| (entry.number, id))
        .collect();
    let flags = entries.iter().find(|(number, _)| *number == 2).unwrap().1;
    module
        .set_summary_definition(flags, SummaryDefinition::Flags(7))
        .unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("^2 = flags: 7")
    );
    let mut other = Module::new();
    let foreign = other
        .define_summary(0, SummaryDefinition::BlockCount(1))
        .unwrap();
    assert_eq!(
        module.set_summary_definition(
            flags,
            SummaryDefinition::GlobalValue(GlobalValueSummary {
                identity: GlobalValueIdentity::Guid(1),
                summaries: vec![GlobalSummary {
                    module: foreign,
                    flags: GlobalSummaryFlags::default(),
                    data: GlobalSummaryData::Function(FunctionSummary::default())
                }]
            })
        ),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(module.verify(), Ok(()));
    assert!(
        llvm_parse::parse_module("^0 = gv: (name: \"f\", summaries: (function: (module: ^9, flags: (linkage: external), insts: 1)))\n")
            .unwrap_err()
            .message
            .contains("InvalidSummary")
    );
    assert!(llvm_parse::parse_module("^0 = flags: 1\n^0 = flags: 2\n").is_err());
}

#[test]
fn llvm_backslash_decoding_and_repeated_global_metadata_follow_llvm_syntax() {
    let source = "@g = global i32 0, !type !0, !type !1\n!0 = !{}\n!1 = !{}\n^0 = module: (path: \".\\5Cf4folder\\\\abc.o\", hash: (0, 0, 0, 0, 0))\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(module.globals().next().unwrap().1.metadata().len(), 2);
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("path: \".\\5Cf4folder\\5Cabc.o\""));
    assert!(llvm_parse::parse_module(&printed).is_ok());
    assert_eq!(
        llvm_parse::decode_llvm_bytes("\"\\t\\\\\"").unwrap(),
        b"\\t\\"
    );
}

#[test]
fn metadata_names_preserve_escaped_byte_identity() {
    let source = "define void @f() {\nentry:\n  ret void, !\\342abc !0, !\\FF.kind !0\n}\n!\\31named = !{!0}\n!0 = !{}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let ret = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let attachments = module.instruction(ret).unwrap().metadata();
    assert_eq!(module.metadata_kinds.name(attachments[0].kind), b"42abc");
    assert_eq!(
        module.metadata_kinds.name(attachments[1].kind),
        b"\xff.kind"
    );
    let node = attachments[0].node;
    let md_42abc = module.metadata_kinds.register("42abc");
    assert_eq!(
        module.attach_instruction_metadata(ret, md_42abc, node),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module
            .named_metadata(module.named_metadata_id("1named").unwrap())
            .unwrap()
            .name
            .as_bytes(),
        b"1named"
    );
    assert_eq!(
        llvm_parse::parse_metadata_name("\\41bc")
            .unwrap()
            .to_string(),
        "Abc"
    );
}

#[test]
fn use_list_orders_reorder_existing_uses_and_expire_after_mutation() {
    let source = "define i32 @f(i32 %x, i1 %condition) {\nentry:\n  %sum = add i32 %x, %x\n  br i1 %condition, label %join, label %other\nother:\n  br label %join\njoin:\n  ret i32 %sum\n  uselistorder i32 %x, { 1, 0 }\n}\nuselistorder_bb @f, %join, { 1, 0 }\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let x = function.arguments()[0];
    let order = function.use_list_orders()[0];
    let join = module.block(function.blocks()[2]).unwrap().value;
    let add = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let operands = module.instruction(add).unwrap().operands().to_vec();
    assert_eq!(module.uses(x).unwrap(), &[operands[1], operands[0]]);
    assert_eq!(module.uses(join).unwrap().len(), 2);
    module.set_name(join, Some("merge".into())).unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("uselistorder_bb @f, %merge")
    );
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    module.set_operand(operands[0], zero).unwrap();
    assert!(!module.use_list_order_is_active(order).unwrap());
    assert!(
        !llvm_print::print_module(&module)
            .unwrap()
            .contains("uselistorder i32")
    );
    assert_eq!(module.verify(), Ok(()));
    let invalid = source.replace(
        "uselistorder i32 %x, { 1, 0 }",
        "uselistorder i32 %x, { 0 }",
    );
    assert!(
        llvm_parse::parse_module(&invalid)
            .unwrap_err()
            .message
            .contains("InvalidUseListOrder")
    );
    let intermediate = llvm_parse::parse_module_unverified(&invalid).unwrap();
    assert!(
        llvm_print::print_module_unverified(&intermediate)
            .unwrap()
            .contains("uselistorder i32 %x, { 0 }")
    );
    let repeated = source.replace(
        "  uselistorder i32 %x, { 1, 0 }",
        "  uselistorder i32 %x, { 1, 0 }\n  uselistorder i32 %x, { 1, 0 }",
    );
    let module = llvm_parse::parse_module(&repeated).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), repeated);
}

#[test]
fn debug_records_are_ordered_block_items_with_linked_metadata_arguments() {
    use llparse::llvm_ir::{BlockItem, DebugRecordKind};
    let source = include_str!("../fixtures/value_graph_debug_records.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let x = function.arguments()[0];
    let block = function.blocks()[0];
    let instructions = module.block(block).unwrap().instructions().to_vec();
    let items = module.block(block).unwrap().items();
    assert_eq!(instructions.len(), 3);
    assert!(matches!(items[0], BlockItem::DebugRecord(_)));
    assert_eq!(items[1], BlockItem::Instruction(instructions[0]));
    let records: Vec<_> = items
        .iter()
        .filter_map(|item| {
            if let BlockItem::DebugRecord(id) = item {
                Some(*id)
            } else {
                None
            }
        })
        .collect();
    assert_eq!(records.len(), 6);
    let label_inputs: Vec<_> = module
        .debug_record(records[3])
        .unwrap()
        .operands()
        .iter()
        .map(|&slot| module.operand(slot).unwrap().value.unwrap())
        .collect();
    let inserted = module
        .insert_debug_record_before(instructions[1], DebugRecordKind::Label)
        .unwrap();
    let slots = module.debug_record(inserted).unwrap().operands().to_vec();
    for (slot, value) in slots.into_iter().zip(label_inputs) {
        module.set_operand(slot, value).unwrap();
    }
    assert_eq!(module.verify(), Ok(()));
    module.erase_debug_record(inserted).unwrap();
    let sum = module.instruction(instructions[1]).unwrap().result.unwrap();
    module.replace_all_uses(sum, x).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("!DIArgList(i32 %x, i32 %x)"));
    assert!(printed.contains("ret i32 %x"));
    assert_eq!(module.verify(), Ok(()));
    assert!(llvm_parse::parse_module(&printed).is_ok());
}

#[test]
fn funclets_link_parent_tokens_arguments_and_control_flow() {
    let source = include_str!("../fixtures/value_graph_funclets.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().nth(2).unwrap();
    let blocks = function.blocks().to_vec();
    assert_eq!(
        module.successors(blocks[1]).unwrap(),
        vec![blocks[2], blocks[3]]
    );
    assert!(module.successors(blocks[3]).unwrap().is_empty());
    let switch = module.block(blocks[1]).unwrap().instructions()[0];
    let handlers = module
        .instruction(switch)
        .unwrap()
        .catch_switch_handlers()
        .unwrap();
    assert_eq!(handlers.len(), 1);
    let pad = module.block(blocks[2]).unwrap().instructions()[0];
    let pad_value = module.instruction(pad).unwrap().result.unwrap();
    assert_eq!(module.uses(pad_value).unwrap().len(), 2);
    let catchret = module.block(blocks[2]).unwrap().instructions()[2];
    let cleanup = module.block(blocks[3]).unwrap().instructions()[0];
    let cleanup_value = module.instruction(cleanup).unwrap().result.unwrap();
    let parent = module.instruction(catchret).unwrap().operands()[0];
    assert_eq!(
        module.set_operand(parent, cleanup_value),
        Err(IrError::InvalidException)
    );
    assert_eq!(module.verify(), Ok(()));
    let invalid = source.replace(
        "%pad = catchpad",
        "%extra = add i32 1, 2\n  %pad = catchpad",
    );
    assert!(llvm_parse::parse_module(&invalid).is_err());
    let intermediate = llvm_parse::parse_module_unverified(&invalid).unwrap();
    assert_eq!(intermediate.verify(), Err(IrError::InvalidException));
    let printed = llvm_print::print_module_unverified(&intermediate).unwrap();
    assert!(llvm_parse::parse_module_unverified(&printed).is_ok());
}

#[test]
fn empty_phi_is_valid_only_without_predecessor_edges() {
    let source =
        "define i32 @f() {\nentry:\n  ret i32 0\ndead:\n  %empty = phi i32\n  ret i32 %empty\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let reachable = source.replace("ret i32 0", "br label %dead");
    assert!(
        llvm_parse::parse_module(&reachable)
            .unwrap_err()
            .message
            .contains("InvalidPhi")
    );
}

#[test]
fn landingpad_tokens_are_linked_exception_values() {
    let source = "declare void @throwing()\ndeclare i32 @personality(...)\ndefine void @f() personality ptr @personality {\nentry:\n  invoke void @throwing() to label %exit unwind label %exception\nexit:\n  ret void\nexception:\n  %pad = landingpad token cleanup\n  resume token %pad\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let (_, function) = module.functions().nth(2).unwrap();
    let instructions = module.block(function.blocks()[2]).unwrap().instructions();
    let pad = module.instruction(instructions[0]).unwrap().result.unwrap();
    assert_eq!(module.value(pad).unwrap().ty, TypeRef::TOKEN);
    assert_eq!(module.uses(pad).unwrap().len(), 1);
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    let mismatched_resume = source.replace("resume token %pad", "resume i32 0");
    assert!(
        llvm_parse::parse_module(&mismatched_resume)
            .unwrap_err()
            .message
            .contains("TypeMismatch")
    );
    let missing_personality = source.replace(" personality ptr @personality", "");
    assert!(llvm_parse::parse_module(&missing_personality).is_err());
}

#[test]
fn landingpads_link_clauses_and_check_exception_value_types() {
    let source = include_str!("../fixtures/value_graph_landingpad.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().nth(2).unwrap();
    let local = function.arguments()[0];
    let landing = module.block(function.blocks()[2]).unwrap().instructions()[0];
    let slot = module.instruction(landing).unwrap().operands()[0];
    assert_eq!(
        module.set_operand(slot, local),
        Err(IrError::InvalidException)
    );
    let globals: Vec<_> = module.globals().map(|(_, global)| global.value).collect();
    assert_eq!(module.uses(globals[0]).unwrap().len(), 2);
    module.replace_all_uses(globals[0], globals[1]).unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("catch ptr @replacement")
    );
    assert_eq!(module.verify(), Ok(()));
    assert!(
        llvm_parse::parse_module(source.replace(" personality ptr @personality", ""))
            .unwrap_err()
            .message
            .contains("InvalidException")
    );
    assert!(
        llvm_parse::parse_module(source.replace("resume { ptr, i32 } %caught", "resume i32 7"))
            .unwrap_err()
            .message
            .contains("TypeMismatch")
    );
}

#[test]
fn call_terminators_link_cfg_edges_and_limit_result_availability() {
    let source = include_str!("../fixtures/value_graph_call_terminators.ll");
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    for (_, function) in module.functions().skip(1) {
        let entry = function.blocks()[0];
        assert_eq!(module.successors(entry).unwrap(), function.blocks()[1..]);
        for &target in &function.blocks()[1..] {
            assert_eq!(module.predecessors(target).unwrap(), vec![entry]);
        }
        let instruction = module.block(entry).unwrap().instructions()[0];
        assert_eq!(
            module
                .instruction(instruction)
                .unwrap()
                .call_destinations()
                .unwrap()
                .len(),
            2
        );
    }
    let invalid = source.replace("ret i32 0", "ret i32 %result");
    assert!(
        llvm_parse::parse_module(&invalid)
            .unwrap_err()
            .message
            .contains("NonDominatingUse")
    );
    let alternate_path = "declare i32 @callee()\ndefine i32 @f() {\nentry:\n  %result = invoke i32 @callee() to label %normal unwind label %exception\nnormal:\n  ret i32 %result\nexception:\n  br label %normal\n}\n";
    assert!(
        llvm_parse::parse_module(alternate_path)
            .unwrap_err()
            .message
            .contains("NonDominatingUse")
    );
    let edge_phi = alternate_path.replace(
        "normal:\n  ret i32 %result",
        "normal:\n  %merged = phi i32 [ %result, %entry ], [ 0, %exception ]\n  ret i32 %merged",
    );
    assert!(llvm_parse::parse_module(&edge_phi).is_ok());
}

#[test]
fn va_arg_has_a_checked_pointer_operand_and_result_type() {
    let source = "define i32 @read(ptr %list, ptr %other, i32 %x, ...) {\nentry:\n  %result = va_arg ptr %list, i32\n  ret i32 %result\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let arguments = function.arguments().to_vec();
    let instruction = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let operand = module.instruction(instruction).unwrap().operands()[0];
    assert_eq!(
        module.set_operand(operand, arguments[2]),
        Err(IrError::TypeMismatch)
    );
    module.set_operand(operand, arguments[1]).unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("va_arg ptr %other, i32")
    );
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn atomic_properties_and_scopes_are_typed_and_checked() {
    use llparse::llvm_ir::{AtomicOrdering, AtomicRmwOperation};
    let source = include_str!("../fixtures/value_graph_atomics.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let x = function.arguments()[1];
    let instructions = module
        .block(function.blocks()[0])
        .unwrap()
        .instructions()
        .to_vec();
    let mut memory = module
        .instruction(instructions[0])
        .unwrap()
        .memory_properties()
        .unwrap();
    let scope = memory.atomic.unwrap().sync_scope.unwrap();
    assert_eq!(module.sync_scope(scope).unwrap(), b"singlethread");
    assert_eq!(
        module
            .instruction(instructions[2])
            .unwrap()
            .fence_properties()
            .unwrap()
            .sync_scope,
        Some(scope)
    );
    let pointer = module.instruction(instructions[0]).unwrap().operands()[0];
    assert_eq!(module.set_operand(pointer, x), Err(IrError::TypeMismatch));
    memory.atomic.as_mut().unwrap().ordering = AtomicOrdering::Release;
    assert_eq!(
        module.set_memory_properties(instructions[0], memory),
        Err(IrError::InvalidAtomic)
    );
    let mut compare = module
        .instruction(instructions[3])
        .unwrap()
        .cmpxchg_properties()
        .unwrap();
    compare.failure = AtomicOrdering::Release;
    assert_eq!(
        module.set_cmpxchg_properties(instructions[3], compare),
        Err(IrError::InvalidAtomic)
    );
    let mut rmw = module
        .instruction(instructions[4])
        .unwrap()
        .atomic_rmw_properties()
        .unwrap();
    rmw.operation = AtomicRmwOperation::FAdd;
    assert_eq!(
        module.set_atomic_rmw_properties(instructions[4], rmw),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(module.verify(), Ok(()));
    assert!(
        llvm_parse::parse_module(source.replace(
            "fence syncscope(\"singlethread\") acq_rel",
            "fence monotonic"
        ))
        .is_err()
    );
    assert!(
        llvm_parse::parse_module(
            source.replace("atomic elementwise <2 x float>", "atomic <2 x float>")
        )
        .is_err()
    );
}

#[test]
fn metadata_arguments_link_forward_values_without_ssa_dominance() {
    let source = include_str!("../fixtures/value_graph_metadata_arguments.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (function_id, function) = module.functions().nth(1).unwrap();
    let x = function.arguments()[0];
    let instructions = module
        .block(function.blocks()[0])
        .unwrap()
        .instructions()
        .to_vec();
    let slot = module.instruction(instructions[0]).unwrap().operands()[1];
    let wrapper_value = module.operand(slot).unwrap().value.unwrap();
    let ValueKind::MetadataAsValue(wrapper_id) = module.value(wrapper_value).unwrap().kind else {
        panic!("expected metadata wrapper")
    };
    let llparse::llvm_ir::MetadataAsValueData::Value { operand, .. } =
        module.metadata_as_value(wrapper_id).unwrap().data()
    else {
        panic!("expected value operand")
    };
    let operand = *operand;
    let later = module.instruction(instructions[1]).unwrap().result.unwrap();
    assert_eq!(module.operand(operand).unwrap().value, Some(later));
    assert_eq!(module.uses(later).unwrap().len(), 2);
    assert_eq!(module.ordinary_uses(later).unwrap().len(), 1);
    let other = module
        .add_function_signature("other", Type::Void, false, true)
        .unwrap();
    let foreign_local = module.add_argument(other, Type::Integer(32), None).unwrap();
    assert_eq!(
        module.set_operand(operand, foreign_local),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        module.metadata_as_value(wrapper_id).unwrap().scope(),
        Some(function_id)
    );
    module.replace_all_uses(later, x).unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("metadata i32 %x, metadata !0")
    );
    assert_eq!(
        module.erase_metadata_as_value(wrapper_id),
        Err(IrError::LiveUses)
    );
    module.erase_instruction(instructions[0]).unwrap();
    module.erase_metadata_as_value(wrapper_id).unwrap();
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn operand_bundles_share_instruction_use_and_mutation_rules() {
    let source = "declare void @plain()\ndefine void @f(i32 %x, ptr %p) {\nentry:\n  call void @plain() nounwind #0 [ \"deopt\"(i32 %x, ptr %p), \"empty\"() ]\n  ret void\n}\nattributes #0 = { nounwind }\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().nth(1).unwrap();
    let x = function.arguments()[0];
    let p = function.arguments()[1];
    let call = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let inputs = module
        .instruction(call)
        .unwrap()
        .bundle_inputs(0)
        .unwrap()
        .to_vec();
    assert_eq!(inputs.len(), 2);
    assert_eq!(module.uses(x).unwrap(), &[inputs[0]]);
    assert_eq!(module.set_operand(inputs[0], p), Err(IrError::TypeMismatch));
    module.erase_instruction(call).unwrap();
    assert!(module.uses(x).unwrap().is_empty());
    assert!(module.uses(p).unwrap().is_empty());
    assert_eq!(module.verify(), Ok(()));
    let invalid = "declare void @plain()\ndefine void @f(i32 %x) {\nentry:\n  call void @plain() [ \"deopt\"(i32 %later) ]\n  %later = add i32 %x, 1\n  ret void\n}\n";
    assert!(
        llvm_parse::parse_module(invalid)
            .unwrap_err()
            .message
            .contains("NonDominatingUse")
    );
}

#[test]
fn calling_conventions_are_shared_numeric_properties() {
    let source = "declare fastcc i32 @target(i32)\ndeclare riscv_vls_cc(256) void @vector()\ndefine fastcc i32 @caller(i32 %x, ptr %fp) {\nentry:\n  %result = call fastcc i32 @target(i32 %x)\n  call cc 1023 void %fp()\n  ret i32 %result\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let functions: Vec<_> = module.functions().map(|(id, _)| id).collect();
    assert_eq!(
        module
            .function(functions[0])
            .unwrap()
            .calling_convention
            .number(),
        8
    );
    assert_eq!(
        module
            .function(functions[1])
            .unwrap()
            .calling_convention
            .number(),
        115
    );
    let block = module.function(functions[2]).unwrap().blocks()[0];
    let call = module.block(block).unwrap().instructions()[0];
    module
        .set_function_calling_convention(functions[0], CallingConvention::C)
        .unwrap();
    assert_eq!(module.verify(), Ok(()));
    let mut properties = module
        .instruction(call)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    properties.calling_convention = CallingConvention::C;
    properties.tail_kind = llparse::llvm_ir::TailCallKind::MustTail;
    assert_eq!(
        module.set_call_properties(call, properties.clone()),
        Err(IrError::InvalidCall)
    );
    properties.tail_kind = llparse::llvm_ir::TailCallKind::None;
    module.set_call_properties(call, properties).unwrap();
    assert_eq!(module.verify(), Ok(()));
    assert!(llvm_parse::parse_module("declare cc 1024 void @bad()\n").is_err());
    assert!(llvm_parse::parse_module("declare riscv_vls_cc(48) void @bad()\n").is_err());
}

#[test]
fn function_properties_and_data_are_editable_graph_members() {
    let source = include_str!("../fixtures/value_graph_function_properties.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let functions: Vec<_> = module.functions().map(|(id, _)| id).collect();
    let function = functions[2];
    let data = module.function(function).unwrap().data().to_vec();
    assert_eq!(data.len(), 3);
    assert_eq!(
        module
            .function(function)
            .unwrap()
            .argument_attributes(0)
            .unwrap(),
        &[Attribute::Flag(AttributeKind::NoUndef)]
    );
    let scalar = module.add_integer_constant(Type::Integer(32), 7).unwrap();
    assert_eq!(
        module.set_operand(data[0].operand, scalar),
        Err(IrError::TypeMismatch)
    );
    let personality = module.function(functions[0]).unwrap().value;
    let replacement = module.function(functions[1]).unwrap().value;
    assert_eq!(module.uses(personality).unwrap().len(), 1);
    module.replace_all_uses(personality, replacement).unwrap();
    let mut properties = module.function(function).unwrap().properties().clone();
    properties.section = Some("new-section".into());
    module
        .set_function_properties(function, properties.clone())
        .unwrap();
    properties.alignment = Some(3);
    assert_eq!(
        module.set_function_properties(function, properties),
        Err(IrError::InvalidAlignment)
    );
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("section \"new-section\""));
    assert!(printed.contains("personality ptr @replacement"));
    assert_eq!(module.verify(), Ok(()));
    assert!(llvm_parse::parse_module(&printed).is_ok());
}

#[test]
fn symbolic_address_spaces_resolve_from_the_module_layout() {
    let source = include_str!("../fixtures/value_graph_address_spaces.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("@symbolic = addrspace(2) global ptr addrspace(1) @callee"));
    assert!(printed.contains("%local = alloca i32, addrspace(3)"));
    assert!(printed.contains("call void @callee()"));
    assert!(printed.contains("call addrspace(0) void @zero()"));
    assert!(printed.contains("declare void @typed(ptr byval(ptr addrspace(2)))"));
    assert!(
        printed
            .lines()
            .last()
            .unwrap()
            .starts_with("declare i32 @llvm.umax.i32(i32, i32) ")
    );
    let functions: Vec<_> = module.functions().map(|(id, _)| id).collect();
    assert_eq!(
        module
            .value(module.function(functions[0]).unwrap().value)
            .unwrap()
            .ty,
        module
            .types()
            .lookup(&Type::Pointer { address_space: 1 })
            .unwrap()
    );
    let block = module.function(functions[1]).unwrap().blocks()[0];
    let call = module.block(block).unwrap().instructions()[1];
    let mut properties = module
        .instruction(call)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    properties.address_space = 0;
    assert_eq!(
        module.set_call_properties(call, properties),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(module.verify(), Ok(()));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
}

#[test]
fn undeclared_intrinsic_overloads_get_distinct_linked_declarations() {
    let source = "define i64 @f(i32 %a, i64 %b) {\nentry:\n  %small = call i32 @llvm.umax(i32 %a, i32 1)\n  %large = call i64 @llvm.umax(i64 %b, i64 2)\n  ret i64 %large\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("call i32 @llvm.umax.i32"));
    assert!(printed.contains("call i64 @llvm.umax.i64"));
    assert!(printed.contains("declare i32 @llvm.umax.i32(i32, i32)"));
    assert!(printed.contains("declare i64 @llvm.umax.i64(i64, i64)"));
    for (_, function) in module.functions().skip(1) {
        assert_eq!(module.uses(function.value).unwrap().len(), 1);
    }
    assert!(llvm_parse::parse_module(&printed).is_ok());
}

#[test]
fn calls_keep_explicit_signatures_and_variadic_forwarding() {
    let source = "declare void @target(ptr, ...)\ndefine void @forward(ptr %p, ...) {\nentry:\n  musttail call void (ptr, ...) @target(ptr %p, ...)\n  ret void\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().nth(1).unwrap();
    let call = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let properties = module.instruction(call).unwrap().call_properties().unwrap();
    assert!(properties.forward_varargs);
    assert!(matches!(
        properties.function_type.map(|t| module.ty(t)),
        Some(Type::Function { variadic: true, .. })
    ));
    assert!(llvm_parse::parse_module(source.replace("musttail call", "call")).is_err());
    assert!(
        llvm_parse::parse_module(source.replace("void (ptr, ...)", "void (i32, ...)")).is_err()
    );
}

#[test]
fn inline_assembly_is_a_typed_value_with_call_uses() {
    let source = "define i32 @assembly(i32 %x) {\nentry:\n  call void asm sideeffect alignstack inteldialect unwind \"nop ( )\", \"~{flags}\"()\n  %y = call i32 asm \"bswap $0\", \"=r,r\"(i32 %x)\n  ret i32 %y\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let call = module.block(function.blocks()[0]).unwrap().instructions()[1];
    let target_slot = module.instruction(call).unwrap().operands()[0];
    let target = module.operand(target_slot).unwrap().value.unwrap();
    let ValueKind::InlineAsm(id) = module.value(target).unwrap().kind else {
        panic!("expected inline assembly")
    };
    let assembly = module.inline_asm(id).unwrap();
    assert_eq!(assembly.properties.assembly, b"bswap $0");
    let signature = assembly.function_type;
    assert_eq!(module.uses(target).unwrap(), &[target_slot]);
    let replacement = module
        .add_inline_asm(
            signature,
            0,
            llparse::llvm_ir::InlineAsmProperties {
                assembly: b"rol $0".to_vec(),
                constraints: b"=r,r".to_vec(),
                ..Default::default()
            },
        )
        .unwrap();
    let replacement_value = module.inline_asm(replacement).unwrap().value;
    module.set_operand(target_slot, replacement_value).unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("asm \"rol $0\", \"=r,r\"")
    );
    let invalid = module
        .add_inline_asm(
            Type::Function {
                result: TypeRef::VOID,
                parameters: vec![],
                variadic: false,
            },
            0,
            Default::default(),
        )
        .unwrap();
    assert_eq!(
        module.set_operand(target_slot, module.inline_asm(invalid).unwrap().value),
        Err(IrError::InvalidCall)
    );
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn metadata_nodes_attach_and_link_typed_values() {
    let source = "@g = global i32 1, !type !0\ndefine void @f() {\nentry:\n  ret void, !dbg !2\n}\n!named.md = !{!0, !1}\n!0 = !{ptr @g, !1}\n!1 = distinct !DIFile(filename: \"x.c\", directory: \"/\")\n!2 = !{!2}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, global) = module.globals().next().unwrap();
    let global_value = global.value;
    assert_eq!(module.uses(global_value).unwrap().len(), 1);
    let metadata_operand = module.uses(global_value).unwrap().next().unwrap();
    assert!(matches!(
        module.operand(metadata_operand).unwrap().owner,
        llparse::llvm_ir::OperandOwner::Metadata(_)
    ));
    let replacement = module
        .add_constant_value(Type::Pointer { address_space: 0 }, Constant::Null)
        .unwrap();
    module.replace_all_uses(global_value, replacement).unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("!0 = !{ptr null, !1}")
    );
    assert_eq!(module.verify(), Ok(()));
    assert!(llvm_parse::parse_module("!0 = !{!9}\n").is_err());
    assert!(llvm_parse::parse_module("!0 = !{}\n!0 = !{}\n").is_err());
}

#[test]
fn inline_instruction_metadata_tracks_local_uses() {
    let source = "define i32 @f(i32 %x) {\nentry:\n  %r = add i32 %x, 1, !trace !{i32 %x, !DIExpression(DW_OP_plus_uconst, 4)}\n  ret i32 %r\n}\n";
    let mut module = llvm_parse::parse_module_unverified(source).unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    assert_eq!(
        llvm_print::print_module_unverified(&module).unwrap(),
        source
    );
    let (_, function) = module.functions().next().unwrap();
    let arg = function.arguments()[0];
    assert_eq!(module.uses(arg).unwrap().len(), 2);
    let replacement = module.add_integer_constant(Type::Integer(32), 7).unwrap();
    module.replace_all_uses(arg, replacement).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("add i32 7, 1, !trace !{i32 7, !DIExpression(DW_OP_plus_uconst, 4)}"));
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn metadata_rejects_cross_function_local_values() {
    let source = "define void @a(i32 %x) {\nentry:\n  ret void, !trace !{!{i32 %x}}\n}\ndefine void @b(i32 %y) {\nentry:\n  ret void\n}\n";
    let mut module = llvm_parse::parse_module_unverified(source).unwrap();
    let functions: Vec<_> = module
        .functions()
        .map(|(_, function)| function.arguments()[0])
        .collect();
    let metadata_use = module.uses(functions[0]).unwrap().next().unwrap();
    assert_eq!(
        module.set_operand(metadata_use, functions[1]),
        Err(IrError::CrossFunction)
    );
    let instructions: Vec<_> = module
        .functions()
        .map(|(_, function)| module.block(function.blocks()[0]).unwrap().instructions()[0])
        .collect();
    let node = module.instruction(instructions[0]).unwrap().metadata()[0].node;
    let md_trace = module.metadata_kinds.register("trace");
    assert_eq!(
        module.attach_instruction_metadata(instructions[1], md_trace, node),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        module.add_named_metadata("bad".into(), vec![node]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    let bad = source.replace(
        "ret void, !trace !{!{i32 %x}}",
        "ret void, !trace !{!{i32 %y}}",
    );
    assert!(llvm_parse::parse_module(&bad).is_err());
}

#[test]
fn metadata_strings_preserve_non_utf8_bytes() {
    let source =
        "!named = !{!0}\n!0 = !{!\"\\FF\\00\", !DIFile(filename: \"\\80\", directory: \"\")}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let named = module
        .named_metadata(module.named_metadata_id("named").unwrap())
        .unwrap();
    let MetadataNodeData::Tuple { operands, .. } = module
        .metadata_node(named.operands[0])
        .unwrap()
        .data
        .as_ref()
        .unwrap()
    else {
        panic!("expected tuple")
    };
    assert_eq!(operands[0], MetadataValue::String(vec![0xff, 0].into()));
    let MetadataValue::Node(file) = operands[1] else {
        panic!("expected file node")
    };
    let MetadataNodeData::Specialized { fields, .. } =
        module.metadata_node(file).unwrap().data.as_ref().unwrap()
    else {
        panic!("expected specialized node")
    };
    assert_eq!(fields[0].1, MetadataValue::FieldString(vec![0x80].into()));
}

#[test]
fn attribute_assignments_ignore_whitespace_around_equals() {
    let canonical = "@g = global i32 1 \"key=part\"=\"value=part\"\ndeclare void @callee()\ndefine void @f() \"function\"=\"value\" {\nentry:\n  call void @callee() \"call\"=\"value\"\n  ret void\n}\nattributes #0 = { \"\\FF\"=\"\\00\" \"empty\"=\"\" \"flag\" }\n";
    for assignment in ["=", " =", "= ", " = ", "\t=\t"] {
        // Replace only assignment separators, retaining '=' inside byte strings.
        let source = canonical.replace("\"=\"", &format!("\"{assignment}\""));
        let module = llvm_parse::parse_module(&source).unwrap();
        let output = llvm_print::print_module(&module).unwrap();
        assert_eq!(output, canonical);
        assert_eq!(
            llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
            output
        );
    }
    for invalid in [
        "\"key\" =",
        "\"key\" = nounwind",
        "\"key\" = \"value\" = \"extra\"",
    ] {
        let source = format!("attributes #0 = {{ {invalid} }}\n");
        assert!(llvm_parse::parse_module(&source).is_err());
    }
}

#[test]
fn global_attributes_use_shared_forward_groups() {
    let source = "@g = global i32 1 #0 \"inline\"=\"value\" \"flag\"\n@h = global i32 2, !dbg !0 #0\nattributes #0 = { \"key\"=\"value\" \"bare\" }\n!0 = !{}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let globals: Vec<_> = module.globals().map(|(id, _)| id).collect();
    let group = module.global(globals[0]).unwrap().attribute_groups()[0];
    assert_eq!(
        module.global(globals[1]).unwrap().attribute_groups(),
        &[group]
    );
    assert_eq!(
        module
            .attribute_group(group)
            .unwrap()
            .attributes
            .as_ref()
            .unwrap()
            .len(),
        2
    );
    module
        .add_global_attribute(
            globals[0],
            Attribute::String {
                name: vec![0xff],
                value: None,
            },
        )
        .unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("\"\\FF\"")
    );
    let merged =
        llvm_parse::parse_module("attributes #0 = { nounwind }\nattributes #0 = { \"key\" }\n")
            .unwrap();
    assert_eq!(
        llvm_print::print_module(&merged).unwrap(),
        "attributes #0 = { nounwind \"key\" }\n"
    );
}

#[test]
fn aliases_and_ifuncs_have_linked_targets() {
    let source = "@base = global i32 1\n@other = global i32 2\n@array = global [3 x i32] zeroinitializer\n@alias = alias i32, ptr @base\n@alias_full = weak hidden unnamed_addr alias i32, getelementptr inbounds ([3 x i32], ptr @array, i64 0, i64 2)\n@alias_tls = thread_local alias i32, ptr @base\n@alias_partition = alias i32, ptr @base, partition \"part\"\n@ifunc = ifunc void (), ptr @resolver\n@ifunc_internal = internal ifunc void (), ptr @resolver\ndefine ptr @resolver() {\nentry:\n  ret ptr null\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let symbols: Vec<_> = module.indirect_symbols().map(|(id, _)| id).collect();
    assert_eq!(symbols.len(), 6);
    let scalar = module.add_integer_constant(Type::Integer(32), 7).unwrap();
    let target = module.indirect_symbol(symbols[0]).unwrap().target;
    assert_eq!(
        module.set_operand(target, scalar),
        Err(IrError::TypeMismatch)
    );
    let base = module.globals().next().unwrap().1.value;
    assert_eq!(module.uses(base).unwrap().len(), 3);
    let other = module.globals().nth(1).unwrap().1.value;
    module.replace_all_uses(base, other).unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("@alias = alias i32, ptr @other")
    );
    assert_eq!(module.verify(), Ok(()));
    assert!(llvm_parse::parse_module("@bad = thread_local ifunc void (), ptr null\n").is_err());
    assert!(llvm_parse::parse_module("@bad = alias i32, i32 7\n").is_err());
}

#[test]
fn unnamed_globals_and_numeric_ids_follow_module_order() {
    let source = "@0 = global i32 10\n@1 = private constant ptr @0\n@\"\" = global i32 12\n@4 = global ptr @2\n@defined_later = global i32 5\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(
        llvm_print::print_module(&module).unwrap(),
        "@0 = global i32 10\n@1 = private constant ptr @0\n@2 = global i32 12\n@3 = global ptr @2\n@defined_later = global i32 5\n"
    );
    let globals: Vec<_> = module.globals().map(|(_, global)| global.value).collect();
    assert_eq!(module.uses(globals[2]).unwrap().len(), 1);
}

#[test]
fn legacy_global_constants_are_structured_and_canonicalized() {
    let source = "%array_alias = type [2 x i8]\n@i_dec = global i32 42\n@i_hex_u = global i32 u0xFF\n@i_hex_s = global i16 s0xFF\n@byte = global b8 7\n@p_old_style = global i32* @i_dec\n@a_alias = constant %array_alias c\"\\t\"\n@v_splat = global <2 x float> splat (float 1.0)\n@e_gep_vector = global <2 x ptr> getelementptr ({ i8, i8 }, <2 x ptr> zeroinitializer, <2 x i64> zeroinitializer, <2 x i32> <i32 1, i32 1>)\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("@i_hex_u = global i32 255\n@i_hex_s = global i16 -1"));
    assert!(printed.contains("@p_old_style = global ptr @i_dec"));
    assert!(printed.contains("@a_alias = constant [2 x i8] c\"\\5Ct\""));
    assert!(
        printed.contains("@v_splat = global <2 x float> <float 1.000000e+00, float 1.000000e+00>")
    );
    assert!(printed.contains("@e_gep_vector = global <2 x ptr> getelementptr"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
}

#[test]
fn vector_constant_expressions_link_operands() {
    let source = "@extract = global i32 extractelement (<2 x i32> <i32 1, i32 2>, i32 0)\n@insert = global <2 x i32> insertelement (<2 x i32> zeroinitializer, i32 1, i32 0)\n@shuffle = global <4 x i32> shufflevector (<2 x i32> <i32 1, i32 2>, <2 x i32> undef, <4 x i32> zeroinitializer)\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(
        llvm_print::print_module(&module).unwrap(),
        source.replace("extractelement (<2 x i32> <i32 1, i32 2>, i32 0)", "1")
    );
    let value = module
        .operand(module.globals().nth(1).unwrap().1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    let Constant::VectorOperation { operands, .. } =
        module.value(value).unwrap().constant().unwrap()
    else {
        panic!("expected vector operation")
    };
    let index = operands[2];
    let wrong = module
        .add_constant_value(Type::Pointer { address_space: 0 }, Constant::Null)
        .unwrap();
    assert_eq!(module.set_operand(index, wrong), Err(IrError::TypeMismatch));
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn shuffle_masks_accept_poison_lanes_and_whole_poison() {
    let source = "define <2 x i32> @shuffle(<4 x i32> %a) {\nentry:\n  %lanes = shufflevector <4 x i32> %a, <4 x i32> poison, <2 x i32> <i32 poison, i32 1>\n  %whole = shufflevector <4 x i32> %a, <4 x i32> poison, <2 x i32> poison\n  ret <2 x i32> %whole\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
}

#[test]
fn symbol_modifier_and_ptrauth_constants_link_targets() {
    let source = "@data = global i32 1\n@local = global ptr dso_local_equivalent @callee\n@nocfi = global ptr no_cfi @callee\n@auth = global ptr ptrauth (ptr @callee, i32 1, i64 1234, ptr @data)\ndeclare ptr @callee()\ndeclare ptr @other()\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let functions: Vec<_> = module
        .functions()
        .map(|(_, function)| function.value)
        .collect();
    assert_eq!(module.uses(functions[0]).unwrap().len(), 3);
    module.replace_all_uses(functions[0], functions[1]).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("dso_local_equivalent @other"));
    assert!(printed.contains("no_cfi @other"));
    assert!(printed.contains("ptrauth (ptr @other"));
    assert_eq!(module.verify(), Ok(()));
    assert!(llvm_parse::parse_module("@bad = global ptr ptrauth (ptr null, i64 1)\n").is_err());
}

#[test]
fn scalar_zeroinitializers_and_integer_bitpatterns_print_canonically() {
    let source = "@wrapped = global i8 255\n@negative = global i8 -129\n@integer_zero = global i64 zeroinitializer\n@float_zero = global double zeroinitializer\n@pointer_zero = global ptr zeroinitializer\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(
        llvm_print::print_module(&module).unwrap(),
        "@wrapped = global i8 -1\n@negative = global i8 127\n@integer_zero = global i64 0\n@float_zero = global double 0.000000e+00\n@pointer_zero = global ptr null\n"
    );
}

#[test]
fn parsed_values_print_from_links_after_replacement() {
    let source = include_str!("../fixtures/value_graph_loop.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(module.verify(), Ok(()));
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (function_id, _) = module.functions().next().unwrap();
    let function = module.function(function_id).unwrap();
    let seed = function.arguments()[0];
    let loop_block = function.blocks()[1];
    let update = module.block(loop_block).unwrap().instructions()[1];
    let next = module.instruction(update).unwrap().result.unwrap();
    assert_eq!(module.uses(next).unwrap().len(), 2);
    module.replace_all_uses(next, seed).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("%i = phi i64 [ %seed, %entry ], [ %seed, %loop ]"));
    assert!(printed.contains("ret i64 %seed"));
    assert_eq!(module.verify_links(), Ok(()));
    assert_eq!(module.verify(), Ok(()));
    assert!(llvm_parse::parse_module(&printed).is_ok());
    module.set_name(seed, Some("initial".into())).unwrap();
    let renamed = llvm_print::print_module(&module).unwrap();
    assert!(renamed.contains("i64 %initial"));
    assert!(renamed.contains("ret i64 %initial"));
    assert!(llvm_parse::parse_module(&renamed).is_ok());
}

#[test]
fn floating_instructions_link_operands_and_keep_typed_flags() {
    let source = include_str!("../fixtures/value_graph_floating_ops.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let arguments = function.arguments().to_vec();
    let instructions = module
        .block(function.blocks()[0])
        .unwrap()
        .instructions()
        .to_vec();
    assert_eq!(
        module
            .instruction(instructions[0])
            .unwrap()
            .fast_math_flags(),
        Some(FastMathFlags::fast())
    );
    assert_eq!(
        module
            .instruction(instructions[6])
            .unwrap()
            .fcmp_properties()
            .unwrap()
            .predicate,
        FcmpPredicate::Olt
    );
    let sum_slot = module.instruction(instructions[1]).unwrap().operands()[1];
    assert_eq!(module.operand(sum_slot).unwrap().value, Some(arguments[1]));
    module.set_operand(sum_slot, arguments[0]).unwrap();
    module
        .set_fcmp_properties(
            instructions[6],
            FcmpProperties {
                predicate: FcmpPredicate::Oge,
                flags: FastMathFlags::default(),
            },
        )
        .unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("%sum = fadd reassoc nnan float %neg, %a"));
    assert!(printed.contains("%test = fcmp oge float %remainder, %a"));
    assert!(llvm_parse::parse_module(&printed).unwrap().verify().is_ok());
    assert!(
        llvm_parse::parse_module(source.replace("fadd reassoc nnan float", "fadd nnan nnan float"))
            .is_ok()
    );
    assert!(
        llvm_parse::parse_module(source.replace("fcmp ord <2 x double>", "fcmp ord <2 x i32>"))
            .is_err()
    );
}

#[test]
fn floating_cast_and_select_flags_are_editable() {
    let source = include_str!("../fixtures/value_graph_fast_math_cast_select.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let instructions = module
        .block(function.blocks()[0])
        .unwrap()
        .instructions()
        .to_vec();
    let uitofp = instructions[1];
    assert!(
        module
            .instruction(uitofp)
            .unwrap()
            .cast_flags()
            .unwrap()
            .nneg
    );
    assert!(
        module
            .instruction(uitofp)
            .unwrap()
            .fast_math_flags()
            .unwrap()
            .ninf
    );
    let selected = instructions[5];
    module
        .set_fast_math_flags(selected, FastMathFlags::fast())
        .unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("select fast i1 %choose")
    );
    assert_eq!(
        module.set_fast_math_flags(instructions[4], FastMathFlags::fast()),
        Err(IrError::InvalidFlags)
    );
    assert!(
        llvm_parse::parse_module(source.replace("uitofp ninf nneg", "uitofp nneg ninf")).is_ok()
    );
    assert!(llvm_parse::parse_module(source.replace("fptosi float", "fptosi nnan float")).is_err());
    assert!(
        llvm_parse::parse_module(source.replace("select nnan i1", "select nnan nnan i1")).is_ok()
    );
}

#[test]
fn fast_math_calls_and_phi_keep_typed_properties() {
    let source = include_str!("../fixtures/value_graph_fast_math_call.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, calls) = module.functions().nth(3).unwrap();
    let instructions = module
        .block(calls.blocks()[0])
        .unwrap()
        .instructions()
        .to_vec();
    let tail = instructions[1];
    assert_eq!(
        module
            .instruction(tail)
            .unwrap()
            .call_properties()
            .unwrap()
            .tail_kind,
        llparse::llvm_ir::TailCallKind::Tail
    );
    let mut properties = module
        .instruction(tail)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    properties.fast_math = FastMathFlags::fast();
    module.set_call_properties(tail, properties).unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("tail call fast float")
    );
    assert_eq!(
        module.set_fast_math_flags(instructions[2], FastMathFlags::fast()),
        Ok(())
    );
    let (_, phi_function) = module.functions().nth(4).unwrap();
    let phi = module
        .block(phi_function.blocks()[3])
        .unwrap()
        .instructions()[0];
    assert_eq!(
        module.instruction(phi).unwrap().fast_math_flags(),
        Some(FastMathFlags::fast())
    );
    module
        .set_fast_math_flags(phi, FastMathFlags::default())
        .unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("%chosen = phi float")
    );
    let bad = source.replace("phi fast float", "phi fast i32");
    assert!(llvm_parse::parse_module(&bad).is_err());
}

#[test]
fn vector_gep_lanes_follow_base_and_index_operands() {
    let source = include_str!("../fixtures/value_graph_vector_gep.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let arguments = function.arguments().to_vec();
    let instructions = module
        .block(function.blocks()[0])
        .unwrap()
        .instructions()
        .to_vec();
    let first = instructions[0];
    let result = module.instruction(first).unwrap().result.unwrap();
    assert_eq!(
        module.value(result).unwrap().ty,
        module
            .types()
            .lookup(&Type::Vector {
                count: 2,
                scalable: false,
                element: TypeRef::PTR,
            })
            .unwrap()
    );
    let base_slot = module.instruction(first).unwrap().operands()[0];
    module.set_operand(base_slot, arguments[1]).unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("getelementptr i32, <2 x ptr> %ps, <2 x i64> %is")
    );
    let index_slot = module.instruction(first).unwrap().operands()[1];
    assert_eq!(
        module.set_operand(index_slot, arguments[1]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(
        module.operand(index_slot).unwrap().value,
        Some(arguments[2])
    );
    let scalar_index = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    module.set_operand(index_slot, scalar_index).unwrap();
    assert_eq!(
        module.set_operand(base_slot, arguments[0]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(module.operand(base_slot).unwrap().value, Some(arguments[1]));
    let wrong_lanes = source.replace("<2 x i64> %is", "<4 x i64> %is");
    assert!(llvm_parse::parse_module(&wrong_lanes).is_err());
}

#[test]
fn vector_bitcasts_check_total_width_and_keep_constant_links() {
    let source = include_str!("../fixtures/value_graph_vector_bitcasts.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, scalar_global) = module.globals().next().unwrap();
    let cast = module
        .operand(scalar_global.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    let Constant::Cast { opcode, operand } = module.value(cast).unwrap().constant().unwrap() else {
        panic!("expected linked bitcast constant");
    };
    assert_eq!(*opcode, Opcode::BitCast);
    let operand = *operand;
    let original = module.operand(operand).unwrap().value.unwrap();
    assert_eq!(module.uses(original).unwrap(), &[operand]);
    let replacement = module.add_integer_constant(Type::Integer(128), 7).unwrap();
    module.set_operand(operand, replacement).unwrap();
    assert_eq!(module.uses(original).unwrap().len(), 0);
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("@scalar = global i128 7")
    );
    assert!(llvm_parse::parse_module(source.replace("to i128", "to i64")).is_err());
    assert!(
        llvm_parse::parse_module(source.replace(
            "bitcast <2 x i64> %bits to i128",
            "bitcast <2 x i64> %bits to ptr"
        ))
        .is_err()
    );
}

#[test]
fn floating_literals_store_exact_bits_and_print_canonically() {
    let source = include_str!("../fixtures/value_graph_float_literals.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("@float = global float 1.000000e+00"));
    assert!(printed.contains("@snan = global float 0x7FF0000020000000"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    let (_, global) = module.globals().nth(2).unwrap();
    let slot = global.initializer.unwrap();
    let original = module.operand(slot).unwrap().value.unwrap();
    assert_eq!(
        module.value(original).unwrap().constant(),
        Some(&Constant::Floating(0x3f80_0000))
    );
    let negative_zero = llvm_parse::add_literal_constant(&mut module, Type::Float, "-0.0").unwrap();
    let original_use_count = module.uses(original).unwrap().len();
    module.set_operand(slot, negative_zero).unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("@float = global float -0.000000e+00")
    );
    assert_eq!(module.uses(original).unwrap().len(), original_use_count - 1);
    assert!(!module.uses(original).unwrap().contains(&slot));
    assert!(
        module
            .add_constant_value(Type::Half, Constant::Floating(0x1_0000))
            .is_err()
    );
    assert!(llvm_parse::add_literal_constant(&mut module, Type::Float, "1.0e+100").is_err());
}

#[test]
fn quoted_names_resolve_by_decoded_identity() {
    let source = include_str!("../fixtures/value_graph_quoted_names.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("@\"\\01_escaped\" = global i32 2"));
    assert!(printed.contains("@\"semi;colon\" = global i32 3"));
    assert!(printed.contains("br label %\"1st\"\n\"1st\":"));
    assert!(printed.contains("%\"quote\\22inside\" = add"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    let (_, function) = module.functions().next().unwrap();
    let argument = function.arguments()[0];
    module.set_name(argument, Some("new arg".into())).unwrap();
    let renamed = llvm_print::print_module(&module).unwrap();
    assert!(renamed.contains("i32 %\"new arg\""));
    assert!(renamed.contains("add i32 %\"new arg\", 1"));
    assert!(llvm_parse::parse_module(&renamed).is_ok());
}

#[test]
fn module_directives_and_comdats_are_ordered_properties() {
    let source = include_str!("../fixtures/value_graph_module_directives.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    assert_eq!(module.source_filename(), Some(b"demo\".c".as_slice()));
    assert_eq!(
        module.module_asm(),
        &[b".globl test".to_vec(), b"nop".to_vec()]
    );
    assert_eq!(
        module.comdat("quoted group").unwrap().selection_kind,
        Some(llparse::llvm_ir::ComdatSelectionKind::Largest)
    );
    assert_eq!(
        llparse::llvm_ir::DataLayout::for_module(&module)
            .pointer_size_bits(0)
            .unwrap(),
        64
    );
    module.set_target_triple("aarch64-apple-darwin".into());
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("target triple = \"aarch64-apple-darwin\""));
    assert!(llvm_parse::parse_module(&printed).is_ok());
    assert!(
        llvm_parse::parse_module(source.replace("$group = comdat any", "$group = comdat strange"))
            .is_err()
    );
    assert_eq!(
        llvm_parse::parse_module(
            source.replace("module asm \"nop\"", "target triple = \"duplicate\"")
        )
        .unwrap()
        .target_triple(),
        Some(b"duplicate".as_slice())
    );
}

#[test]
fn global_linkage_and_placement_are_typed_and_mutable() {
    let source = include_str!("../fixtures/value_graph_global_properties.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    let canonical = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&canonical).unwrap()).unwrap(),
        canonical
    );
    let (id, global) = module
        .globals()
        .find(|(_, global)| module.name_str(global.value).unwrap() == Some("everything"))
        .unwrap();
    assert_eq!(
        global.properties().linkage,
        llparse::llvm_ir::Linkage::Internal
    );
    assert_eq!(
        global.properties().thread_local,
        Some(llparse::llvm_ir::ThreadLocalMode::LocalExec)
    );
    assert_eq!(
        module.value(global.value).unwrap().ty,
        module
            .types()
            .lookup(&Type::Pointer { address_space: 2 })
            .unwrap()
    );
    let mut properties = global.properties().clone();
    properties.visibility = llparse::llvm_ir::Visibility::Hidden;
    assert_eq!(
        module.set_global_properties(id, properties.clone()),
        Err(IrError::InvalidGlobalProperties)
    );
    properties.visibility = llparse::llvm_ir::Visibility::Default;
    properties.address_space = 3;
    assert_eq!(
        module.set_global_properties(id, properties.clone()),
        Err(IrError::TypeMismatch)
    );
    properties.address_space = 2;
    properties.section = Some("new section".into());
    module.set_global_properties(id, properties).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("section \"new section\", partition \"p\""));
    assert!(llvm_parse::parse_module(&printed).is_ok());
    assert!(
        llvm_parse::parse_module(source.replace(
            "@extern_weak = extern_weak global i32",
            "@extern_weak = private global i32"
        ))
        .is_err()
    );
}

#[test]
fn value_parser_rejects_unresolved_or_mistyped_operands() {
    let unresolved =
        "define i32 @f(i32 %x) {\nentry:\n  %y = add i32 %x, %missing\n  ret i32 %y\n}\n";
    assert!(llvm_parse::parse_module(unresolved).is_err());
    assert_eq!(llvm_parse::parse_module(unresolved).unwrap_err().line, 3);
    let wrong_type = "define i32 @f(i1 %condition) {\nentry:\n  ret i32 %condition\n}\n";
    assert!(llvm_parse::parse_module(wrong_type).is_err());

    let valid = "define i32 @f(i32 %x, i1 %condition) {\nentry:\n  ret i32 %x\n}\n";
    let mut module = llvm_parse::parse_module(valid).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let wrong = function.arguments()[1];
    let block = function.blocks()[0];
    let ret = module.block(block).unwrap().instructions()[0];
    let operand = module.instruction(ret).unwrap().operands()[0];
    assert_eq!(
        module.set_operand(operand, wrong),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(module.verify(), Ok(()));
    assert_eq!(llvm_print::print_module(&module).unwrap(), valid);

    // Only a '}' ends a function body, as in LLVM's parseFunctionBody.
    let unterminated = "define void @f() {\nentry:\n  ret void\n";
    assert!(llvm_parse::parse_module(unterminated).is_err());
    let duplicate = "define void @f() {\nentry:\n  br label %entry\nentry:\n  ret void\n}\n";
    assert!(
        llvm_parse::parse_module(duplicate)
            .unwrap_err()
            .message
            .contains("duplicate local")
    );
}

#[test]
fn literal_values_and_arithmetic_flags_roundtrip() {
    let source = include_str!("../fixtures/value_graph_constants.ll");
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, sum) = module.functions().next().unwrap();
    let entry = module.block(sum.blocks()[0]).unwrap();
    let add = module.instruction(entry.instructions()[0]).unwrap();
    assert!(add.integer_flags().unwrap().nsw);
    let literal = module.operand(add.operands()[1]).unwrap().value.unwrap();
    assert_eq!(module.value(literal).unwrap().kind, ValueKind::Constant);
    assert_eq!(module.uses(literal).unwrap().len(), 1);
    assert_eq!(
        llvm_parse::parse_decimal_integer("-00000000000042")
            .unwrap()
            .to_string(),
        "-42"
    );
    assert_eq!(
        llvm_parse::parse_decimal_integer("-0").unwrap().to_string(),
        "0"
    );
    let mut invalid = Module::new();
    assert_eq!(
        invalid.add_constant_value(Type::Integer(8), Constant::Null),
        Err(IrError::InvalidConstant)
    );
}

#[test]
fn compare_select_freeze_and_unreachable_are_structured() {
    let source = include_str!("../fixtures/value_graph_select.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let instructions = module.block(function.blocks()[0]).unwrap().instructions();
    let compare = instructions[0];
    assert_eq!(
        module.instruction_form(compare),
        Ok(InstructionForm::IntegerCompare)
    );
    assert_eq!(
        module
            .instruction(compare)
            .unwrap()
            .icmp_predicate()
            .unwrap()
            .as_str(),
        "slt"
    );
    let select = instructions[1];
    assert_eq!(module.instruction_form(select), Ok(InstructionForm::Select));
    let condition = module.instruction(select).unwrap().operands()[0];
    let argument = function.arguments()[0];
    assert_eq!(
        module.set_operand(condition, argument),
        Err(IrError::TypeMismatch)
    );
    let less = module.instruction(compare).unwrap().operands()[0];
    let wrong = module.add_constant(Type::Integer(64)).unwrap();
    assert_eq!(module.set_operand(less, wrong), Err(IrError::TypeMismatch));
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn gep_source_type_flags_and_indices_are_structured() {
    let source = include_str!("../fixtures/value_graph_gep.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let arguments = function.arguments().to_vec();
    let instructions = module.block(function.blocks()[0]).unwrap().instructions();
    let row = instructions[0];
    let same = instructions[1];
    assert_eq!(
        module.instruction_form(row),
        Ok(InstructionForm::GetElementPtr)
    );
    let properties = module.instruction(row).unwrap().gep_properties().unwrap();
    assert_eq!(
        properties.source_element_type,
        module
            .types()
            .lookup(&Type::Array {
                count: 4,
                element: TypeRef::I32
            })
            .unwrap()
    );
    assert!(properties.inbounds);
    assert_eq!(
        module
            .instruction(same)
            .unwrap()
            .gep_properties()
            .unwrap()
            .inrange,
        None
    );
    let row_index = module.instruction(row).unwrap().operands()[2];
    let base = module.instruction(row).unwrap().operands()[0];
    assert_eq!(
        module.set_operand(row_index, arguments[0]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(
        module.set_operand(base, arguments[1]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(module.verify(), Ok(()));
    let one = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    module.set_operand(row_index, one).unwrap();
    let changed = llvm_print::print_module(&module).unwrap();
    assert!(changed.contains("ptr %base, i64 0, i64 1"));
    assert_eq!(llvm_parse::parse_module(&changed).unwrap().verify(), Ok(()));
    let inrange = source.replace("ptr %row, i32 0", "ptr %row, inrange i32 0");
    assert!(llvm_parse::parse_module(&inrange).is_err());
    let mut properties = module
        .instruction(same)
        .unwrap()
        .gep_properties()
        .unwrap()
        .clone();
    properties.inrange = Some(llparse::llvm_ir::GepInRange::Index(0));
    assert_eq!(
        module.set_gep_properties(same, properties),
        Err(IrError::InvalidGep)
    );
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn batch_updates_can_retarget_a_block_address_to_another_function() {
    let source = "@address = global ptr blockaddress(@f, %body)\ndefine void @f() {\nentry:\n  br label %body\nbody:\n  ret void\n}\ndefine void @g() {\nentry:\n  br label %body\nbody:\n  ret void\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let constant = module
        .operand(module.globals().next().unwrap().1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    let Constant::BlockAddress(slots) = *module.value(constant).unwrap().constant().unwrap() else {
        panic!()
    };
    let (function, target) = module.functions().nth(1).unwrap();
    let function_value = target.value;
    let block = target.blocks()[1];
    let block_value = module.block(block).unwrap().value;
    assert_eq!(
        module.set_operand(slots[0], function_value),
        Err(IrError::InvalidBlockAddress)
    );
    assert_eq!(
        module.set_operand(slots[1], block_value),
        Err(IrError::InvalidBlockAddress)
    );
    module
        .set_operands(&[(slots[0], function_value), (slots[1], block_value)])
        .unwrap();
    assert_eq!(
        module.add_block_address_constant(function, block),
        Ok(constant)
    );
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("@address = global ptr blockaddress(@g, %body)"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn batch_operand_updates_validate_final_types_and_support_unfilled_slots() {
    let source = "define i1 @f(i32 %x, i32 %y, i64 %a, i64 %b) {\nentry:\n  %cmp = icmp eq i32 %x, %y\n  ret i1 %cmp\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let args = function.arguments().to_vec();
    let cmp = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let slots = module.instruction(cmp).unwrap().operands().to_vec();
    assert_eq!(
        module.set_operand(slots[0], args[2]),
        Err(IrError::TypeMismatch)
    );
    module
        .set_operands(&[
            (slots[0], args[2]),
            (slots[1], args[3]),
            (slots[0], args[2]),
        ])
        .unwrap();
    assert!(module.uses(args[0]).unwrap().is_empty());
    assert!(module.uses(args[1]).unwrap().is_empty());
    assert_eq!(module.uses(args[2]).unwrap(), &[slots[0]]);
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("%cmp = icmp eq i64 %a, %b"));
    assert_eq!(
        module.set_operands(&[(slots[0], args[0]), (slots[0], args[2])]),
        Err(IrError::ConflictingOperandAssignment)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), output);
    // Failure after staging must restore an empty slot as well as existing uses.
    module.clear_operand(slots[1]).unwrap();
    assert_eq!(
        module.set_operands(&[(slots[0], args[0]), (slots[1], args[3])]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(module.operand(slots[1]).unwrap().value, None);
    assert_eq!(module.uses(args[2]).unwrap(), &[slots[0]]);
    module
        .set_operands(&[(slots[0], args[0]), (slots[1], args[1])])
        .unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
}

#[cfg(debug_assertions)]
#[test]
fn failed_batch_constant_edits_restore_links_use_order_and_hints() {
    use llparse::llvm_ir::{ModuleItem, UseListTarget};
    let source = "@a = global i64 2\n@b = global i64 4\n";
    let mut module = llvm_parse::parse_module("@a = global i64 2\n@b = global i64 4\n").unwrap();
    let one = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let two = module.add_integer_constant(Type::Integer(64), 2).unwrap();
    let first = module
        .add_binary_constant(
            Type::Integer(64),
            Opcode::Add,
            Default::default(),
            [one, one],
        )
        .unwrap();
    let second = module
        .add_binary_constant(
            Type::Integer(64),
            Opcode::Add,
            Default::default(),
            [two, two],
        )
        .unwrap();
    let globals: Vec<_> = module
        .globals()
        .map(|(_, g)| g.initializer.unwrap())
        .collect();
    module
        .set_operands(&[(globals[0], first), (globals[1], second)])
        .unwrap();
    let hint = module.reserve_use_list_order(None, vec![1, 0]).unwrap();
    module
        .set_use_list_target(hint, UseListTarget::Value(one))
        .unwrap();
    let constants: Vec<_> = module
        .globals()
        .map(|(_, global)| {
            module
                .operand(global.initializer.unwrap())
                .unwrap()
                .value
                .unwrap()
        })
        .collect();
    let slots: Vec<_> = constants
        .iter()
        .map(|&constant| {
            module
                .value(constant)
                .unwrap()
                .constant()
                .unwrap()
                .operands()[0]
        })
        .collect();
    let one = module.operand(slots[0]).unwrap().value.unwrap();
    let uses = module.uses(one).unwrap().to_vec();
    let hint = module
        .items()
        .iter()
        .find_map(|item| match item {
            ModuleItem::UseListOrder(id) => Some(*id),
            _ => None,
        })
        .unwrap();
    module
        .set_operands(&[(slots[0], one), (slots[0], one)])
        .unwrap();
    assert!(module.use_list_order_is_active(hint).unwrap());
    // Each assignment is acyclic on its own; together they would form a cycle.
    assert_eq!(
        module.set_operands(&[(slots[0], constants[1]), (slots[1], constants[0])]),
        Err(IrError::InvalidConstant)
    );
    assert_eq!(module.uses(one).unwrap(), uses);
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let mut other = Module::new();
    let foreign = other.add_integer_constant(Type::Integer(64), 3).unwrap();
    assert_eq!(
        module.set_operands(&[(slots[0], constants[1]), (slots[1], foreign)]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    module.set_operands(&[(slots[0], constants[1])]).unwrap();
    assert!(!module.use_list_order_is_active(hint).unwrap());
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn editing_struct_selector_constants_rechecks_gep_users_without_mutation_on_failure() {
    let source = "@g = global { i32, i32 } zeroinitializer\n@p = global <2 x ptr> getelementptr ({ i32, i32 }, ptr @g, i32 0, <2 x i32> <i32 0, i32 0>)\ndefine <2 x ptr> @f(ptr %base) {\nentry:\n  %p = getelementptr { i32, i32 }, ptr %base, i32 0, <2 x i32> <i32 0, i32 0>\n  ret <2 x ptr> %p\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let gep = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let index = module
        .operand(module.instruction(gep).unwrap().operands()[2])
        .unwrap()
        .value
        .unwrap();
    let Constant::Aggregate(slots) = module.value(index).unwrap().constant().unwrap() else {
        panic!()
    };
    let slots = slots.clone();
    let zero = module.operand(slots[0]).unwrap().value.unwrap();
    let uses = module.uses(zero).unwrap().to_vec();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    assert_eq!(module.set_operand(slots[0], one), Err(IrError::InvalidGep));
    assert_eq!(module.uses(zero).unwrap(), uses);
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    module.replace_all_uses(zero, one).unwrap();
    assert_eq!(module.verify(), Ok(()));
    assert!(module.uses(zero).unwrap().is_empty());
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("<2 x i32> <i32 1, i32 1>"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn checked_gep_operand_edits_reject_out_of_range_struct_members() {
    let source = "define ptr @f(ptr %base) {\nentry:\n  %p = getelementptr { i32, i32 }, ptr %base, i32 0, i32 0\n  ret ptr %p\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let gep = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let slot = module.instruction(gep).unwrap().operands()[2];
    let bad = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    assert_eq!(module.set_operand(slot, bad), Err(IrError::InvalidGep));
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
}

#[test]
fn struct_gep_indices_accept_fixed_zero_vectors_and_reject_nonuniform_values() {
    let source = "@g = global { i32, i32 } zeroinitializer\n@vector = global <2 x ptr> getelementptr ({ i32, i32 }, ptr @g, i32 0, <2 x i32> zeroinitializer)\ndefine <2 x ptr> @f(ptr %base) {\nentry:\n  %p = getelementptr { i32, i32 }, ptr %base, i32 0, <2 x i32> zeroinitializer\n  ret <2 x ptr> %p\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    for index in ["<i32 0, i32 0>", "<i32 1, i32 1>"] {
        let source = source.replace("<2 x i32> zeroinitializer", &format!("<2 x i32> {index}"));
        assert_eq!(llvm_parse::parse_module(&source).unwrap().verify(), Ok(()));
    }
    for index in ["<i32 0, i32 1>", "<i32 -1, i32 -1>", "<i32 2, i32 2>"] {
        let source = source.replace("<2 x i32> zeroinitializer", &format!("<2 x i32> {index}"));
        assert!(llvm_parse::parse_module(&source).is_err());
    }
    let scalable = source.replace("<2 x", "<vscale x 2 x");
    assert!(
        llvm_parse::parse_module(&scalable)
            .unwrap_err()
            .message
            .contains("InvalidGep")
    );
}

#[test]
fn gep_constants_distinguish_legacy_index_and_modern_range_constraints() {
    use llparse::llvm_ir::GepInRange;
    let source = "@array = global [4 x i32] zeroinitializer\n@other = global [4 x i32] zeroinitializer\n@first = global ptr getelementptr inbounds ([4 x i32], ptr @array, inrange i64 0, i32 2)\n@second = global ptr getelementptr inbounds ([4 x i32], ptr @array, i64 0, inrange i32 2)\n@modern = global ptr getelementptr inbounds inrange(-8, 16) ([4 x i32], ptr @array, i64 0, i32 2)\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let globals: Vec<_> = module.globals().map(|(_, global)| global.value).collect();
    let constants: Vec<_> = module
        .globals()
        .skip(2)
        .map(|(_, global)| {
            module
                .operand(global.initializer.unwrap())
                .unwrap()
                .value
                .unwrap()
        })
        .collect();
    assert_ne!(constants[0], constants[1]);
    assert_ne!(constants[1], constants[2]);
    let mut properties_and_values = Vec::new();
    for &constant in &constants {
        let Constant::GetElementPtr {
            properties,
            operands,
        } = module.value(constant).unwrap().constant().unwrap()
        else {
            panic!()
        };
        let values: Vec<_> = operands
            .iter()
            .map(|&slot| module.operand(slot).unwrap().value.unwrap())
            .collect();
        properties_and_values.push((properties.clone(), values));
    }
    assert_eq!(
        properties_and_values[0].0.inrange,
        Some(GepInRange::Index(0))
    );
    assert_eq!(
        properties_and_values[1].0.inrange,
        Some(GepInRange::Index(1))
    );
    assert!(matches!(
        properties_and_values[2].0.inrange,
        Some(GepInRange::Range { .. })
    ));
    let (mut properties, values) = properties_and_values[0].clone();
    properties.inrange = Some(GepInRange::Index(2));
    assert_eq!(
        module.add_gep_constant(Type::Pointer { address_space: 0 }, properties, values),
        Err(IrError::InvalidGep)
    );
    module.replace_all_uses(globals[0], globals[1]).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("ptr @other, inrange i64 0, i32 2)"));
    assert!(output.contains("ptr @other, i64 0, inrange i32 2)"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    for invalid in [
        "getelementptr ([4 x i32], inrange ptr @array, i64 0)",
        "getelementptr ([4 x i32], ptr @array, inrange i64 0, inrange i32 2)",
        "getelementptr inrange(-8, 16) ([4 x i32], ptr @array, inrange i64 0)",
    ] {
        let source =
            format!("@array = global [4 x i32] zeroinitializer\n@bad = global ptr {invalid}\n");
        assert!(llvm_parse::parse_module(&source).is_err());
    }
}

#[test]
fn gep_wrap_flags_are_typed_and_canonically_printed() {
    let source = "define ptr @offset(ptr %base, i64 %index) {\nentry:\n  %slot = getelementptr nusw nuw i8, ptr %base, i64 %index\n  ret ptr %slot\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let gep = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let properties = module.instruction(gep).unwrap().gep_properties().unwrap();
    assert!(properties.nusw && properties.nuw);
    assert!(!properties.inbounds);
    let negative = llvm_parse::parse_decimal_integer("-8").unwrap();
    let positive = llvm_parse::parse_decimal_integer("16").unwrap();
    assert!(negative < positive);
    assert!(llvm_parse::parse_decimal_integer("-9").unwrap() < negative);
}

#[test]
fn gep_struct_indices_must_select_constant_i32_fields() {
    let valid = "define ptr @field(ptr %base) {\nentry:\n  %field = getelementptr { i32, i8 }, ptr %base, i64 0, i32 1\n  ret ptr %field\n}\n";
    let graph = llvm_parse::parse_module(valid).unwrap();
    assert_eq!(graph.verify(), Ok(()));
    let nonconstant = valid
        .replace("i32 1", "i32 %index")
        .replace("ptr %base)", "ptr %base, i32 %index)");
    assert!(
        llvm_parse::parse_module(&nonconstant)
            .unwrap_err()
            .message
            .contains("InvalidGep")
    );
    let out_of_range = valid.replace("i32 1", "i32 2");
    assert!(
        llvm_parse::parse_module(&out_of_range)
            .unwrap_err()
            .message
            .contains("InvalidGep")
    );
    let wrong_width = valid.replace("i32 1", "i64 1");
    assert!(
        llvm_parse::parse_module(&wrong_width)
            .unwrap_err()
            .message
            .contains("InvalidGep")
    );
    let extra_scalar_index = valid.replace("i32 1", "i32 1, i64 0");
    assert!(
        llvm_parse::parse_module(&extra_scalar_index)
            .unwrap_err()
            .message
            .contains("InvalidGep")
    );
}

#[test]
fn named_types_resolve_gep_paths_and_keep_module_order() {
    let source = include_str!("../fixtures/value_graph_named_gep.ll");
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    assert_eq!(
        module
            .type_definition("pair")
            .unwrap()
            .body
            .map(|body| llvm_print::display_type_ref(&module, body)
                .unwrap()
                .to_string())
            .unwrap(),
        "{ i32, [4 x i64] }"
    );
    let wrong_field = source.replace("i32 1, i64 2", "i32 2, i64 2");
    assert!(
        llvm_parse::parse_module(&wrong_field)
            .unwrap_err()
            .message
            .contains("InvalidGep")
    );
    let missing = source.replace("%pair = type { i32, [4 x i64] }\n", "");
    assert_eq!(
        llvm_parse::parse_module(&missing).unwrap_err().to_string(),
        "line 3: Use of undefined type named '%pair'"
    );
    let duplicate = format!("%pair = type opaque\n{source}");
    assert_eq!(
        llvm_parse::parse_module(&duplicate)
            .unwrap_err()
            .to_string(),
        "line 2: Redefinition of type '%pair'"
    );
}

#[test]
fn load_store_properties_and_value_links_roundtrip() {
    let source = include_str!("../fixtures/value_graph_memory.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let instructions = module.block(function.blocks()[0]).unwrap().instructions();
    let store = instructions[0];
    let load = instructions[1];
    assert_eq!(module.instruction_form(store), Ok(InstructionForm::Store));
    assert_eq!(module.instruction_form(load), Ok(InstructionForm::Load));
    let properties = module
        .instruction(load)
        .unwrap()
        .memory_properties()
        .unwrap();
    assert!(properties.volatile);
    assert_eq!(properties.alignment, Some(4));
    let (address, value) = (function.arguments()[0], function.arguments()[1]);
    let pointer = module.instruction(load).unwrap().operands()[0];
    assert_eq!(
        module.set_operand(pointer, value),
        Err(IrError::TypeMismatch)
    );
    let store_value = module.instruction(store).unwrap().operands()[0];
    let loaded = module.instruction(load).unwrap().result.unwrap();
    module.set_operand(store_value, loaded).unwrap();
    assert_eq!(module.verify(), Err(IrError::NonDominatingUse));
    module.set_operand(store_value, value).unwrap();
    assert_eq!(module.verify(), Ok(()));
    assert_eq!(module.uses(address).unwrap().len(), 2);
    assert_eq!(
        module.set_memory_properties(
            load,
            llparse::llvm_ir::MemoryProperties {
                volatile: false,
                alignment: Some(3),
                ..Default::default()
            }
        ),
        Err(IrError::InvalidAlignment)
    );
}

#[test]
fn legacy_pointer_memory_operations_use_opaque_pointer_identity() {
    let source = "define i32 @legacy(i32* %address, i32 %value) {\nentry:\n  store i32 %value, i32* %address\n  %loaded = load i32, i32* %address\n  ret i32 %loaded\n}\n";
    let graph = llvm_parse::parse_module(source).unwrap();
    assert_eq!(
        llvm_print::print_module(&graph).unwrap(),
        source.replace("i32*", "ptr")
    );
    let wrong_store = source.replace("store i32 %value", "store i64 1");
    // Pointee spelling does not constrain the access type after upgrading to
    // opaque pointers. The store retains its own explicit i64 access type.
    assert!(llvm_parse::parse_module(&wrong_store).is_ok());
    let wrong_load = source.replace("%loaded = load i32", "%loaded = load i64");
    assert!(llvm_parse::parse_module(&wrong_load).is_err());
}

#[test]
fn declarations_and_variadic_signatures_are_module_items() {
    let source = include_str!("../fixtures/value_graph_declarations.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let functions: Vec<_> = module.functions().collect();
    assert!(functions[0].1.declaration);
    assert!(!functions[0].1.variadic);
    assert!(functions[1].1.declaration && functions[1].1.variadic);
    assert!(!functions[2].1.declaration);
    assert_eq!(
        module.append_block(functions[0].0, None),
        Err(IrError::InvalidDeclaration)
    );
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn direct_indirect_and_variadic_calls_use_linked_callees() {
    let source = include_str!("../fixtures/value_graph_calls.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let functions: Vec<_> = module.functions().collect();
    let format = functions[0].1.value;
    let caller = functions[1].1;
    let callback = caller.arguments()[1];
    let later = functions[2].1.value;
    let entry = caller.blocks()[0];
    let direct = module.block(entry).unwrap().instructions()[0];
    let target = module.instruction(direct).unwrap().operands()[0];
    assert_eq!(module.instruction_form(direct), Ok(InstructionForm::Call));
    assert_eq!(module.uses(later).unwrap(), &[target]);
    assert_eq!(module.uses(format).unwrap().len(), 1);
    module.set_operand(target, format).unwrap();
    assert_eq!(module.operand(target).unwrap().value, Some(format));
    assert!(module.uses(later).unwrap().is_empty());
    assert_eq!(module.uses(format).unwrap().len(), 2);
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("%direct = call i32 @format(i32 %value)")
    );
    assert_eq!(module.verify(), Ok(()));
    module.set_operand(target, callback).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("%direct = call i32 %callback(i32 %value)"));
    assert!(module.uses(later).unwrap().is_empty());
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
    let different_declaration = source.replace("@later(i32)", "@later(i64)");
    assert_eq!(
        llvm_parse::parse_module(&different_declaration)
            .unwrap()
            .verify(),
        Ok(())
    );
    let wrong_signature = source.replace("call i32 @later", "call i32 (i64) @later");
    assert!(
        llvm_parse::parse_module(&wrong_signature)
            .unwrap_err()
            .message
            .contains("TypeMismatch")
    );
}

#[test]
fn calls_own_their_return_and_parameter_types_independently_of_declarations() {
    let source = "declare i64 @target(i64, i64)\ndefine void @f() {\nentry:\n  call void @target()\n  %a = call i32 @target(i32 1)\n  ret void\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let wrong_address_space = source.replace(
        "declare i64 @target(i64, i64)",
        "declare i64 @target(i64, i64) addrspace(3)",
    );
    assert!(llvm_parse::parse_module(&wrong_address_space).is_err());
}

#[test]
fn global_initializers_are_operand_users_and_resolve_forward_symbols() {
    let source = include_str!("../fixtures/value_graph_globals.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let globals: Vec<_> = module.globals().collect();
    let forward = globals[2].1;
    let copy = globals[3].1;
    let later = globals[4].1.value;
    let target = module.functions().next().unwrap().1.value;
    let initializer = forward.initializer.unwrap();
    assert_eq!(
        module.operand(initializer).unwrap().owner,
        llparse::llvm_ir::OperandOwner::Global(globals[2].0)
    );
    assert_eq!(module.uses(target).unwrap(), &[initializer]);
    assert_eq!(module.uses(later).unwrap(), &[copy.initializer.unwrap()]);
    let read = module.functions().nth(1).unwrap().1;
    let local = module
        .instruction(module.block(read.blocks()[0]).unwrap().instructions()[0])
        .unwrap()
        .result
        .unwrap();
    assert_eq!(
        module.set_operand(initializer, local),
        Err(IrError::CrossFunction)
    );
    assert_eq!(module.verify(), Ok(()));
    module.replace_all_uses(later, target).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("@copy = global ptr @target"));
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
}

#[test]
fn aggregate_constants_keep_element_uses_and_print_recursively() {
    let source = include_str!("../fixtures/value_graph_aggregates.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let globals: Vec<_> = module.globals().collect();
    let ints = globals[1].1.initializer.unwrap();
    let ptrs = globals[2].1.initializer.unwrap();
    let ints_value = module.operand(ints).unwrap().value.unwrap();
    let ptrs_value = module.operand(ptrs).unwrap().value.unwrap();
    let Constant::Aggregate(int_slots) = module.value(ints_value).unwrap().constant().unwrap()
    else {
        panic!("expected aggregate")
    };
    let first_int = int_slots[0];
    let target = module.functions().next().unwrap().1.value;
    assert_eq!(
        module.set_operand(first_int, target),
        Err(IrError::TypeMismatch)
    );
    let Constant::Aggregate(ptr_slots) = module.value(ptrs_value).unwrap().constant().unwrap()
    else {
        panic!("expected aggregate")
    };
    assert_eq!(module.operand(ptr_slots[0]).unwrap().value, Some(target));
    assert_eq!(module.uses(target).unwrap().len(), 2);
    let other = module.functions().nth(1).unwrap().1.value;
    module.replace_all_uses(target, other).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("[ptr @other, ptr null]"));
    assert!(printed.contains("{ i32 7, ptr @other }"));
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
}

#[test]
fn byte_string_constants_decode_and_print_llvm_escapes() {
    let source = include_str!("../fixtures/value_graph_strings.ll");
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let globals: Vec<_> = module.globals().collect();
    let escaped = module
        .operand(globals[1].1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    assert_eq!(
        module.value(escaped).unwrap().constant(),
        Some(&Constant::ByteString(vec![b'"', b'\\', b'\n', 0]))
    );
    let bad_length = source.replace("[6 x i8] c\"hello\\00\"", "[5 x i8] c\"hello\\00\"");
    assert!(llvm_parse::parse_module(&bad_length).is_err());
    let bad_escape = source.replace("\\0A", "\\GG");
    assert!(llvm_parse::parse_module(&bad_escape).is_err());
}

#[test]
fn gep_constant_expressions_are_linked_and_mutable() {
    let source = include_str!("../fixtures/value_graph_constexpr_gep.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let globals: Vec<_> = module.globals().collect();
    let array = globals[0].1.value;
    let other = globals[1].1.value;
    let pointer = module
        .operand(globals[2].1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    let Constant::GetElementPtr {
        operands,
        properties,
    } = module.value(pointer).unwrap().constant().unwrap()
    else {
        panic!("expected GEP constant")
    };
    assert!(properties.inbounds);
    let base_slot = operands[0];
    assert_eq!(module.operand(base_slot).unwrap().value, Some(array));
    assert_eq!(module.uses(array).unwrap().len(), 4);
    assert_eq!(
        module.set_operand(base_slot, pointer),
        Err(IrError::InvalidConstant)
    );
    assert_eq!(module.operand(base_slot).unwrap().value, Some(array));
    module.replace_all_uses(array, other).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("ptr @other, i64 0, i64 2)"));
    assert_eq!(module.uses(array).unwrap().len(), 0);
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
    let invalid_range = source.replace("inrange(-8, 16)", "inrange(16, -8)");
    assert!(llvm_parse::parse_module(&invalid_range).is_err());
}

#[test]
fn shared_constants_keep_structural_identity_and_use_lists() {
    // LLVM Assembler/uselistorder.ll exercises a constant used by an alias,
    // an instruction, and a use-list directive that must resolve to that value.
    let source = include_str!("../fixtures/value_graph_shared_constants.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (_, first_function) = module.functions().next().unwrap();
    let loop_block = module.block(first_function.blocks()[1]).unwrap().value;
    assert_eq!(module.uses(loop_block).unwrap().len(), 3);
    assert_eq!(module.ordinary_uses(loop_block).unwrap().len(), 2);
    let (_, alias) = module.indirect_symbols().next().unwrap();
    let constant = module.operand(alias.target).unwrap().value.unwrap();
    let (_, function) = module.functions().nth(1).unwrap();
    let load = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let pointer = module.instruction(load).unwrap().operands()[0];
    assert_eq!(module.operand(pointer).unwrap().value, Some(constant));
    assert_eq!(module.uses(constant).unwrap().len(), 2);
    let Constant::GetElementPtr {
        properties,
        operands,
    } = module.value(constant).unwrap().constant().unwrap()
    else {
        panic!()
    };
    let properties = properties.clone();
    let slots = operands.clone();
    let values: Vec<_> = slots
        .iter()
        .map(|&slot| module.operand(slot).unwrap().value.unwrap())
        .collect();
    let base_uses = module.uses(values[0]).unwrap().to_vec();
    assert_eq!(
        module.add_gep_constant(
            Type::Pointer { address_space: 0 },
            properties.clone(),
            values.clone()
        ),
        Ok(constant)
    );
    assert_eq!(module.uses(values[0]).unwrap(), base_uses);
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("uselistorder ptr getelementptr"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );

    // An incomplete constant cannot be reused. Restoring its input keeps both
    // handles valid even though they now have identical structure.
    module.clear_operand(slots[1]).unwrap();
    let replacement = module
        .add_gep_constant(
            Type::Pointer { address_space: 0 },
            properties,
            values.clone(),
        )
        .unwrap();
    assert_ne!(replacement, constant);
    module.set_operand(slots[1], values[1]).unwrap();
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn use_list_directives_exclude_debug_references_without_losing_graph_links() {
    let source = include_str!("../fixtures/value_graph_debug_records.ll")
        .replace("\n}\n", "\n  uselistorder i32 %x, { 1, 0 }\n}\n");
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let x = function.arguments()[0];
    let order = function.use_list_orders()[0];
    assert!(module.uses(x).unwrap().len() > 2);
    let uses = module.ordinary_uses(x).unwrap();
    assert_eq!(uses.len(), 2);
    assert!(module.use_list_order_is_active(order).unwrap());
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("uselistorder i32 %x, { 1, 0 }"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    let replacement = module.add_integer_constant(Type::Integer(32), 7).unwrap();
    module.replace_all_uses(x, replacement).unwrap();
    assert!(module.uses(x).unwrap().is_empty());
    assert!(!module.use_list_order_is_active(order).unwrap());
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("#dbg_value(!DIArgList(i32 7,"));
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn composite_constant_reuse_respects_types_opcodes_flags_and_predicates() {
    let cases = [
        ("[2 x ptr]", "[ptr @g, ptr @h]"),
        ("{}", "{}"),
        ("<vscale x 2 x ptr>", "splat (ptr @g)"),
        ("ptr", "getelementptr (i32, ptr @g, i64 1)"),
        ("ptr", "getelementptr inbounds (i32, ptr @g, i64 1)"),
        ("i64", "ptrtoint (ptr @g to i64)"),
        ("i32", "ptrtoint (ptr @g to i32)"),
        ("i64", "add (i64 ptrtoint (ptr @g to i64), i64 1)"),
        ("i64", "add nuw (i64 ptrtoint (ptr @g to i64), i64 1)"),
        ("i64", "sub (i64 ptrtoint (ptr @g to i64), i64 1)"),
        ("i1", "icmp eq (ptr @g, ptr @h)"),
        ("i1", "icmp ne (ptr @g, ptr @h)"),
        ("ptr", "extractelement (<2 x ptr> <ptr @g, ptr @h>, i32 0)"),
        ("ptr", "no_cfi @target"),
        ("ptr", "dso_local_equivalent @target"),
        ("ptr", "ptrauth (ptr @target, i32 0)"),
    ];
    let mut source = String::from("@g = global i32 1\n@h = global i32 2\ndeclare void @target()\n");
    for (index, (ty, expression)) in cases.iter().enumerate() {
        if ty.starts_with("<vscale") {
            for suffix in ["a", "b"] {
                source.push_str(&format!(
                    "define {ty} @c{index}{suffix}() {{\nentry:\n  ret {ty} {expression}\n}}\n"
                ));
            }
        } else {
            source.push_str(&format!(
                "@c{index}a = global {ty} {expression}\n@c{index}b = global {ty} {expression}\n"
            ));
        }
    }
    let module = llvm_parse::parse_module(&source).unwrap();
    let mut constants: Vec<_> = module
        .globals()
        .skip(2)
        .map(|(_, global)| {
            module
                .operand(global.initializer.unwrap())
                .unwrap()
                .value
                .unwrap()
        })
        .collect();
    constants.extend(
        module
            .functions()
            .filter(|(_, function)| !function.declaration)
            .map(|(_, function)| {
                let ret = module.block(function.blocks()[0]).unwrap().instructions()[0];
                module
                    .operand(module.instruction(ret).unwrap().operands()[0])
                    .unwrap()
                    .value
                    .unwrap()
            }),
    );
    for pair in constants.chunks_exact(2) {
        assert_eq!(pair[0], pair[1]);
        assert_eq!(
            module
                .uses(pair[0])
                .unwrap()
                .filter(|&slot| matches!(
                    module.operand(slot).unwrap().owner,
                    llparse::llvm_ir::OperandOwner::Global(_)
                        | llparse::llvm_ir::OperandOwner::Instruction(_)
                ))
                .count(),
            2
        );
    }
    let distinct: llparse::hash::HashSet<_> = constants.iter().copied().collect();
    assert_eq!(distinct.len(), cases.len());
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn cast_constant_expressions_are_linked_and_type_checked() {
    let source = include_str!("../fixtures/value_graph_constexpr_cast.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let globals: Vec<_> = module.globals().collect();
    let number = globals[0].1.value;
    let other = globals[1].1.value;
    // All occurrences share the same ptrtoint constant, which alone uses @number.
    assert_eq!(module.uses(number).unwrap().len(), 1);
    module.replace_all_uses(number, other).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert_eq!(printed.matches("ptr @other to i64").count(), 6);
    assert_eq!(module.uses(number).unwrap().len(), 0);
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
    let invalid = source.replace("i32 trunc (i64", "i32 ptrtoint (i64");
    assert!(llvm_parse::parse_module(&invalid).is_err());
    let invalid_flags = source.replace("xor (", "xor nuw (");
    assert!(llvm_parse::parse_module(&invalid_flags).is_err());
}

#[test]
fn cast_instructions_check_types_and_use_links() {
    let source = include_str!("../fixtures/value_graph_casts.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let [pointer, replacement, integer] = function.arguments() else {
        panic!("expected three arguments")
    };
    let (pointer, replacement, integer) = (*pointer, *replacement, *integer);
    assert_eq!(module.uses(pointer).unwrap().len(), 1);
    assert_eq!(
        module.replace_all_uses(pointer, integer),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(module.uses(pointer).unwrap().len(), 1);
    module.replace_all_uses(pointer, replacement).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("ptrtoint ptr %q to i64"));
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
    let invalid = source.replace("trunc i64 %address to i32", "trunc i64 %address to i128");
    assert!(llvm_parse::parse_module(&invalid).is_err());
}

#[test]
fn aggregate_value_instructions_check_paths_and_links() {
    let source = include_str!("../fixtures/value_graph_aggregate_values.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let aggregate = function.arguments()[0];
    let replacement = function.arguments()[1];
    let block = function.blocks()[0];
    let first = module.block(block).unwrap().instructions()[0];
    let second = module.block(block).unwrap().instructions()[1];
    assert_eq!(
        module.instruction(second).unwrap().aggregate_indices(),
        Some(&[1, 1][..])
    );
    assert_eq!(
        module.set_aggregate_indices(first, vec![1]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(
        module.instruction(first).unwrap().aggregate_indices(),
        Some(&[0][..])
    );
    assert_eq!(
        module.set_aggregate_indices(second, vec![1, 9]),
        Err(IrError::InvalidAggregateIndex)
    );
    module.set_aggregate_indices(second, vec![1, 0]).unwrap();
    module.replace_all_uses(aggregate, replacement).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("extractvalue %pair %other, 1, 0"));
    assert_eq!(module.uses(aggregate).unwrap().len(), 0);
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
    let missing_index = source.replace("extractvalue %pair %agg, 0", "extractvalue %pair %agg");
    assert!(llvm_parse::parse_module(&missing_index).is_err());
}

#[test]
fn vector_lane_instructions_keep_operand_links() {
    let source = include_str!("../fixtures/value_graph_vector_ops.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let first_vector = function.arguments()[0];
    let second_vector = function.arguments()[1];
    let block = function.blocks()[0];
    let extract = module.block(block).unwrap().instructions()[0];
    let shuffle = module.block(block).unwrap().instructions()[2];
    assert_eq!(module.uses(first_vector).unwrap().len(), 2);
    let mask_slot = module.instruction(shuffle).unwrap().operands()[2];
    let mask = module.operand(mask_slot).unwrap().value.unwrap();
    let Constant::Aggregate(elements) = module.value(mask).unwrap().constant().unwrap() else {
        panic!("expected vector mask constant")
    };
    let element_slot = elements[1];
    let invalid_index = module.add_integer_constant(Type::Integer(32), 8).unwrap();
    assert_eq!(
        module.set_operand(element_slot, invalid_index),
        Err(IrError::InvalidShuffleMask)
    );
    let index_slot = module.instruction(extract).unwrap().operands()[1];
    assert_eq!(
        module.set_operand(index_slot, second_vector),
        Err(IrError::TypeMismatch)
    );
    module
        .replace_all_uses(first_vector, second_vector)
        .unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("extractelement <4 x i32> %b, i32 %index"));
    assert!(printed.contains("insertelement <4 x i32> %b, i32 %value"));
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
    let invalid_mask = source.replace("<2 x i32> <i32 0, i32 5>", "<2 x i64> <i64 0, i64 5>");
    assert!(llvm_parse::parse_module(&invalid_mask).is_err());
    let out_of_range = source.replace("<i32 0, i32 5>", "<i32 0, i32 8>");
    assert!(llvm_parse::parse_module(&out_of_range).is_err());
}

#[test]
fn alloca_instructions_link_counts_and_keep_typed_properties() {
    let source = include_str!("../fixtures/value_graph_alloca.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let count = function.arguments()[0];
    let other = function.arguments()[1];
    let block = function.blocks()[0];
    let variable = module.block(block).unwrap().instructions()[2];
    let elsewhere = module.block(block).unwrap().instructions()[6];
    assert_eq!(
        module
            .instruction(variable)
            .unwrap()
            .alloca_properties()
            .unwrap()
            .alignment,
        Some(16)
    );
    let mut invalid_properties = module
        .instruction(variable)
        .unwrap()
        .alloca_properties()
        .unwrap()
        .clone();
    invalid_properties.address_space = 5;
    assert_eq!(
        module.set_alloca_properties(variable, invalid_properties),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(
        module
            .instruction(variable)
            .unwrap()
            .alloca_properties()
            .unwrap()
            .address_space,
        0
    );
    assert_eq!(
        module
            .value(module.instruction(elsewhere).unwrap().result.unwrap())
            .unwrap()
            .ty,
        module
            .types()
            .lookup(&Type::Pointer { address_space: 5 })
            .unwrap()
    );
    let slot = module.instruction(variable).unwrap().operands()[0];
    assert_eq!(module.set_operand(slot, count), Ok(()));
    assert_eq!(module.uses(other).unwrap().len(), 0);
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("alloca i8, i32 %n, align 16"));
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
    let bad_align = source.replace("align 16", "align 3");
    assert!(llvm_parse::parse_module(&bad_align).is_err());
}

#[test]
fn switch_cases_are_linked_cfg_edges() {
    let source = include_str!("../fixtures/value_graph_switch.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, repeated) = module.functions().nth(1).unwrap();
    let [repeated_entry, repeated_join] = repeated.blocks() else {
        panic!("expected repeated edge blocks")
    };
    assert_eq!(
        module.successors(*repeated_entry).unwrap(),
        vec![*repeated_join, *repeated_join]
    );
    assert_eq!(
        module.predecessors(*repeated_join).unwrap(),
        vec![*repeated_entry, *repeated_entry]
    );
    let (_, function) = module.functions().next().unwrap();
    let [entry, zero, one, default] = function.blocks() else {
        panic!("expected four blocks")
    };
    let (entry, zero, one, default) = (*entry, *zero, *one, *default);
    assert_eq!(module.successors(entry).unwrap(), vec![default, zero, one]);
    assert_eq!(module.predecessors(one).unwrap(), vec![entry]);
    let terminator = module.block(entry).unwrap().instructions()[0];
    let slots = module.instruction(terminator).unwrap().operands().to_vec();
    let wrong_type = module.add_integer_constant(Type::Integer(16), 7).unwrap();
    assert_eq!(
        module.set_operand(slots[2], wrong_type),
        Err(IrError::TypeMismatch)
    );
    let duplicate_case = module.operand(slots[4]).unwrap().value.unwrap();
    assert_eq!(
        module.set_operand(slots[2], duplicate_case),
        Err(IrError::InvalidSwitch)
    );
    let condition = module
        .function(module.block(entry).unwrap().parent)
        .unwrap()
        .arguments()[0];
    assert_eq!(
        module.set_operand(slots[2], condition),
        Err(IrError::InvalidSwitch)
    );
    let one_value = module.block(one).unwrap().value;
    module.set_operand(slots[3], one_value).unwrap();
    assert_eq!(module.successors(entry).unwrap(), vec![default, one, one]);
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("i32 0, label %one"));
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
    let invalid_case = source.replace("i32 0, label %zero", "i32 %x, label %zero");
    assert!(llvm_parse::parse_module(&invalid_case).is_err());
    let repeated_case = source.replace("i32 1, label %one", "i32 0, label %one");
    assert!(llvm_parse::parse_module(&repeated_case).is_err());
    let wrong_type = source.replace("i32 1, label %one", "i16 7, label %one");
    assert!(llvm_parse::parse_module(&wrong_type).is_err());
}

#[test]
fn indirect_branch_accepts_nested_constant_addresses() {
    let source = "define void @f() {\nentry:\n  indirectbr ptr blockaddress(@f, %dest), [label %dest]\ndest:\n  ret void\n}\n";
    let module = llvm_parse::parse(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (function_id, function) = module.functions().next().unwrap();
    let entry = function.blocks()[0];
    let dest = function.blocks()[1];
    assert_eq!(module.successors(entry).unwrap(), vec![dest]);
    let branch = module.block(entry).unwrap().instructions()[0];
    let address_slot = module.instruction(branch).unwrap().operands()[0];
    let address = module.operand(address_slot).unwrap().value.unwrap();
    assert!(matches!(
        module.value(address).unwrap().constant(),
        Some(Constant::BlockAddress([function, block]))
            if module.operand(*function).unwrap().value == Some(module.function(function_id).unwrap().value)
                && module.operand(*block).unwrap().value == Some(module.block(dest).unwrap().value)
    ));
    for invalid in [
        source.replace(", [label %dest]", " [label %dest]"),
        source.replace(", [label %dest]", ", [label %dest], i32 0"),
    ] {
        assert!(llvm_parse::parse(&invalid).is_err());
    }
}

#[test]
fn indirect_branch_destinations_are_linked_cfg_edges() {
    let source = include_str!("../fixtures/value_graph_indirectbr.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let [entry, zero, one] = function.blocks() else {
        panic!("expected three blocks")
    };
    let (entry, zero, one) = (*entry, *zero, *one);
    assert_eq!(module.successors(entry).unwrap(), vec![zero, one]);
    let (_, empty) = module.functions().nth(1).unwrap();
    assert!(module.successors(empty.blocks()[0]).unwrap().is_empty());
    let foreign = module.block(empty.blocks()[0]).unwrap().value;
    let branch = module.block(entry).unwrap().instructions()[0];
    let target_slot = module.instruction(branch).unwrap().operands()[1];
    assert_eq!(
        module.set_operand(target_slot, foreign),
        Err(IrError::CrossFunction)
    );
    let one_value = module.block(one).unwrap().value;
    module.set_operand(target_slot, one_value).unwrap();
    assert_eq!(module.successors(entry).unwrap(), vec![one, one]);
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("indirectbr ptr %address, [label %one, label %one]"));
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
}

#[test]
fn blockaddresses_share_identity_and_follow_function_address_spaces() {
    let source = "@a = global ptr addrspace(5) blockaddress (@f, %one)\n@b = global ptr addrspace(5) blockaddress(@f, %one)\ndefine void @f() addrspace(5) {\nentry:\n  br label %one\none:\n  br label %two\ntwo:\n  ret void\n}\ndeclare void @other()\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (function, f) = module.functions().next().unwrap();
    let one = f.blocks()[1];
    let two = f.blocks()[2];
    let constants: Vec<_> = module
        .globals()
        .map(|(_, g)| {
            module
                .operand(g.initializer.unwrap())
                .unwrap()
                .value
                .unwrap()
        })
        .collect();
    assert_eq!(constants[0], constants[1]);
    let constant = constants[0];
    assert_eq!(module.uses(constant).unwrap().len(), 2);
    assert_eq!(
        module.value(constant).unwrap().ty,
        module
            .types()
            .lookup(&Type::Pointer { address_space: 5 })
            .unwrap()
    );
    assert_eq!(
        module.add_block_address_constant(function, one),
        Ok(constant)
    );
    let Constant::BlockAddress([function_slot, block_slot]) =
        *module.value(constant).unwrap().constant().unwrap()
    else {
        panic!()
    };
    let other = module.functions().nth(1).unwrap().1.value;
    assert_eq!(
        module.set_operand(function_slot, other),
        Err(IrError::TypeMismatch)
    );
    let two_value = module.block(two).unwrap().value;
    module.set_operand(block_slot, two_value).unwrap();
    assert_eq!(
        module.add_block_address_constant(function, two),
        Ok(constant)
    );
    assert_ne!(
        module.add_block_address_constant(function, one).unwrap(),
        constant
    );
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("@a = global ptr addrspace(5) blockaddress(@f, %two)"));
    assert!(output.contains("@b = global ptr addrspace(5) blockaddress(@f, %two)"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    let wrong_space = source.replace("@a = global ptr addrspace(5)", "@a = global ptr");
    assert!(llvm_parse::parse_module(&wrong_space).is_err());
}

#[test]
fn blockaddress_constants_link_functions_and_blocks() {
    let source = include_str!("../fixtures/value_graph_blockaddress.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let [_, left, right] = function.blocks() else {
        panic!("expected three blocks")
    };
    let left_value = module.block(*left).unwrap().value;
    let right_value = module.block(*right).unwrap().value;
    let (_, other) = module.functions().nth(1).unwrap();
    let foreign_block = module.block(other.blocks()[0]).unwrap().value;
    let (_, table) = module.globals().next().unwrap();
    let initializer = module
        .operand(table.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    let Constant::Aggregate(elements) = module.value(initializer).unwrap().constant().unwrap()
    else {
        panic!("expected blockaddress table")
    };
    let first = module.operand(elements[0]).unwrap().value.unwrap();
    let Constant::BlockAddress([_, block_slot]) = module.value(first).unwrap().constant().unwrap()
    else {
        panic!("expected blockaddress constant")
    };
    let block_slot = *block_slot;
    assert_eq!(
        module.set_operand(block_slot, foreign_block),
        Err(IrError::InvalidBlockAddress)
    );
    assert_eq!(module.uses(left_value).unwrap().len(), 2);
    module.replace_all_uses(left_value, right_value).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(
        printed.contains("[ptr blockaddress(@target, %right), ptr blockaddress(@target, %right)]")
    );
    assert_eq!(module.uses(left_value).unwrap().len(), 0);
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
    let invalid = source.replace(
        "blockaddress(@target, %left)",
        "blockaddress(@target, %missing)",
    );
    assert!(llvm_parse::parse_module(&invalid).is_err());
}

#[test]
fn implicit_blocks_and_unnamed_values_receive_canonical_numbers() {
    let source = include_str!("../fixtures/value_graph_implicit_numbering.ll");
    let module = llvm_parse::parse_module(source).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("define i32 @gaps(i32 %a) {\n0:\n  %1 = add i32 %a, 1\n  br label %2\n2:\n  %3 = mul i32 %1, %1"));
    assert!(printed.contains("define i32 @implicit(ptr %p) {\n0:\n  %1 = call i32 @callee(i32 1)\n  %2 = load i32, ptr %p\n  %3 = add i32 %1, %2"));
    assert!(
        printed
            .contains("define i32 @unnamed_arguments(i32 %0, i32 %1) {\n2:\n  %3 = add i32 %0, %1")
    );
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
}

#[test]
fn integer_binary_families_and_flags_are_typed() {
    let source = include_str!("../fixtures/value_graph_integer_ops.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let block = function.blocks()[0];
    let instructions = module.block(block).unwrap().instructions().to_vec();
    assert!(
        module
            .instruction(instructions[0])
            .unwrap()
            .integer_flags()
            .unwrap()
            .nuw
    );
    assert!(
        module
            .instruction(instructions[2])
            .unwrap()
            .integer_flags()
            .unwrap()
            .exact
    );
    assert!(
        module
            .instruction(instructions[8])
            .unwrap()
            .integer_flags()
            .unwrap()
            .disjoint
    );
    let mut flags = module
        .instruction(instructions[2])
        .unwrap()
        .integer_flags()
        .unwrap();
    flags.nuw = true;
    assert_eq!(
        module.set_integer_flags(instructions[2], flags),
        Err(IrError::InvalidFlags)
    );
    assert!(
        module
            .instruction(instructions[2])
            .unwrap()
            .integer_flags()
            .unwrap()
            .exact
    );
    let invalid = source.replace("or disjoint i32", "or exact i32");
    assert!(llvm_parse::parse_module(&invalid).is_err());
    let invalid_vector = source.replace("<2 x i32> %a, %b", "<2 x float> %a, %b");
    assert!(llvm_parse::parse_module(&invalid_vector).is_err());
}

#[test]
fn integer_cast_flags_and_vector_widths_are_checked() {
    let source = include_str!("../fixtures/value_graph_integer_casts.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let block = function.blocks()[0];
    let instructions = module.block(block).unwrap().instructions().to_vec();
    assert!(
        module
            .instruction(instructions[0])
            .unwrap()
            .cast_flags()
            .unwrap()
            .nuw
    );
    assert!(
        module
            .instruction(instructions[2])
            .unwrap()
            .cast_flags()
            .unwrap()
            .nneg
    );
    let mut flags = module
        .instruction(instructions[2])
        .unwrap()
        .cast_flags()
        .unwrap();
    flags.nsw = true;
    assert_eq!(
        module.set_cast_flags(instructions[2], flags),
        Err(IrError::InvalidFlags)
    );
    assert!(
        module
            .instruction(instructions[2])
            .unwrap()
            .cast_flags()
            .unwrap()
            .nneg
    );
    let invalid_width = source.replace(
        "trunc <2 x i64> %wide to <2 x i32>",
        "trunc <2 x i64> %wide to <3 x i32>",
    );
    assert!(llvm_parse::parse_module(&invalid_width).is_err());
}

#[test]
fn float_casts_link_operands_and_validate_types() {
    let source = include_str!("../fixtures/value_graph_float_casts.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, function) = module.functions().next().unwrap();
    let integer = function.arguments()[0];
    let float = function.arguments()[1];
    let first = module.block(function.blocks()[0]).unwrap().instructions()[0];
    assert!(
        module
            .instruction(first)
            .unwrap()
            .cast_flags()
            .unwrap()
            .nneg
    );
    let slot = module.instruction(first).unwrap().operands()[0];
    assert_eq!(module.set_operand(slot, float), Err(IrError::TypeMismatch));
    assert_eq!(module.operand(slot).unwrap().value, Some(integer));
    let invalid = source.replace("fpext float %f to double", "fpext float %f to half");
    assert!(llvm_parse::parse_module(&invalid).is_err());
}

#[test]
fn vector_icmp_and_select_use_typed_lanes() {
    let source = include_str!("../fixtures/value_graph_vector_icmp.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (_, vector_function) = module.functions().next().unwrap();
    let vector_block = vector_function.blocks()[0];
    let compare = module.block(vector_block).unwrap().instructions()[0];
    let select = module.block(vector_block).unwrap().instructions()[1];
    let compare_result = module.instruction(compare).unwrap().result.unwrap();
    assert_eq!(
        module.value(compare_result).unwrap().ty,
        module
            .types()
            .lookup(&Type::Vector {
                count: 4,
                scalable: false,
                element: TypeRef::I1
            })
            .unwrap()
    );
    let data_value = vector_function.arguments()[0];
    let condition_slot = module.instruction(select).unwrap().operands()[0];
    assert_eq!(
        module.set_operand(condition_slot, data_value),
        Err(IrError::TypeMismatch)
    );
    let (_, scalar_function) = module.functions().nth(1).unwrap();
    let scalar_compare = module
        .block(scalar_function.blocks()[0])
        .unwrap()
        .instructions()[0];
    assert!(
        module
            .instruction(scalar_compare)
            .unwrap()
            .icmp_properties()
            .unwrap()
            .samesign
    );
    module
        .set_icmp_predicate(scalar_compare, llparse::llvm_ir::IcmpPredicate::Eq)
        .unwrap();
    assert!(
        module
            .instruction(scalar_compare)
            .unwrap()
            .icmp_properties()
            .unwrap()
            .samesign
    );
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("icmp samesign eq i32"));
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
    let wrong_lanes = source.replace("select <4 x i1> %less", "select <2 x i1> %less");
    assert!(llvm_parse::parse_module(&wrong_lanes).is_err());
}

#[test]
fn insertion_and_cfg_queries_keep_instruction_handles_stable() {
    let source = include_str!("../fixtures/value_graph_loop.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let [entry, loop_block, exit] = function.blocks() else {
        panic!("expected three blocks")
    };
    let (entry, loop_block, exit) = (*entry, *loop_block, *exit);
    assert_eq!(module.successors(entry).unwrap(), vec![loop_block]);
    assert_eq!(
        module.successors(loop_block).unwrap(),
        vec![loop_block, exit]
    );
    assert_eq!(
        module.predecessors(loop_block).unwrap(),
        vec![entry, loop_block]
    );
    let seed = module
        .function(module.block(entry).unwrap().parent)
        .unwrap()
        .arguments()[0];
    let ret = module.block(exit).unwrap().instructions()[0];
    let added = module
        .insert_instruction_before(
            ret,
            Opcode::Add,
            Some((TypeRef::I64, Some("extra".into()))),
            2,
        )
        .unwrap();
    let slots = module.instruction(added).unwrap().operands().to_vec();
    module.set_operand(slots[0], seed).unwrap();
    module.set_operand(slots[1], seed).unwrap();
    let result = module.instruction(added).unwrap().result.unwrap();
    let ret_slot = module.instruction(ret).unwrap().operands()[0];
    module.set_operand(ret_slot, result).unwrap();
    assert_eq!(module.block(exit).unwrap().instructions(), &[added, ret]);
    assert_eq!(module.verify(), Ok(()));
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("  %extra = add i64 %seed, %seed\n  ret i64 %extra"));
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
}

#[test]
fn phi_incomings_must_match_predecessor_edges() {
    let source = include_str!("../fixtures/value_graph_loop.ll");
    let changed = source.replace("[ %seed, %entry ]", "[ %seed, %loop ]");
    assert!(llvm_parse::parse_module(&changed).is_err());
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let [entry, _, exit] = function.blocks() else {
        panic!("expected three blocks")
    };
    let (entry, exit) = (*entry, *exit);
    let branch = module.block(entry).unwrap().instructions()[0];
    let target = module.instruction(branch).unwrap().operands()[0];
    module
        .set_operand(target, module.block(exit).unwrap().value)
        .unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidPhi));
}

#[test]
fn phi_incoming_edits_preserve_live_slot_handles_and_reverse_uses() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_loop.ll")).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let [entry, loop_block, _] = function.blocks() else {
        panic!("expected three blocks")
    };
    let (entry, loop_block, seed) = (*entry, *loop_block, function.arguments()[0]);
    let phi = module.block(loop_block).unwrap().instructions()[0];
    let original = module.instruction(phi).unwrap().operands().to_vec();
    let appended = module.append_phi_incoming(phi, seed, entry).unwrap();
    assert_eq!(module.operand(appended[0]).unwrap().index, 4);
    assert_eq!(module.verify_links(), Ok(()));
    assert_eq!(module.verify(), Err(IrError::InvalidPhi));
    module.remove_phi_incoming(phi, 0).unwrap();
    assert_eq!(module.operand(original[0]), Err(IrError::InvalidHandle));
    assert_eq!(module.operand(original[1]), Err(IrError::InvalidHandle));
    assert_eq!(module.operand(original[2]).unwrap().index, 0);
    assert_eq!(module.operand(appended[0]).unwrap().index, 2);
    assert_eq!(module.verify(), Ok(()));
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("[ %next, %loop ], [ %seed, %entry ]"));
    assert_eq!(llvm_parse::parse_module(&printed).unwrap().verify(), Ok(()));
}

#[test]
fn dominance_uses_reachability_of_each_use_and_phi_incoming_edge() {
    let source = "define i32 @f() {\nentry:\n  br label %exit\ndead:\n  %cycle = add i32 %cycle, %later\n  %later = add i32 %cycle, 1\n  br label %exit\nexit:\n  %merged = phi i32 [ 0, %entry ], [ %merged, %dead ]\n  ret i32 %merged\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let (function_id, function) = module.functions().next().unwrap();
    let tree = module.dominator_tree(function_id).unwrap().unwrap();
    assert!(!tree.is_reachable(function.blocks()[1]));
    assert!(tree.is_reachable(function.blocks()[2]));

    // Making the dead cycle reachable exposes the illegal self/forward uses.
    let reachable_cycle = source
        .replacen("br label %exit", "br label %dead", 1)
        .replace("[ 0, %entry ], ", "");
    assert!(
        llvm_parse::parse_module(&reachable_cycle)
            .unwrap_err()
            .message
            .contains("NonDominatingUse")
    );
    // A definition in dead code still cannot feed a reachable ordinary use.
    let escaping_definition = source.replace("ret i32 %merged", "ret i32 %later");
    assert!(
        llvm_parse::parse_module(&escaping_definition)
            .unwrap_err()
            .message
            .contains("NonDominatingUse")
    );
    // The PHI itself is reachable, but its dead incoming edge permits this use.
    let dead_edge = source.replace("[ %merged, %dead ]", "[ %later, %dead ]");
    assert_eq!(
        llvm_parse::parse_module(&dead_edge).unwrap().verify(),
        Ok(())
    );
}

#[test]
fn verifier_checks_ssa_dominance_and_phi_edge_uses() {
    let forward = "define i32 @f(i32 %x) {\nentry:\n  %a = add i32 %b, 1\n  %b = add i32 %x, 1\n  ret i32 %a\n}\n";
    assert!(
        llvm_parse::parse_module(forward)
            .unwrap_err()
            .message
            .contains("NonDominatingUse")
    );

    let valid = "define i32 @f(i1 %condition, i32 %x) {\nentry:\n  br i1 %condition, label %left, label %right\nleft:\n  %only = add i32 %x, 1\n  br label %merge\nright:\n  br label %merge\nmerge:\n  %merged = phi i32 [ %only, %left ], [ %x, %right ]\n  ret i32 %merged\n}\n";
    let module = llvm_parse::parse_module(valid).unwrap();
    let (function_id, function) = module.functions().next().unwrap();
    let [entry, left, right, merge] = function.blocks() else {
        panic!("expected four blocks")
    };
    let tree = module.dominator_tree(function_id).unwrap().unwrap();
    assert!(tree.dominates(*entry, *merge));
    assert!(!tree.dominates(*left, *merge));
    assert!(!tree.dominates(*right, *merge));
    assert_eq!(module.verify(), Ok(()));

    let bad_phi = valid.replace("[ %x, %right ]", "[ %only, %right ]");
    assert!(
        llvm_parse::parse_module(&bad_phi)
            .unwrap_err()
            .message
            .contains("NonDominatingUse")
    );
    let bad_merge = valid.replace(
        "  %merged = phi i32 [ %only, %left ], [ %x, %right ]",
        "  %merged = add i32 %only, %x",
    );
    assert!(
        llvm_parse::parse_module(&bad_merge)
            .unwrap_err()
            .message
            .contains("NonDominatingUse")
    );
}

#[test]
fn values_track_each_operand_use_and_replacement() {
    let mut module = Module::new();
    let function = module.add_function("f");
    let block = module.append_block(function, Some("entry".into())).unwrap();
    let left = module
        .add_argument(function, Type::Integer(32), Some("left".into()))
        .unwrap();
    let right = module
        .add_argument(function, Type::Integer(32), Some("right".into()))
        .unwrap();
    let add = module
        .append_instruction(
            block,
            Opcode::Add,
            Some((TypeRef::I32, Some("sum".into()))),
            2,
        )
        .unwrap();
    let operands = module.instruction(add).unwrap().operands().to_vec();
    module.set_operand(operands[0], left).unwrap();
    module.set_operand(operands[1], left).unwrap();
    assert_eq!(module.uses(left).unwrap(), operands);
    assert_eq!(
        module.value(left).unwrap().kind,
        ValueKind::Argument { function, index: 0 }
    );
    let wrong_type = module.add_constant(Type::Integer(64)).unwrap();
    assert_eq!(
        module.replace_all_uses(left, wrong_type),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(module.uses(left).unwrap(), operands);
    module.replace_all_uses(left, right).unwrap();
    assert!(module.uses(left).unwrap().is_empty());
    assert_eq!(module.uses(right).unwrap(), operands);
    assert_eq!(module.operand(operands[0]).unwrap().value, Some(right));
    assert_eq!(module.operand(operands[1]).unwrap().value, Some(right));
    assert_eq!(module.verify_links(), Ok(()));
}

#[test]
fn forward_and_backedge_values_and_erasure() {
    let mut module = Module::new();
    let function = module.add_function("loop");
    let block = module.append_block(function, Some("loop".into())).unwrap();
    let phi = module
        .append_instruction(
            block,
            Opcode::Phi,
            Some((TypeRef::I64, Some("i".into()))),
            2,
        )
        .unwrap();
    let update = module
        .append_instruction(
            block,
            Opcode::Add,
            Some((TypeRef::I64, Some("next".into()))),
            2,
        )
        .unwrap();
    let phi_value = module.instruction(phi).unwrap().result.unwrap();
    let update_value = module.instruction(update).unwrap().result.unwrap();
    let phi_operands = module.instruction(phi).unwrap().operands().to_vec();
    let update_operands = module.instruction(update).unwrap().operands().to_vec();
    module.set_operand(phi_operands[0], update_value).unwrap();
    module
        .set_operand(phi_operands[1], module.block(block).unwrap().value)
        .unwrap();
    module.set_operand(update_operands[0], phi_value).unwrap();
    let one = module.add_constant(Type::Integer(64)).unwrap();
    module.set_operand(update_operands[1], one).unwrap();
    assert_eq!(module.erase_instruction(update), Err(IrError::LiveUses));
    assert_eq!(module.verify_links(), Ok(()));
    let zero = module.add_constant(Type::Integer(64)).unwrap();
    module.replace_all_uses(update_value, zero).unwrap();
    module.erase_instruction(update).unwrap();
    assert_eq!(
        module.operand(update_operands[0]),
        Err(IrError::InvalidHandle)
    );
    assert!(matches!(
        module.value(update_value),
        Err(IrError::InvalidHandle)
    ));
    assert_eq!(module.uses(phi_value).unwrap().len(), 0);
    assert_eq!(module.verify_links(), Ok(()));
}

#[cfg(debug_assertions)]
#[test]
fn handles_and_local_values_cannot_cross_modules_or_functions() {
    let mut first = Module::new();
    let mut second = Module::new();
    let first_function = first.add_function("first");
    let other_function = first.add_function("other");
    let first_block = first.append_block(first_function, None).unwrap();
    let local = first
        .add_argument(other_function, Type::Integer(8), None)
        .unwrap();
    let instruction = first
        .append_instruction(first_block, Opcode::Add, Some((TypeRef::I8, None)), 2)
        .unwrap();
    let operand = first.instruction(instruction).unwrap().operands()[0];
    assert_eq!(
        first.set_operand(operand, local),
        Err(IrError::CrossFunction)
    );
    let foreign_function = second.add_function("foreign");
    let foreign = second
        .add_argument(foreign_function, Type::Integer(8), None)
        .unwrap();
    assert_eq!(
        first.set_operand(operand, foreign),
        Err(IrError::ForeignHandle)
    );
    assert!(matches!(first.value(foreign), Err(IrError::ForeignHandle)));
    assert_eq!(first.verify_links(), Ok(()));
}

#[test]
fn instruction_contracts_reject_invalid_edits_without_changing_links() {
    let mut module = Module::new();
    let function = module
        .add_function_with_type("f", Type::Integer(32))
        .unwrap();
    let block = module.append_block(function, Some("entry".into())).unwrap();
    let value = module
        .add_argument(function, Type::Integer(32), Some("x".into()))
        .unwrap();
    let wrong = module.add_constant(Type::Integer(1)).unwrap();
    let label = module.block(block).unwrap().value;
    assert_eq!(
        module.append_instruction(block, Opcode::Add, Some((TypeRef::I32, None)), 1),
        Err(IrError::InvalidOperandCount)
    );
    assert!(module.block(block).unwrap().instructions().is_empty());
    let add = module
        .append_instruction(block, Opcode::Add, Some((TypeRef::I32, None)), 2)
        .unwrap();
    assert_eq!(
        module.instruction_form(add),
        Ok(InstructionForm::IntegerBinary)
    );
    let operands = module.instruction(add).unwrap().operands().to_vec();
    module.set_operand(operands[0], value).unwrap();
    assert_eq!(
        module.set_operand(operands[0], wrong),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(
        module.set_operand(operands[1], label),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(module.operand(operands[0]).unwrap().value, Some(value));
    assert_eq!(module.uses(value).unwrap(), &[operands[0]]);
    let branch = module
        .append_instruction(block, Opcode::Br, None, 1)
        .unwrap();
    assert_eq!(module.instruction_form(branch), Ok(InstructionForm::Branch));
    let target = module.instruction(branch).unwrap().operands()[0];
    assert_eq!(
        module.set_operand(target, value),
        Err(IrError::TypeMismatch)
    );
    module.set_operand(target, label).unwrap();
    assert_eq!(module.verify_links(), Ok(()));
}

#[test]
fn dense_slots_sparse_numbers_and_quoted_digits_remain_distinct() {
    let source = r#"define i32 @f(i32, i32 %"0") {
  %2 = add i32 %00, %"0"
  %18446744073709551614 = add i32 %2, %0
  ret i32 %18446744073709551614
}
"#;
    let module = llvm_parse::parse_module(source).unwrap();
    let function = module.functions().next().unwrap().1;
    let instructions = module.block(function.blocks()[0]).unwrap().instructions();
    let first = module.instruction(instructions[0]).unwrap().operands();
    let second = module.instruction(instructions[1]).unwrap().operands();
    assert_eq!(
        module.uses(function.arguments()[0]).unwrap(),
        &[first[0], second[1]]
    );
    assert_eq!(module.uses(function.arguments()[1]).unwrap(), &[first[1]]);
    // Parameter IDs on a declaration need not increase. A duplicate may
    // already be in the sparse table when the prefix reaches its number.
    assert!(llvm_parse::parse_module("declare void @d(i8 %2, i8 %0, i8 %1, i8 %2)").is_err());
}

#[test]
fn forward_uses_follow_ordinary_uses_in_text_order() {
    let module = llvm_parse::parse_module(
        "define i32 @f(i1 %c) {
entry:
  br label %loop
loop:
  %a = phi i32 [0, %entry], [%b, %loop]
  %b = phi i32 [1, %entry], [%b, %loop]
  %sum = add i32 %b, %b
  br i1 %c, label %loop, label %exit
exit:
  ret i32 %sum
}",
    )
    .unwrap();
    let function = module.functions().next().unwrap().1;
    let block = module.block(function.blocks()[1]).unwrap();
    let [a, b, sum, branch] = block.instructions() else {
        panic!()
    };
    let a = module.instruction(*a).unwrap();
    let b = module.instruction(*b).unwrap();
    let sum = module.instruction(*sum).unwrap();
    let branch = module.instruction(*branch).unwrap();
    let entry = module.block(function.blocks()[0]).unwrap();
    let jump = module.instruction(entry.instructions()[0]).unwrap();
    assert_eq!(
        module.uses(b.result.unwrap()).unwrap(),
        &[
            sum.operands()[0],
            sum.operands()[1],
            a.operands()[2],
            b.operands()[2]
        ]
    );
    assert_eq!(
        module.uses(block.value).unwrap(),
        &[
            a.operands()[3],
            b.operands()[3],
            branch.operands()[1],
            jump.operands()[0]
        ]
    );
}

#[test]
fn flag_attributes_end_before_the_next_attribute_or_operand() {
    let source = "declare noundef i32 @g(ptr nonnull align 8) nounwind uwtable\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let error = llvm_parse::parse_module("declare void @bad(ptr align)\ninvalid!").unwrap_err();
    assert_eq!(error.line, 1);
    assert_eq!(
        error.message,
        "InvalidAttribute: expected attribute argument"
    );
}

#[test]
fn local_slot_errors_keep_the_spelling_and_wait_for_resolution() {
    for name in ["0", "000", "4294967296"] {
        let source = format!("define i64 @f(i32 %{name}) {{\n ret i64 %{name}\n}}\n");
        let error = llvm_parse::parse_module(&source).unwrap_err();
        assert_eq!(error.line, 2);
        assert_eq!(error.message, format!("operand %{name} has the wrong type"));
        let earlier = llvm_parse::parse_module(format!("{source}invalid!")).unwrap_err();
        assert_eq!(earlier.line, 4);
    }
    let error = llvm_parse::parse_module("define i32 @f() { ret i32 %4294967295 }").unwrap_err();
    assert_eq!(error.message, "unknown value %4294967295");
}
