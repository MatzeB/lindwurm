// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    Attribute, AttributeKind, CallProperties, FunctionId, InstructionId, IrError,
    MemoryAccess as Access, MemoryEffects as Effects, MemoryLocation as Location, Module, Opcode,
};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/memory_queries.ll");

fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}

fn instructions(module: &Module, name: &str) -> Vec<InstructionId> {
    module
        .function(function(module, name))
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&block| module.block(block).unwrap().instructions().iter().copied())
        .collect()
}

#[test]
fn access_and_location_algebra_preserve_default_and_last_override_semantics() {
    for a in [Access::None, Access::Read, Access::Write, Access::ReadWrite] {
        for b in [Access::None, Access::Read, Access::Write, Access::ReadWrite] {
            assert_eq!(a.union(b).may_read(), a.may_read() || b.may_read());
            assert_eq!(a.union(b).may_write(), a.may_write() || b.may_write());
            assert_eq!(a.intersection(b).may_read(), a.may_read() && b.may_read());
            assert_eq!(
                a.intersection(b).may_write(),
                a.may_write() && b.may_write()
            );
        }
    }
    let a = Effects {
        default: Access::Read,
        locations: vec![
            (Location::Argument, Access::ReadWrite),
            (Location::Argument, Access::None),
            (Location::Target1, Access::Write),
        ],
    };
    let b = Effects {
        default: Access::Write,
        locations: vec![
            (Location::Argument, Access::Read),
            (Location::Target0, Access::None),
        ],
    };
    assert_eq!(a.access(Location::Argument), Access::None);
    let both = a.intersection(&b);
    assert_eq!(both.default, Access::None);
    assert_eq!(both.access(Location::Target1), Access::Write);
    assert_eq!(both.overall_access(), Access::Write);
    let either = a.union(&b);
    assert_eq!(either.default, Access::ReadWrite);
    assert_eq!(either.access(Location::Argument), Access::Read);
    assert_eq!(either.access(Location::Target0), Access::Read);
    assert_eq!(either.access(Location::Errno), Access::ReadWrite);
    assert_eq!(either.overall_access(), Access::ReadWrite);
    assert!(either.locations.len() <= Location::ALL.len());
    let overrides = Effects {
        default: Access::Read,
        locations: Location::ALL
            .into_iter()
            .map(|location| (location, Access::None))
            .collect(),
    };
    assert_eq!(overrides.overall_access(), Access::Read); // unclassified memory
    assert_eq!(
        Effects::unknown().intersection(&a),
        a.intersection(&Effects::unknown())
    );
    assert_eq!(Effects::none().overall_access(), Access::None);
}

#[test]
fn calls_combine_direct_callee_groups_callsite_and_bundle_effects() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let reader = module
        .function_memory_effects(function(&module, "read"))
        .unwrap();
    assert_eq!(reader.default, Access::None);
    assert_eq!(reader.access(Location::Argument), Access::Read);
    assert_eq!(reader.access(Location::Inaccessible), Access::None);
    assert_eq!(
        module
            .function_memory_effects(function(&module, "parameter_only"))
            .unwrap()
            .overall_access(),
        Access::ReadWrite
    );
    let calls = instructions(&module, "calls");
    assert_eq!(calls.len(), 15);
    for (&call, expected) in calls.iter().zip([
        Access::None,
        Access::Read,
        Access::Write,
        Access::ReadWrite,
        Access::None,
        Access::Read,
        Access::ReadWrite,
        Access::Read,
        Access::ReadWrite,
        Access::None,
        Access::None,
        Access::Write, // llvm.assume writes inaccessible memory, not bundle pointer memory.
        Access::None,
        Access::Write,
    ]) {
        assert_eq!(
            module.call_memory_effects(call).unwrap().overall_access(),
            expected
        );
        assert_eq!(module.instruction_memory_access(call).unwrap(), expected);
    }
    let assume = module.call_memory_effects(calls[11]).unwrap();
    assert_eq!(assume.access(Location::Argument), Access::None);
    assert_eq!(assume.access(Location::Inaccessible), Access::Write);
    assert_eq!(
        module.call_memory_effects(*calls.last().unwrap()),
        Err(IrError::InvalidCall)
    );
    let text = llvm_print::print_module(&module).unwrap();
    let reparsed = llvm_parse::parse_module(&text).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), text);
    let accesses = |module: &Module| {
        instructions(module, "calls")
            .into_iter()
            .map(|id| module.instruction_memory_access(id).unwrap())
            .collect::<Vec<_>>()
    };
    assert_eq!(accesses(&module), accesses(&reparsed));
}

#[test]
fn ordered_and_volatile_memory_include_dependencies_beyond_nominal_direction() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let actual: Vec<_> = instructions(&module, "operations")
        .into_iter()
        .map(|id| module.instruction_memory_access(id).unwrap())
        .collect();
    assert_eq!(
        actual,
        [
            Access::Read,
            Access::Read,
            Access::ReadWrite,
            Access::ReadWrite,
            Access::Write,
            Access::Write,
            Access::ReadWrite,
            Access::ReadWrite,
            Access::ReadWrite,
            Access::ReadWrite,
            Access::ReadWrite,
            Access::ReadWrite,
            Access::None,
            Access::None
        ]
    );
}

