use llparse::hash::HashSet;
use llparse::llvm_ir::{IrError, Module, Opcode, OperandOwner, Type, ValueId};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/use_queries.ll");

fn symbol(module: &Module, name: &str) -> ValueId {
    module.named_global(name.as_bytes()).unwrap()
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
fn snapshots_distinguish_repeated_operands_from_unique_users_of_every_owner_kind() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let anchor = symbol(&module, "anchor");
    let uses = module.value_uses(anchor).unwrap();
    assert_eq!(uses.len(), 9);
    assert_eq!(
        uses.iter().map(|use_| use_.operand).collect::<Vec<_>>(),
        module.value(anchor).unwrap().uses()
    );
    for use_ in &uses {
        let operand = module.operand(use_.operand).unwrap();
        assert_eq!(use_.value, anchor);
        assert_eq!(operand.value, Some(anchor));
        assert_eq!(use_.owner, operand.owner);
        assert_eq!(use_.index, operand.index);
    }
    let users = module.value_users(anchor).unwrap();
    assert_eq!(users.len(), 8);
    assert_eq!(
        users.iter().copied().collect::<HashSet<_>>().len(),
        users.len()
    );
    // Debug records consume metadata wrappers. Immediate-user traversal must
    // preserve that layer rather than silently reporting transitive users.
    assert!(
        !users
            .iter()
            .any(|owner| matches!(owner, OperandOwner::DebugRecord(_)))
    );
    let mut all_users = users.clone();
    for &owner in &users {
        if let OperandOwner::MetadataAsValue(id) = owner {
            let wrapped = module.metadata_as_value(id).unwrap().value;
            all_users.extend(module.value_users(wrapped).unwrap());
        }
    }
    for kind in 0..8 {
        assert!(all_users.iter().any(|owner| match kind {
            0 => matches!(owner, OperandOwner::Instruction(_)),
            1 => matches!(owner, OperandOwner::Global(_)),
            2 => matches!(owner, OperandOwner::Function(_)),
            3 => matches!(owner, OperandOwner::IndirectSymbol(_)),
            4 => matches!(owner, OperandOwner::Constant(_)),
            5 => matches!(owner, OperandOwner::Metadata(_)),
            6 => matches!(owner, OperandOwner::MetadataAsValue(_)),
            7 => matches!(owner, OperandOwner::DebugRecord(_)),
            _ => unreachable!(),
        }));
    }
    let mut first = HashSet::default();
    assert_eq!(
        users,
        uses.iter()
            .filter_map(|use_| first.insert(use_.owner).then_some(use_.owner))
            .collect::<Vec<_>>()
    );
    let unused = symbol(&module, "replacement");
    assert!(module.value_uses(unused).unwrap().is_empty());
    assert!(module.value_users(unused).unwrap().is_empty());
    stable(&module);
}

#[test]
fn selective_replacement_inspects_the_unchanged_graph_and_keeps_unselected_users() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let old = symbol(&module, "anchor");
    let new = symbol(&module, "replacement");
    let snapshot = module.value_uses(old).unwrap();
    let mut visited = Vec::new();
    let changed = module.replace_uses_where(old, new, |module, use_| {
        assert_eq!(module.value(old).unwrap().uses().len(), snapshot.len());
        assert_eq!(module.operand(use_.operand).unwrap().value, Some(old));
        visited.push(use_.operand);
        matches!(use_.owner, OperandOwner::Instruction(id) if module.instruction(id).unwrap().opcode == Opcode::Call)
    }).unwrap();
    assert_eq!(changed, 2);
    assert_eq!(
        visited,
        snapshot.iter().map(|use_| use_.operand).collect::<Vec<_>>()
    );
    assert_eq!(module.value_uses(old).unwrap().len(), 7);
    assert_eq!(module.value_uses(new).unwrap().len(), 2);
    assert_eq!(module.value_users(new).unwrap().len(), 1);
    for use_ in &snapshot {
        // The record remains an old-value snapshot while its handle resolves
        // to the current operand after editing.
        assert_eq!(use_.value, old);
        let expected = if matches!(use_.owner, OperandOwner::Instruction(_)) {
            new
        } else {
            old
        };
        assert_eq!(module.operand(use_.operand).unwrap().value, Some(expected));
    }
    stable(&module);
    let remaining = module.value_uses(old).unwrap();
    assert_eq!(
        module.replace_uses_where(old, new, |_, _| true).unwrap(),
        remaining.len()
    );
    assert!(module.value_users(old).unwrap().is_empty());
    assert_eq!(module.value_uses(new).unwrap().len(), snapshot.len());
    stable(&module);
}

