// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    Attribute, AttributeKind, CallBehavior, CallProperties, Constant, FunctionId, InstructionId,
    IrError, Module, Opcode, Type, UnwindMode,
};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/control_effects.ll");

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
fn call_promises_include_groups_and_callsite_without_assuming_alias_targets() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let ids = instructions(&module, "calls");
    assert_eq!(ids.len(), 11);
    let guaranteed = CallBehavior {
        no_unwind: true,
        will_return: true,
        no_return: false,
    };
    for (&id, expected) in ids.iter().zip([
        guaranteed,
        CallBehavior {
            no_return: true,
            ..CallBehavior::default()
        },
        guaranteed,
        guaranteed,
        CallBehavior::default(),
        CallBehavior::default(),
        guaranteed,
        CallBehavior {
            will_return: true,
            no_return: true,
            no_unwind: false,
        },
    ]) {
        assert_eq!(module.call_behavior(id).unwrap(), expected);
        assert_eq!(
            module.instruction_will_return(id).unwrap(),
            expected.will_return
        );
        for mode in [UnwindMode::CleanupOnly, UnwindMode::IncludeSearch] {
            assert_eq!(
                module.instruction_may_unwind(id, mode).unwrap(),
                !expected.no_unwind
            );
        }
    }
    assert!(!module.instruction_will_return(ids[8]).unwrap()); // volatile store
    assert!(module.instruction_will_return(ids[9]).unwrap());
    assert!(module.instruction_will_return(ids[10]).unwrap()); // ret itself
    assert_eq!(module.call_behavior(ids[10]), Err(IrError::InvalidCall));
    let printed = llvm_print::print_module(&module).unwrap();
    let reparsed = llvm_parse::parse_module(&printed).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), printed);
    assert_eq!(
        module.call_behavior(ids[0]).unwrap(),
        reparsed
            .call_behavior(instructions(&reparsed, "calls")[0])
            .unwrap()
    );
}

#[test]
fn invokes_distinguish_cleanup_search_and_handlers_that_catch_everything() {
    for (clauses, cleanup, search) in [
        ("catch ptr null", false, false),
        ("filter [0 x ptr] zeroinitializer", false, false),
        ("catch ptr @typeinfo", true, true),
        ("filter [1 x ptr] [ptr @typeinfo]", true, true),
        ("cleanup", false, true),
        ("cleanup\n      catch ptr null", false, true),
    ] {
        let module = llvm_parse::parse_module(SOURCE.replace("catch ptr null", clauses)).unwrap();
        let ids = instructions(&module, "handling");
        let invoke = ids[0];
        assert_eq!(module.instruction(invoke).unwrap().opcode, Opcode::Invoke);
        assert_eq!(
            module
                .instruction_may_unwind(invoke, UnwindMode::CleanupOnly)
                .unwrap(),
            cleanup,
            "{clauses}"
        );
        assert_eq!(
            module
                .instruction_may_unwind(invoke, UnwindMode::IncludeSearch)
                .unwrap(),
            search,
            "{clauses}"
        );
        assert!(!module.call_behavior(invoke).unwrap().no_unwind); // callee may throw
        let resume = *ids.last().unwrap();
        assert_eq!(module.instruction(resume).unwrap().opcode, Opcode::Resume);
        assert!(
            module
                .instruction_may_unwind(resume, UnwindMode::CleanupOnly)
                .unwrap()
        );
        assert!(module.instruction_will_return(resume).unwrap());
    }
    // The primary IR accepts staged/non-EH unwind destinations. They must
    // not turn into a false claim that the invoke cannot unwind.
    let module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_call_terminators.ll"))
            .unwrap();
    assert!(
        module
            .instruction_may_unwind(
                instructions(&module, "invoke_result")[0],
                UnwindMode::CleanupOnly
            )
            .unwrap()
    );
}

#[test]
fn funclet_unwind_destinations_and_cleanup_pads_follow_the_selected_phase() {
    let source = include_str!("../fixtures/value_graph_funclets.ll");
    let module = llvm_parse::parse_module(source).unwrap();
    for id in instructions(&module, "funclets") {
        let opcode = &module.instruction(id).unwrap().opcode;
        let cleanup = matches!(opcode, Opcode::Call | Opcode::CleanupRet);
        let search = cleanup || *opcode == Opcode::CleanupPad;
        assert_eq!(
            module
                .instruction_may_unwind(id, UnwindMode::CleanupOnly)
                .unwrap(),
            cleanup,
            "{opcode:?}"
        );
        assert_eq!(
            module
                .instruction_may_unwind(id, UnwindMode::IncludeSearch)
                .unwrap(),
            search,
            "{opcode:?}"
        );
    }
    let module = llvm_parse::parse_module(source.replace(
        "[label %handler] unwind label %cleanup",
        "[label %handler] unwind to caller",
    ))
    .unwrap();
    let switch = instructions(&module, "funclets")
        .into_iter()
        .find(|&id| module.instruction(id).unwrap().opcode == Opcode::CatchSwitch)
        .unwrap();
    assert!(
        module
            .instruction_may_unwind(switch, UnwindMode::CleanupOnly)
            .unwrap()
    );
    let source = source.replace("cleanupret from %clean unwind to caller", "cleanupret from %clean unwind label %outer\nouter:\n  %outerpad = cleanuppad within none []\n  cleanupret from %outerpad unwind to caller");
    let module = llvm_parse::parse_module(&source).unwrap();
    let cleanups: Vec<_> = instructions(&module, "funclets")
        .into_iter()
        .filter(|&id| module.instruction(id).unwrap().opcode == Opcode::CleanupRet)
        .collect();
    assert!(
        !module
            .instruction_may_unwind(cleanups[0], UnwindMode::CleanupOnly)
            .unwrap()
    );
    assert!(
        module
            .instruction_may_unwind(cleanups[1], UnwindMode::CleanupOnly)
            .unwrap()
    );
}