#[test]
fn queries_follow_live_attribute_and_callee_edits_without_caches() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let calls = instructions(&module, "calls");
    let pure = function(&module, "pure");
    module
        .set_function_attributes(pure, vec![Attribute::Flag(AttributeKind::ReadOnly)])
        .unwrap();
    assert_eq!(
        module
            .call_memory_effects(calls[0])
            .unwrap()
            .overall_access(),
        Access::Read
    );
    let write = module.function(function(&module, "write")).unwrap().value;
    let callee = module
        .instruction(calls[0])
        .unwrap()
        .call_operands()
        .unwrap()
        .callee;
    module.set_operand(callee, write).unwrap();
    assert_eq!(
        module
            .call_memory_effects(calls[0])
            .unwrap()
            .overall_access(),
        Access::Write
    );
    let mut properties = module
        .instruction(calls[0])
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    properties.attributes = vec![Attribute::Memory(Effects::read_only())];
    module.set_call_properties(calls[0], properties).unwrap();
    assert_eq!(
        module
            .call_memory_effects(calls[0])
            .unwrap()
            .overall_access(),
        Access::None
    );
    module.verify().unwrap();
    let group = module.attribute_group_reference(99);
    module.add_function_attribute_group(pure, group).unwrap();
    assert_eq!(
        module.function_memory_effects(pure),
        Err(IrError::InvalidAttribute)
    );
    module
        .define_attribute_group(99, vec![Attribute::Flag(AttributeKind::ArgMemOnly)])
        .unwrap();
    let effects = module.function_memory_effects(pure).unwrap();
    assert_eq!(effects.default, Access::None);
    assert_eq!(effects.access(Location::Argument), Access::Read);
}

#[cfg(debug_assertions)]
#[test]
fn incomplete_instructions_and_foreign_handles_report_errors() {
    let mut module = Module::new();
    let f = module.add_function("staged");
    let block = module.append_block(f, None).unwrap();
    let call = module
        .append_instruction(block, Opcode::Call, None, 1)
        .unwrap();
    assert_eq!(module.call_memory_effects(call), Err(IrError::InvalidCall));
    let load = module
        .append_instruction(block, Opcode::Load, Some((TypeRef::I32, None)), 1)
        .unwrap();
    // The direction is known before a load's pointer operand is filled.
    assert_eq!(module.instruction_memory_access(load), Ok(Access::Read));
    module
        .set_call_properties(call, CallProperties::new(TypeRef::VOID, vec![]))
        .unwrap();
    assert_eq!(module.call_memory_effects(call), Err(IrError::BrokenLink));
    let other = llvm_parse::parse_module(SOURCE).unwrap();
    assert_eq!(
        other.function_memory_effects(f),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        other.instruction_memory_access(call),
        Err(IrError::ForeignHandle)
    );
}

#[test]
fn location_restrictions_cover_legacy_forms_and_modern_target_locations() {
    let module = llvm_parse::parse_module("declare void @a() readonly inaccessiblememonly\ndeclare void @b() writeonly inaccessiblemem_or_argmemonly\ndeclare void @c() readnone\ndeclare void @d() memory(errnomem: write, target_mem0: read, target_mem1: readwrite)\n").unwrap();
    let a = module
        .function_memory_effects(function(&module, "a"))
        .unwrap();
    assert_eq!(a.access(Location::Argument), Access::None);
    assert_eq!(a.access(Location::Inaccessible), Access::Read);
    let b = module
        .function_memory_effects(function(&module, "b"))
        .unwrap();
    assert_eq!(b.access(Location::Argument), Access::Write);
    assert_eq!(b.access(Location::Inaccessible), Access::Write);
    assert_eq!(b.access(Location::Errno), Access::None);
    assert_eq!(
        module
            .function_memory_effects(function(&module, "c"))
            .unwrap()
            .overall_access(),
        Access::None
    );
    let d = module
        .function_memory_effects(function(&module, "d"))
        .unwrap();
    assert_eq!(d.default, Access::None);
    assert_eq!(d.access(Location::Errno), Access::Write);
    assert_eq!(d.access(Location::Target0), Access::Read);
    assert_eq!(d.access(Location::Target1), Access::ReadWrite);
}

#[test]
fn exceptional_calls_inline_assembly_and_funclet_operations_have_memory_queries() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_funclets.ll")).unwrap();
    let callee = function(&module, "callee");
    module
        .set_function_attributes(callee, vec![Attribute::Memory(Effects::none())])
        .unwrap();
    for id in instructions(&module, "funclets") {
        let expected = match module.instruction(id).unwrap().opcode {
            Opcode::Invoke => Access::None,
            Opcode::Call => Access::Read, // funclet bundle broadens callee
            Opcode::CatchPad | Opcode::CatchRet => Access::ReadWrite,
            _ => Access::None,
        };
        assert_eq!(module.instruction_memory_access(id).unwrap(), expected);
    }
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_call_terminators.ll"))
            .unwrap();
    let callbr = instructions(&module, "callbr_result")[0];
    assert_eq!(
        module.instruction_memory_access(callbr).unwrap(),
        Access::ReadWrite
    );
    let mut properties = module
        .instruction(callbr)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    properties
        .attributes
        .push(Attribute::Memory(Effects::none()));
    module.set_call_properties(callbr, properties).unwrap();
    assert_eq!(
        module.instruction_memory_access(callbr).unwrap(),
        Access::None
    );
    assert!(!module.instruction(callbr).unwrap().is_removable_if_unused());
    module.verify().unwrap();
}