#[test]
fn replacement_failure_rolls_back_all_selected_owners_and_use_order() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let old = symbol(&module, "anchor");
    let global = module
        .globals()
        .find(|(_, global)| module.name_str(global.value).unwrap() == Some("offset"))
        .unwrap()
        .1;
    let new = module
        .operand(global.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    let before = stable(&module);
    let old_uses = module.value_uses(old).unwrap();
    let new_uses = module.value_uses(new).unwrap();
    // Among all selected edits, rewriting this constant's base to itself
    // creates a cycle. Other owner kinds must not be left partly rewritten.
    assert!(module.replace_uses_where(old, new, |_, _| true).is_err());
    assert_eq!(module.value_uses(old).unwrap(), old_uses);
    assert_eq!(module.value_uses(new).unwrap(), new_uses);
    assert_eq!(stable(&module), before);
}

#[cfg(debug_assertions)]
#[test]
fn noops_types_and_foreign_values_are_checked_before_the_predicate_runs() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let old = symbol(&module, "anchor");
    let new = symbol(&module, "replacement");
    assert_eq!(
        module
            .replace_uses_where(old, old, |_, _| panic!("no callback for self replacement"))
            .unwrap(),
        0
    );
    assert_eq!(
        module.replace_uses_where(old, new, |_, _| false).unwrap(),
        0
    );
    let integer = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    assert_eq!(
        module.replace_uses_where(old, integer, |_, _| panic!(
            "type mismatch precedes filtering"
        )),
        Err(IrError::TypeMismatch)
    );
    let mut other = Module::new();
    let foreign = other.add_integer_constant(Type::Integer(32), 0).unwrap();
    assert_eq!(module.value_uses(foreign), Err(IrError::ForeignHandle));
    assert_eq!(module.value_users(foreign), Err(IrError::ForeignHandle));
    assert_eq!(
        module.replace_uses_where(old, foreign, |_, _| panic!(
            "foreign value precedes filtering"
        )),
        Err(IrError::ForeignHandle)
    );
    stable(&module);
}

#[test]
fn related_selected_constant_inputs_validate_together_without_changing_other_uses() {
    let mut module = llvm_parse::parse_module("@selector = global <2 x i32> <i32 0, i32 0>\n@field = global <2 x ptr> getelementptr ({ i32, i32 }, ptr null, i64 0, <2 x i32> <i32 0, i32 0>)\n@keep = global i32 0\n").unwrap();
    let selector = module
        .globals()
        .find(|(_, global)| module.name_str(global.value).unwrap() == Some("selector"))
        .unwrap()
        .1;
    let vector = module
        .operand(selector.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    let old = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let new = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let before = stable(&module);
    let uses = module.value_uses(old).unwrap();
    // Replacing one lane would make the dependent GEP selector nonuniform.
    assert_eq!(
        module.replace_uses_where(old, new, |_, use_| use_.owner
            == OperandOwner::Constant(vector)
            && use_.index == 0),
        Err(IrError::InvalidGep)
    );
    assert_eq!(module.value_uses(old).unwrap(), uses);
    assert_eq!(stable(&module), before);
    assert_eq!(
        module
            .replace_uses_where(old, new, |_, use_| use_.owner
                == OperandOwner::Constant(vector))
            .unwrap(),
        2
    );
    assert_eq!(module.value_uses(old).unwrap().len(), 1);
    let keep = module
        .globals()
        .find(|(_, global)| module.name_str(global.value).unwrap() == Some("keep"))
        .unwrap()
        .1;
    assert_eq!(
        module.operand(keep.initializer.unwrap()).unwrap().value,
        Some(old)
    );
    assert_eq!(module.value_uses(new).unwrap().len(), 2);
    stable(&module);
}