#[test]
fn native_edits_and_constant_bitcasts_update_promises_without_memory_inference() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let ids = instructions(&module, "calls");
    let local = function(&module, "local");
    let value = module.function(local).unwrap().value;
    let cast = module
        .add_cast_constant(Type::Pointer { address_space: 0 }, Opcode::BitCast, value)
        .unwrap();
    assert!(matches!(
        module.value(cast).unwrap().constant(),
        Some(Constant::Cast { .. })
    ));
    let callee = module
        .instruction(ids[5])
        .unwrap()
        .call_operands()
        .unwrap()
        .callee;
    module.set_operand(callee, cast).unwrap();
    assert!(module.call_behavior(ids[5]).unwrap().will_return);
    module
        .set_function_attributes(local, vec![Attribute::Flag(AttributeKind::NoReturn)])
        .unwrap();
    assert_eq!(
        module.call_behavior(ids[5]).unwrap(),
        CallBehavior {
            no_return: true,
            ..CallBehavior::default()
        }
    );
    assert!(!module.instruction_will_return(ids[5]).unwrap());
    module.verify().unwrap();
    let pending = module.attribute_group_reference(99);
    let mut properties = module
        .instruction(ids[0])
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    properties.attribute_groups.push(pending);
    module.set_call_properties(ids[0], properties).unwrap();
    assert_eq!(module.call_behavior(ids[0]), Err(IrError::InvalidAttribute));
    module
        .define_attribute_group(99, vec![Attribute::Flag(AttributeKind::NoUnwind)])
        .unwrap();
    assert!(module.call_behavior(ids[0]).unwrap().no_unwind);
}

#[cfg(debug_assertions)]
#[test]
fn missing_callees_unwind_destinations_and_foreign_handles_are_errors() {
    let mut module = Module::new();
    let f = module.add_function("staged");
    let entry = module.append_block(f, None).unwrap();
    let call = module
        .append_instruction(entry, Opcode::Call, None, 1)
        .unwrap();
    assert_eq!(module.call_behavior(call), Err(IrError::InvalidCall));
    module
        .set_call_properties(call, CallProperties::new(TypeRef::VOID, vec![]))
        .unwrap();
    assert_eq!(module.call_behavior(call), Err(IrError::BrokenLink));
    let invoke = module
        .append_instruction(entry, Opcode::Invoke, None, 3)
        .unwrap();
    module
        .set_call_properties(invoke, CallProperties::new(TypeRef::VOID, vec![]))
        .unwrap();
    assert_eq!(
        module.instruction_may_unwind(invoke, UnwindMode::CleanupOnly),
        Err(IrError::BrokenLink)
    );
    let other = llvm_parse::parse_module(SOURCE).unwrap();
    assert_eq!(other.call_behavior(call), Err(IrError::ForeignHandle));
    assert_eq!(
        other.instruction_will_return(call),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        other.instruction_may_unwind(call, UnwindMode::CleanupOnly),
        Err(IrError::ForeignHandle)
    );
}

#[test]
fn native_handler_edits_and_callbr_promises_are_reflected_immediately() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let ids = instructions(&module, "handling");
    let invoke = ids[0];
    let pad = ids
        .iter()
        .copied()
        .find(|&id| module.instruction(id).unwrap().opcode == Opcode::LandingPad)
        .unwrap();
    assert!(
        !module
            .instruction_may_unwind(invoke, UnwindMode::IncludeSearch)
            .unwrap()
    );
    let mut properties = module
        .instruction(pad)
        .unwrap()
        .landing_pad_properties()
        .unwrap()
        .clone();
    properties.cleanup = true;
    module
        .set_landing_pad_properties(pad, properties.clone())
        .unwrap();
    assert!(
        module
            .instruction_may_unwind(invoke, UnwindMode::IncludeSearch)
            .unwrap()
    );
    assert!(
        !module
            .instruction_may_unwind(invoke, UnwindMode::CleanupOnly)
            .unwrap()
    );
    properties.cleanup = false;
    module.set_landing_pad_properties(pad, properties).unwrap();
    let typeinfo = module.named_global(b"typeinfo").unwrap();
    let clause = module.instruction(pad).unwrap().operands()[0];
    module.set_operand(clause, typeinfo).unwrap();
    assert!(
        module
            .instruction_may_unwind(invoke, UnwindMode::CleanupOnly)
            .unwrap()
    );
    module.verify().unwrap();

    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/callbr_result_edges.ll")).unwrap();
    let callbr = instructions(&module, "f")[0];
    assert!(!module.instruction_will_return(callbr).unwrap());
    assert!(
        !module
            .instruction_may_unwind(callbr, UnwindMode::CleanupOnly)
            .unwrap()
    );
    let mut properties = module
        .instruction(callbr)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    properties.attributes = vec![Attribute::Flag(AttributeKind::WillReturn)];
    module.set_call_properties(callbr, properties).unwrap();
    assert!(module.instruction_will_return(callbr).unwrap());
    assert!(!module.instruction(callbr).unwrap().is_removable_if_unused());
    module.verify().unwrap();
}
