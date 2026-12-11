// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{BlockId, InstructionData, IrError, Module, Opcode, Type};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/block_order.ll");
fn blocks(module: &Module) -> Vec<BlockId> {
    module.functions().next().unwrap().1.blocks().to_vec()
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let printed = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    printed
}

#[test]
fn layout_moves_preserve_links_phis_names_and_blockaddress_identity() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let (f, data) = module.functions().next().unwrap();
    let order = data.use_list_orders()[0];
    let x = data.arguments()[1];
    let original = blocks(&module);
    let values: Vec<_> = original
        .iter()
        .map(|&id| module.block(id).unwrap().value)
        .collect();
    let uses: Vec<_> = values
        .iter()
        .map(|&id| module.value_uses(id).unwrap())
        .collect();
    let instruction_lists: Vec<_> = original
        .iter()
        .map(|&id| module.block(id).unwrap().instructions().to_vec())
        .collect();
    let phi = instruction_lists[3][0];
    let phi_slots = module.instruction(phi).unwrap().operands().to_vec();
    let before = stable(&module);
    module.set_block_order(f, &original).unwrap();
    module.move_block_before(original[2], original[2]).unwrap();
    module.move_block_to_end(original[4]).unwrap();
    assert!(module.use_list_order_is_active(order).unwrap());
    assert_eq!(stable(&module), before);
    module.move_block_before(original[2], original[1]).unwrap();
    assert_eq!(
        blocks(&module),
        [
            original[0],
            original[2],
            original[1],
            original[3],
            original[4]
        ]
    );
    assert_eq!(
        module
            .control_flow_graph(f)
            .unwrap()
            .predecessors(original[3])
            .unwrap(),
        [original[2], original[1]]
    );
    module.move_block_to_end(original[1]).unwrap();
    for ((&id, expected), (&value, old_uses)) in original
        .iter()
        .zip(&instruction_lists)
        .zip(values.iter().zip(&uses))
    {
        assert_eq!(module.block(id).unwrap().instructions(), expected);
        assert_eq!(module.value_uses(value).unwrap(), *old_uses);
    }
    assert_eq!(module.instruction(phi).unwrap().operands(), phi_slots);
    assert_eq!(module.value_uses(x).unwrap().len(), 2);
    assert!(!module.use_list_order_is_active(order).unwrap());
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn invalid_permutations_and_handles_leave_layout_and_hints_unchanged() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let (f, data) = module.functions().next().unwrap();
    let hint = data.use_list_orders()[0];
    let original = blocks(&module);
    let before = stable(&module);
    assert_eq!(
        module.set_block_order(f, &original[..4]),
        Err(IrError::InvalidBlockOrder)
    );
    let mut duplicate = original.clone();
    duplicate[2] = duplicate[1];
    assert_eq!(
        module.set_block_order(f, &duplicate),
        Err(IrError::InvalidBlockOrder)
    );
    let other = llvm_parse::parse_module(SOURCE).unwrap();
    assert_eq!(
        module.set_block_order(f, &blocks(&other)),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(stable(&module), before);
    assert!(module.use_list_order_is_active(hint).unwrap());
    let g = module.add_function("g");
    let gentry = module.append_block(g, None).unwrap();
    module
        .append_instruction_with_operands(gentry, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    assert_eq!(
        module.move_block_before(original[1], gentry),
        Err(IrError::CrossFunction)
    );
    let mut wrong = original.clone();
    wrong[2] = gentry;
    assert_eq!(
        module.set_block_order(f, &wrong),
        Err(IrError::CrossFunction)
    );
    let erased = module.append_block(f, None).unwrap();
    module.erase_block(erased).unwrap();
    assert_eq!(
        module.move_block_to_end(erased),
        Err(IrError::InvalidHandle)
    );
    assert_eq!(blocks(&module), original);
    stable(&module);
}

#[test]
fn entry_changes_reject_incoming_edges_and_live_addresses_but_allow_new_prologues() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let (f, data) = module.functions().next().unwrap();
    let hint = data.use_list_orders()[0];
    let original = blocks(&module);
    let before = stable(&module);
    assert_eq!(
        module.move_block_before(original[1], original[0]),
        Err(IrError::InvalidEntryBlock)
    );
    assert_eq!(
        module.move_block_before(original[4], original[0]),
        Err(IrError::InvalidBlockAddress)
    );
    assert_eq!(stable(&module), before);
    assert!(module.use_list_order_is_active(hint).unwrap());
    let prologue = module.append_block(f, Some("prologue".into())).unwrap();
    let target = module.block(original[0]).unwrap().value;
    module
        .append_instruction_with_operands(
            prologue,
            Opcode::Br,
            None,
            InstructionData::Plain,
            &[target],
        )
        .unwrap();
    module.move_block_before(prologue, original[0]).unwrap();
    assert_eq!(
        module.control_flow_graph(f).unwrap().entry(),
        Some(prologue)
    );
    assert_eq!(module.successors(prologue).unwrap(), [original[0]]);
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn constant_use_query_follows_users_and_ignores_dead_chains_and_metadata() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let f = module.functions().next().unwrap().0;
    let entry = blocks(&module)[0];
    let address = module.add_block_address_constant(f, entry).unwrap();
    let mut tip = address;
    for _ in 0..256 {
        tip = module
            .add_cast_constant(Type::Pointer { address_space: 0 }, Opcode::BitCast, tip)
            .unwrap();
    }
    let ty = Type::Array {
        count: 2,
        element: TypeRef::PTR,
    };
    let array = module
        .add_aggregate_constant(ty.clone(), vec![tip, tip])
        .unwrap();
    module.add_value_as_metadata(array).unwrap();
    assert!(!module.value(address).unwrap().uses().is_empty());
    assert!(!module.constant_is_used(address).unwrap());
    stable(&module); // a dead entry-block address is allowed
    let global = module
        .add_global_definition("published", ty.clone(), true)
        .unwrap();
    let initializer = module.global(global).unwrap().initializer.unwrap();
    module.set_operand(initializer, array).unwrap();
    assert!(module.constant_is_used(address).unwrap());
    assert_eq!(module.verify(), Err(IrError::InvalidBlockAddress));
    let zero = module
        .add_constant_value(ty, llparse::llvm_ir::Constant::ZeroInitializer)
        .unwrap();
    module.set_operand(initializer, zero).unwrap();
    assert!(!module.constant_is_used(address).unwrap());
    stable(&module);
    assert!(
        module
            .constant_is_used(module.function(f).unwrap().value)
            .unwrap()
    );
    assert_eq!(
        module.constant_is_used(module.function(f).unwrap().arguments()[0]),
        Err(IrError::InvalidConstant)
    );
    let other = llvm_parse::parse_module(SOURCE).unwrap();
    let foreign = other.globals().next().unwrap().1.value;
    assert_eq!(
        module.constant_is_used(foreign),
        Err(IrError::ForeignHandle)
    );
}

