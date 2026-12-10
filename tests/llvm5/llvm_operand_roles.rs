use llparse::hash::HashSet;
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    CatchSwitchProperties, InstructionOperands as Roles, IrError, Module, Opcode, OperandId, Type,
    ValueId,
};
use llparse::{llvm_parse, llvm_print};

fn value(module: &Module, slot: OperandId) -> ValueId {
    module.operand(slot).unwrap().value.unwrap()
}

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&text).unwrap()).unwrap(),
        text
    );
    text
}

#[test]
fn role_views_support_native_edits_without_operand_offsets() {
    let mut module =
        llvm_parse::parse(include_str!("../fixtures/value_graph_operand_roles.ll")).unwrap();
    let function = module.functions().next().unwrap().1;
    let arguments = function.arguments().to_vec();
    let instructions = module
        .block(function.blocks()[0])
        .unwrap()
        .instructions()
        .to_vec();
    let [p, q, a, b, c, v] = <[_; 6]>::try_from(arguments).unwrap();
    let mut store_address = None;
    let mut atomic_expected = None;
    let mut binary_lhs = None;
    for &id in &instructions {
        match module.instruction(id).unwrap().operand_roles().unwrap() {
            Roles::Binary { lhs, rhs } => {
                assert_eq!(value(&module, lhs), a);
                assert_eq!(value(&module, rhs), b);
                binary_lhs = Some(lhs);
                module.set_operand(lhs, b).unwrap();
            }
            Roles::Select {
                condition,
                true_value,
                false_value,
            } => {
                assert_eq!(value(&module, condition), c);
                assert_eq!(value(&module, true_value), a);
                assert_eq!(value(&module, false_value), b);
                module
                    .set_operands(&[(true_value, b), (false_value, a)])
                    .unwrap();
            }
            Roles::Alloca { count: Some(count) } => {
                assert_eq!(value(&module, count), a);
                module.set_operand(count, b).unwrap();
            }
            Roles::Load { address } => {
                assert_eq!(value(&module, address), p);
                module.set_operand(address, q).unwrap();
            }
            Roles::Store {
                value: stored,
                address,
            } => {
                assert_eq!(value(&module, stored), a);
                assert_eq!(value(&module, address), p);
                store_address = Some(address);
                module.set_operands(&[(stored, b), (address, q)]).unwrap();
            }
            Roles::AtomicRmw {
                address,
                value: input,
            } => {
                assert_eq!(value(&module, address), p);
                assert_eq!(value(&module, input), b);
                module.set_operand(input, a).unwrap();
            }
            Roles::CmpXchg {
                address,
                expected,
                replacement,
            } => {
                assert_eq!(value(&module, address), p);
                assert_eq!(value(&module, expected), a);
                assert_eq!(value(&module, replacement), b);
                atomic_expected = Some(expected);
                module
                    .set_operands(&[(expected, b), (replacement, a)])
                    .unwrap();
            }
            Roles::InsertValue { aggregate, element } => {
                assert_ne!(value(&module, aggregate), a);
                assert_eq!(value(&module, element), a);
                module.set_operand(element, b).unwrap();
            }
            Roles::ExtractValue { aggregate } => {
                assert_eq!(
                    value(&module, aggregate),
                    module.instruction(instructions[7]).unwrap().result.unwrap()
                );
            }
            Roles::ExtractElement { vector, index } => {
                assert_eq!(value(&module, vector), v);
                let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
                module.set_operand(index, zero).unwrap();
            }
            Roles::InsertElement {
                vector, element, ..
            } => {
                assert_eq!(value(&module, vector), v);
                assert_eq!(value(&module, element), a);
            }
            Roles::ShuffleVector {
                first,
                second,
                mask,
            } => {
                assert_eq!(value(&module, first), v);
                assert_eq!(value(&module, second), v);
                assert_ne!(first, second);
                assert_ne!(value(&module, mask), v);
            }
            Roles::Unary { input } => assert!(module.operand(input).unwrap().value.is_some()),
            Roles::Return {
                value: Some(result),
            } => assert_eq!(
                value(&module, result),
                module.instruction(instructions[8]).unwrap().result.unwrap()
            ),
            role => panic!("unexpected role {role:?}"),
        }
    }
    let address = store_address.unwrap();
    let expected = atomic_expected.unwrap();
    let lhs = binary_lhs.unwrap();
    assert_eq!(value(&module, expected), b);
    assert!(module.value(b).unwrap().uses().contains(&expected));
    assert!(!module.value(a).unwrap().uses().contains(&expected));
    let before = stable(&module);
    assert_eq!(module.set_operand(address, a), Err(IrError::TypeMismatch));
    assert_eq!(stable(&module), before);
    for number in 100..600 {
        module
            .add_integer_constant(Type::Integer(32), number)
            .unwrap();
    }
    assert_eq!(value(&module, address), q);
    assert_eq!(value(&module, expected), b);
    assert_eq!(value(&module, lhs), b);
    assert_eq!(stable(&module), before);
}

