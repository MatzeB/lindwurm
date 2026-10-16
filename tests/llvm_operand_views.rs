use llparse::llvm_ir::{BranchOperands, IrError, Module, Opcode, OperandId, Type, ValueId};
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
fn branch_switch_and_phi_views_refer_to_live_editable_slots() {
    let source = r#"
define i32 @f(i1 %c, i8 %tag, i32 %x, i32 %y) {
entry:
  br i1 %c, label %dispatch, label %other
dispatch:
  switch i8 %tag, label %join [ i8 0, label %join i8 1, label %other ]
other:
  br label %join
join:
  %p = phi i32 [ %x, %dispatch ], [ %x, %dispatch ], [ %y, %other ]
  ret i32 %p
}
"#;
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let arguments = function.arguments().to_vec();
    let [entry, dispatch, other, join] = <[_; 4]>::try_from(function.blocks()).unwrap();
    let branch = module.block(entry).unwrap().instructions()[0];
    let switch = module.block(dispatch).unwrap().instructions()[0];
    let phi = module.block(join).unwrap().instructions()[0];
    let BranchOperands::Conditional {
        condition,
        true_destination,
        false_destination,
    } = module
        .instruction(branch)
        .unwrap()
        .branch_operands()
        .unwrap()
    else {
        panic!()
    };
    assert_eq!(value(&module, condition), arguments[0]);
    assert_eq!(
        value(&module, true_destination),
        module.block(dispatch).unwrap().value
    );
    assert_eq!(
        value(&module, false_destination),
        module.block(other).unwrap().value
    );
    let view = module
        .instruction(switch)
        .unwrap()
        .switch_operands()
        .unwrap();
    assert_eq!(value(&module, view.condition), arguments[1]);
    assert_eq!(
        value(&module, view.default_destination),
        module.block(join).unwrap().value
    );
    assert_eq!(view.cases().len(), 2);
    let last_case = view.cases().next_back().unwrap();
    assert_eq!(
        value(&module, last_case.destination),
        module.block(other).unwrap().value
    );
    let slots: Vec<_> = view.destinations().collect();
    assert_ne!(slots[0], slots[1]);
    assert_eq!(value(&module, slots[0]), value(&module, slots[1]));
    let mut incoming = module.instruction(phi).unwrap().phi_incomings().unwrap();
    // Iterators borrow the instruction's slice, not the temporary view wrapper.
    let cases = module
        .instruction(switch)
        .unwrap()
        .switch_operands()
        .unwrap()
        .cases();
    assert_eq!(cases.count(), 2);
    let destinations = module
        .instruction(branch)
        .unwrap()
        .branch_operands()
        .unwrap()
        .destinations();
    assert_eq!(destinations.count(), 2);
    assert_eq!(incoming.len(), 3);
    let last = incoming.next_back().unwrap();
    assert_eq!(value(&module, last.value), arguments[3]);
    assert_eq!(
        value(&module, last.predecessor),
        module.block(other).unwrap().value
    );
    assert_eq!(incoming.clone().count(), 2);
    drop(incoming);
    module.set_operand(last.value, arguments[2]).unwrap();
    assert!(stable(&module).contains("[ %x, %other ]"));
    module.remove_switch_case(switch, 0).unwrap();
    assert_eq!(
        module
            .instruction(switch)
            .unwrap()
            .switch_operands()
            .unwrap()
            .cases()
            .next(),
        Some(last_case)
    );
    assert_eq!(
        module
            .instruction(phi)
            .unwrap()
            .phi_incomings()
            .unwrap()
            .len(),
        2
    );
    stable(&module);
    let unconditional = module
        .instruction(module.block(other).unwrap().instructions()[0])
        .unwrap();
    let BranchOperands::Unconditional { destination } = unconditional.branch_operands().unwrap()
    else {
        panic!()
    };
    assert_eq!(
        unconditional
            .branch_operands()
            .unwrap()
            .destinations()
            .collect::<Vec<_>>(),
        vec![destination]
    );
    assert!(unconditional.switch_operands().is_none());
    assert!(unconditional.phi_incomings().is_none());
    assert!(unconditional.gep_operands().is_none());
    assert!(unconditional.call_operands().is_none());
}

#[test]
fn gep_indices_are_ordered_slots_and_changes_are_visible_to_the_printer() {
    let source = "define ptr @f(ptr %base, i64 %index) {\nentry:\n  %g = getelementptr [4 x i32], ptr %base, i64 0, i64 %index\n  ret ptr %g\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let base = function.arguments()[0];
    let index = function.arguments()[1];
    let gep = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let view = module.instruction(gep).unwrap().gep_operands().unwrap();
    assert_eq!(value(&module, view.base), base);
    assert_eq!(view.indices.len(), 2);
    assert_eq!(value(&module, view.indices[1]), index);
    let index_slot = view.indices[1];
    let three = module.add_literal_constant(Type::Integer(64), "3").unwrap();
    module.set_operand(index_slot, three).unwrap();
    assert!(module.value(index).unwrap().uses().is_empty());
    assert_eq!(module.value(three).unwrap().uses(), &[index_slot]);
    assert!(stable(&module).contains("getelementptr [4 x i32], ptr %base, i64 0, i64 3"));
}