#[test]
fn verifier_and_reordering_reject_eh_entry_pads_and_live_entry_addresses() {
    let source = "declare i32 @personality(...)\ndefine void @eh() personality ptr @personality {\nentry:\n ret void\npad:\n %exception = landingpad { ptr, i32 } cleanup\n resume { ptr, i32 } %exception\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (_, function) = module.functions().nth(1).unwrap();
    let [entry, pad] = <[_; 2]>::try_from(function.blocks()).unwrap();
    let before = stable(&module);
    assert_eq!(
        module.move_block_before(pad, entry),
        Err(IrError::InvalidException)
    );
    assert_eq!(stable(&module), before);
    let invalid = source.replace("entry:\n ret void\npad:", "entry:");
    let invalid = llvm_parse::parse_module_unverified(&invalid).unwrap();
    assert_eq!(invalid.verify(), Err(IrError::InvalidException));
    let invalid = SOURCE.replace("blockaddress(@f, %side)", "blockaddress(@f, %entry)");
    let invalid = llvm_parse::parse_module_unverified(&invalid).unwrap();
    assert_eq!(invalid.verify(), Err(IrError::InvalidBlockAddress));
}

#[test]
fn staged_layouts_and_unnamed_block_references_keep_their_graph_identity() {
    let mut module = Module::new();
    let f = module.add_function("staged");
    let entry = module.append_block(f, None).unwrap();
    let a = module.append_block(f, None).unwrap();
    let b = module.append_block(f, None).unwrap();
    module.set_block_order(f, &[entry, b, a]).unwrap();
    assert_eq!(
        module.set_block_order(f, &[a, entry, b]),
        Err(IrError::BrokenLink)
    );
    assert_eq!(module.function(f).unwrap().blocks(), &[entry, b, a]);
    for block in [entry, a, b] {
        module
            .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
            .unwrap();
    }
    stable(&module);
    let mut module = llvm_parse::parse_module("@address = global ptr blockaddress(@f, %2)\ndeclare void @d()\ndefine void @f() {\n br label %1\n1:\n ret void\n2:\n ret void\n}\n").unwrap();
    let declaration = module.functions().next().unwrap().0;
    module.set_block_order(declaration, &[]).unwrap();
    let (_, function) = module.functions().nth(1).unwrap();
    let ids = function.blocks().to_vec();
    let address = module
        .operand(module.globals().next().unwrap().1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    let uses = module.value_uses(address).unwrap();
    module.move_block_before(ids[2], ids[1]).unwrap();
    assert_eq!(module.value_uses(address).unwrap(), uses);
    let printed = stable(&module);
    assert!(printed.contains("blockaddress(@f, %1)"));
    assert!(printed.contains("br label %2"));
}