#[test]
fn unified_view_covers_all_supported_instruction_families() {
    let sources = [
        include_str!("../fixtures/value_graph_operand_roles.ll"),
        include_str!("../fixtures/value_graph_loop.ll"),
        include_str!("../fixtures/value_graph_switch.ll"),
        include_str!("../fixtures/value_graph_indirectbr.ll"),
        include_str!("../fixtures/value_graph_gep.ll"),
        include_str!("../fixtures/value_graph_call_terminators.ll"),
        include_str!("../fixtures/value_graph_landingpad.ll"),
        include_str!("../fixtures/value_graph_funclets.ll"),
        include_str!("../fixtures/value_graph_atomics.ll"),
        "define i32 @va(ptr %list) {\nentry:\n  %r = va_arg ptr %list, i32\n  ret i32 %r\n}\ndefine void @dead() {\nentry:\n  unreachable\n}\n",
    ];
    let modules: Vec<_> = sources
        .into_iter()
        .map(|source| llvm_parse::parse(source).unwrap())
        .collect();
    let mut seen = HashSet::default();
    for module in &modules {
        for (_, function) in module.functions() {
            for &block in function.blocks() {
                for &id in module.block(block).unwrap().instructions() {
                    let instruction = module.instruction(id).unwrap();
                    let roles = instruction
                        .operand_roles()
                        .unwrap_or_else(|| panic!("missing roles for {:?}", instruction.opcode));
                    seen.insert(std::mem::discriminant(&roles));
                    if let Roles::Phi(phi) = roles {
                        assert_eq!(
                            phi.incomings().collect::<Vec<_>>(),
                            instruction.phi_incomings().unwrap().collect::<Vec<_>>()
                        );
                    }
                    if let Roles::CatchSwitch {
                        parent,
                        handlers,
                        unwind_destination,
                    } = roles
                    {
                        assert_eq!(handlers, instruction.catch_switch_handlers().unwrap());
                        assert!(!handlers.is_empty());
                        assert_eq!(
                            module.value(value(module, parent)).unwrap().ty,
                            TypeRef::TOKEN
                        );
                        assert!(unwind_destination.is_some());
                    }
                }
            }
        }
        stable(module);
    }
    assert_eq!(
        seen.len(),
        30,
        "every InstructionOperands variant needs a real instruction example"
    );
}

#[test]
fn staged_roles_keep_unfilled_slots_and_distinguish_optional_exception_destinations() {
    let mut module = Module::new();
    let function = module.add_function("staged");
    let block = module.append_block(function, None).unwrap();
    let load = module
        .append_instruction(block, Opcode::Load, Some((TypeRef::I32, None)), 1)
        .unwrap();
    let Roles::Load { address } = module.instruction(load).unwrap().operand_roles().unwrap() else {
        panic!()
    };
    assert!(module.operand(address).unwrap().value.is_none());
    let phi = module
        .append_instruction(block, Opcode::Phi, Some((TypeRef::I32, None)), 0)
        .unwrap();
    let Roles::Phi(view) = module.instruction(phi).unwrap().operand_roles().unwrap() else {
        panic!()
    };
    assert_eq!(view.incomings().len(), 0);
    let catch = module
        .append_instruction(block, Opcode::CatchSwitch, Some((TypeRef::TOKEN, None)), 2)
        .unwrap();
    assert!(module.instruction(catch).unwrap().operand_roles().is_none());
    module
        .set_catch_switch_properties(
            catch,
            CatchSwitchProperties {
                unwind_to_caller: true,
            },
        )
        .unwrap();
    let Roles::CatchSwitch {
        handlers,
        unwind_destination,
        ..
    } = module.instruction(catch).unwrap().operand_roles().unwrap()
    else {
        panic!()
    };
    assert_eq!(handlers.len(), 1);
    assert_eq!(unwind_destination, None);
    for count in [1, 2] {
        let cleanup = module
            .append_instruction(block, Opcode::CleanupRet, None, count)
            .unwrap();
        let Roles::CleanupRet {
            unwind_destination, ..
        } = module
            .instruction(cleanup)
            .unwrap()
            .operand_roles()
            .unwrap()
        else {
            panic!()
        };
        assert_eq!(unwind_destination.is_some(), count == 2);
    }
    assert_eq!(module.verify(), Err(IrError::BrokenLink));
}