const CALLS: &str = r#"
declare i32 @callee(i32)
declare i32 @personality(...)
define i32 @f(i32 %x, ptr %fp) personality ptr @personality {
entry:
  %a = call i32 %fp(i32 %x) [ "deopt"(i32 %x), "empty"() ]
  %b = invoke i32 @callee(i32 %a) [ "deopt"(i32 %x) ]
          to label %normal unwind label %exception
normal:
  ret i32 %b
exception:
  %pad = landingpad { ptr, i32 } cleanup
  resume { ptr, i32 } %pad
}
define i32 @g(i32 %x) {
entry:
  %r = callbr i32 asm "", "=r,r,!i"(i32 %x) [ "deopt"(i32 %x) ]
          to label %normal [label %indirect]
normal:
  ret i32 %r
indirect:
  ret i32 0
}
"#;

#[test]
fn call_views_separate_arguments_bundles_and_cfg_destinations() {
    let mut module = llvm_parse::parse(CALLS).unwrap();
    let (_, function) = module.functions().nth(2).unwrap();
    let x = function.arguments()[0];
    let fp = function.arguments()[1];
    let entry = function.blocks()[0];
    let normal = module.block(function.blocks()[1]).unwrap().value;
    let exception = module.block(function.blocks()[2]).unwrap().value;
    let call = module.block(entry).unwrap().instructions()[0];
    let invoke = module.block(entry).unwrap().instructions()[1];
    let instruction = module.instruction(call).unwrap();
    let view = instruction.call_operands().unwrap();
    assert_eq!(value(&module, view.callee), fp);
    assert_eq!(view.arguments.len(), 1);
    assert_eq!(value(&module, view.arguments[0]), x);
    assert_eq!(value(&module, view.bundle_inputs[0]), x);
    assert_ne!(view.arguments[0], view.bundle_inputs[0]);
    assert_eq!(instruction.bundle_inputs(0).unwrap(), view.bundle_inputs);
    assert!(instruction.bundle_inputs(1).unwrap().is_empty());
    assert!(view.destinations.is_empty());
    assert!(instruction.call_destinations().is_none());
    let argument = view.arguments[0];
    let view = module.instruction(invoke).unwrap().call_operands().unwrap();
    assert_eq!(view.arguments.len(), 1);
    assert_eq!(value(&module, view.bundle_inputs[0]), x);
    assert_eq!(
        view.destinations
            .iter()
            .map(|&slot| value(&module, slot))
            .collect::<Vec<_>>(),
        vec![normal, exception]
    );
    assert_eq!(module.successors(entry).unwrap().len(), 2);
    let (_, function) = module.functions().nth(3).unwrap();
    let entry = function.blocks()[0];
    let callbr = module.block(entry).unwrap().instructions()[0];
    let view = module.instruction(callbr).unwrap().call_operands().unwrap();
    assert_eq!(view.arguments.len(), 1);
    assert_eq!(view.bundle_inputs.len(), 1);
    assert_eq!(view.destinations.len(), 2);
    assert_eq!(
        module
            .instruction(callbr)
            .unwrap()
            .call_destinations()
            .unwrap(),
        view.destinations
    );
    assert_eq!(
        view.destinations
            .iter()
            .map(|&slot| value(&module, slot))
            .collect::<Vec<_>>(),
        function.blocks()[1..]
            .iter()
            .map(|&b| module.block(b).unwrap().value)
            .collect::<Vec<_>>()
    );
    let seven = module.add_literal_constant(Type::Integer(32), "7").unwrap();
    module.set_operand(argument, seven).unwrap();
    let output = stable(&module);
    assert!(output.contains("call i32 %fp(i32 7) [ \"deopt\"(i32 %x), \"empty\"() ]"));
}

#[test]
fn views_support_staged_construction_without_resolving_unfilled_slots() {
    let parsed = llvm_parse::parse(CALLS).unwrap();
    let (_, function) = parsed.functions().nth(2).unwrap();
    let parsed_call = parsed.block(function.blocks()[0]).unwrap().instructions()[0];
    let properties = parsed
        .instruction(parsed_call)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    let mut module = Module::new();
    let function = module.add_function("staged");
    let block = module.append_block(function, None).unwrap();
    let branch = module
        .append_instruction(block, Opcode::Br, None, 3)
        .unwrap();
    let switch = module
        .append_instruction(block, Opcode::Switch, None, 2)
        .unwrap();
    let phi = module
        .append_instruction(block, Opcode::Phi, Some((Type::Integer(32), None)), 0)
        .unwrap();
    let gep = module
        .append_instruction(
            block,
            Opcode::GetElementPtr,
            Some((Type::Pointer { address_space: 0 }, None)),
            1,
        )
        .unwrap();
    let call = module
        .append_instruction(block, Opcode::Call, Some((Type::Integer(32), None)), 3)
        .unwrap();
    assert!(
        module
            .instruction(branch)
            .unwrap()
            .branch_operands()
            .is_some()
    );
    assert_eq!(
        module
            .instruction(switch)
            .unwrap()
            .switch_operands()
            .unwrap()
            .cases()
            .len(),
        0
    );
    assert_eq!(
        module
            .instruction(phi)
            .unwrap()
            .phi_incomings()
            .unwrap()
            .len(),
        0
    );
    assert!(
        module
            .instruction(gep)
            .unwrap()
            .gep_operands()
            .unwrap()
            .indices
            .is_empty()
    );
    assert!(module.instruction(call).unwrap().call_operands().is_none());
    module.set_call_properties(call, properties).unwrap();
    let view = module.instruction(call).unwrap().call_operands().unwrap();
    assert_eq!(module.operand(view.callee).unwrap().value, None);
    assert_eq!(view.arguments.len(), 1);
    assert_eq!(view.bundle_inputs.len(), 1);
    assert!(
        module
            .instruction(call)
            .unwrap()
            .branch_operands()
            .is_none()
    );
    assert_eq!(module.verify(), Err(IrError::BrokenLink));
}
