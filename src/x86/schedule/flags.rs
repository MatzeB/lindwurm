//! Recomputing flags cheaply for the scheduler (Python `x86/flags.py`): the hooks that restore
//! EFLAGS after a clobber, and the splitting of a memory comparison or read-modify-write
//! instruction into a load and a register operation whose flags can be repeated.

use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::mir::{Context, OperationProperties};
use crate::x86::access::{block_of, owner_of, value_of_operand as value_of};
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::combine::frame_state_of;
use crate::x86::extension_analysis::{int_property, memory_property, opcode_of, property};
use crate::x86::gen_tables::folds::{
    COMPARISON_OF_SUBTRACTION, UNFOLD_COMPARISON, UNFOLD_READ_MODIFY_WRITE, is_carry_flag_user,
};
use crate::x86::instructions::*;
use crate::x86::operands::{CondCode, PropValue};
use crate::x86::select::compare::{ZERO_SIGN, flag_producer_kind};

/// The index of the operand `name` reads, for the register operands of an instruction.
fn register_operand(opcode: Opcode, name: &str) -> Option<usize> {
    opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::ReadRegister {
                name: n, operand, ..
            } if n == name => Some(usize::from(operand)),
            _ => None,
        })
}

fn state_operand(opcode: Opcode) -> usize {
    opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::ReadState { operand } => Some(usize::from(operand)),
            _ => None,
        })
        .expect("a memory instruction reads state")
}

fn has_immediate(opcode: Opcode, name: &str) -> bool {
    opcode
        .info()
        .operands()
        .iter()
        .any(|spec| matches!(spec, OperandSpec::Immediate { name: n, .. } if *n == name))
}

/// The result of `result` register of a `FLAG_PRODUCERS` instruction its flags describe.
fn flag_producer_result(cx: &Context, operation: OperationId) -> ValueId {
    let opcode = opcode_of(cx, operation).expect("an instruction");
    let index = opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::WriteRegister {
                name: "dst",
                result,
                ..
            } => Some(usize::from(result)),
            _ => None,
        })
        .expect("a destination");
    cx.operation(operation).results()[index]
}

fn lookup2(table: &[(Opcode, Opcode)], opcode: Opcode) -> Option<Opcode> {
    table
        .iter()
        .find(|(from, _)| *from == opcode)
        .map(|&(_, to)| to)
}

/// The address of `source`'s address operand `name` as builder input, with its frame state.
fn address_input(cx: &Context, source: OperationId, name: &str) -> (Address, Option<ValueId>) {
    let address = memory_property(cx, source, name)
        .expect("an address")
        .clone();
    let operand = |n: i32| {
        (n >= 0).then(|| Input::Now(value_of(cx, cx.operation(source).operands()[n as usize])))
    };
    let frame = frame_state_of(cx, source, &address.address);
    (
        Address {
            constant: address.address.clone(),
            base: operand(address.base),
            index: operand(address.index),
            scale: address.scale,
            segment: address.segment,
        },
        frame,
    )
}

fn with_address(
    builder: MachineBuilder,
    name: &str,
    address: Address,
    frame: Option<ValueId>,
) -> MachineBuilder {
    let builder = builder.address(name, address);
    match frame {
        Some(frame) => builder.frame_state(Input::Now(frame)),
        None => builder.without_frame_state(),
    }
}

/// Split a memory CMP/TEST into a load and a repeatable register operation. Both replacements
/// start at the old instruction's position. All memory users follow the load, so later flag
/// copies never repeat a memory access or observe memory after an intervening store/call.
/// Unsupported producers are left unchanged.
///
/// An instruction updating memory, `add $1, (p)`, becomes load, register operation and store in
/// its place: the register operation's flags can be moved, copied or recomputed.
pub fn prepare_rematerialization(cx: &mut Context, flags: ValueId) -> Option<ValueId> {
    let operation = owner_of(cx, flags)?;
    let opcode = opcode_of(cx, operation)?;
    if UNFOLD_READ_MODIFY_WRITE.iter().any(|(m, ..)| *m == opcode) {
        return unfold_read_modify_write(cx, operation, flags);
    }
    let &(_, load, compare, memory_left) = UNFOLD_COMPARISON.iter().find(|(m, ..)| *m == opcode)?;
    let (load_opcode, compare_opcode) = (load, compare);
    let results = cx.operation(operation).results().to_vec();
    if results.len() != 2 || flags != results[1] {
        return None;
    }
    let block = block_of(cx, operation);
    let (address, frame) = address_input(cx, operation, if memory_left { "src1" } else { "src2" });
    let state = value_of(
        cx,
        cx.operation(operation).operands()[state_operand(opcode)],
    );
    let immediate = has_immediate(compare_opcode, "src2");
    let constant = if immediate {
        int_property(cx, operation, "src2")
    } else {
        None
    };
    let other = if immediate {
        None
    } else {
        let name = if memory_left { "src2" } else { "src1" };
        Some(value_of(
            cx,
            cx.operation(operation).operands()[register_operand(opcode, name)?],
        ))
    };

    let loaded = with_address(
        MachineBuilder::new(load_opcode, block)
            .before(operation)
            .state(Input::Now(state)),
        "src",
        address,
        frame,
    )
    .build(cx)
    .expect("a load");
    let load_state = loaded.state().expect("a state result");
    let loaded = loaded.result("dst");
    let mut builder = MachineBuilder::new(compare_opcode, block).before(operation);
    if memory_left {
        builder = builder.reg("src1", Input::Now(loaded));
        if let Some(other) = other {
            builder = builder.reg("src2", Input::Now(other));
        }
    } else {
        builder = builder
            .reg("src1", Input::Now(other?))
            .reg("src2", Input::Now(loaded));
    }
    if let Some(constant) = constant {
        builder = builder.imm("src2", constant);
    }
    let new_flags = builder
        .build(cx)
        .expect("a register comparison")
        .result("eflags");
    cx.replace_uses_with(results[0], Some(load_state));
    cx.replace_uses_with(flags, Some(new_flags));
    cx.invalidate_operation(operation);
    Some(new_flags)
}

fn unfold_read_modify_write(
    cx: &mut Context,
    operation: OperationId,
    flags: ValueId,
) -> Option<ValueId> {
    let opcode = opcode_of(cx, operation)?;
    let results = cx.operation(operation).results().to_vec();
    if results.len() != 2 || flags != results[1] {
        return None;
    }
    let &(_, load, compute, store) = UNFOLD_READ_MODIFY_WRITE
        .iter()
        .find(|(m, ..)| *m == opcode)?;
    let (load_opcode, register_opcode, store_opcode) = (load, compute, store);
    let block = block_of(cx, operation);
    let (address, frame) = address_input(cx, operation, "src1");
    let state = value_of(
        cx,
        cx.operation(operation).operands()[state_operand(opcode)],
    );

    let loaded = with_address(
        MachineBuilder::new(load_opcode, block)
            .before(operation)
            .state(Input::Now(state)),
        "src",
        address.clone(),
        frame,
    )
    .build(cx)
    .expect("a load");
    let load_state = loaded.state().expect("a state result");
    let loaded = loaded.result("dst");

    let mut builder = MachineBuilder::new(register_opcode, block)
        .before(operation)
        .reg("src1", Input::Now(loaded));
    if has_immediate(register_opcode, "src2") {
        builder = builder.imm("src2", int_property(cx, operation, "src2")?);
    } else {
        let other = value_of(
            cx,
            cx.operation(operation).operands()[register_operand(opcode, "src2")?],
        );
        builder = builder.reg("src2", Input::Now(other));
    }
    let computed = builder.build(cx).expect("a register operation");
    let (value, new_flags) = (computed.result("dst"), computed.result("eflags"));

    let stored = with_address(
        MachineBuilder::new(store_opcode, block)
            .before(operation)
            .state(Input::Now(load_state))
            .reg("src", Input::Now(value)),
        "dst",
        address,
        frame,
    )
    .build(cx)
    .expect("a store");
    cx.replace_uses_with(results[0], stored.state());
    cx.replace_uses_with(flags, Some(new_flags));
    cx.invalidate_operation(operation);
    Some(new_flags)
}

const TEST_OF_WIDTH: [(u32, Opcode); 3] = [(8, TEST8rr), (32, TEST32rr), (64, TEST64rr)];

/// The `add`s whose carry the sum compared with the first operand says again, and that
/// comparison: an immediate stays one.
const CARRY_COMPARISONS: [(Opcode, Opcode); 6] = [
    (ADD64rr, CMP64rr),
    (ADD64rm, CMP64rr),
    (ADD64ri32, CMP64ri32),
    (ADD32rr, CMP32rr),
    (ADD32rm, CMP32rr),
    (ADD32ri, CMP32ri),
];

/// An instruction in front of `before` that sets the flags `operation` sets, as far as their
/// users look at them; None if there is none. For a `sub` that is the `cmp` of the same
/// operands. For the other instructions whose flags describe their result, it is `test` of that
/// result: all the same flags after `and`, `or` and `xor`, just ZF and SF after arithmetic,
/// which is all a compare against zero reads there. The carry out of an `add`, where only the
/// carry is read, is `cmp` of the sum with its first operand. A `lock cmpxchg` sets the flags of
/// `cmp` of the expected value with the old one (`comparison_of_exchange`). A locked
/// instruction's flags read for one flag, one reader a SETcc whose byte is zero-extended, are set
/// again from that byte (`flag_of_setcc`): the old bit of a locked bit test, the zero or sign test
/// of a LOCK ADD.
pub fn recompute_flags(
    cx: &mut Context,
    operation: OperationId,
    before: OperationId,
) -> Option<OperationId> {
    let opcode = opcode_of(cx, operation)?;
    let Some(compare) = lookup2(COMPARISON_OF_SUBTRACTION, opcode) else {
        if let Some(comparison) = carry_of_sum(cx, operation, before) {
            return Some(comparison);
        }
        if let Some(comparison) = comparison_of_exchange(cx, operation, before) {
            return Some(comparison);
        }
        if let Some(test) = flag_of_setcc(cx, operation, before) {
            return Some(test);
        }
        return test_result(cx, operation, before);
    };
    let block = block_of(cx, before);
    let immediate = int_property(cx, operation, "src2");
    let values: Vec<ValueId> = cx
        .operation(operation)
        .operands()
        .iter()
        .map(|&o| value_of(cx, o))
        .collect();
    let mut builder = MachineBuilder::new(compare, block)
        .before(before)
        .reg("src1", Input::Now(values[0]));
    if values.len() > 1 {
        builder = builder.reg("src2", Input::Now(values[1]));
    }
    if let Some(immediate) = immediate {
        builder = builder.imm("src2", immediate);
    }
    Some(builder.build(cx).expect("a comparison").op)
}

/// `cmp sum, a` in front of `before` for `sum = add a, b` whose flags are read for their carry
/// alone, by `adc`, `sbb` or a below/above-or-equal condition: the sum is below `a` exactly when
/// the addition carried. The memory operand of `add a, (p)` is not read again.
fn carry_of_sum(
    cx: &mut Context,
    operation: OperationId,
    before: OperationId,
) -> Option<OperationId> {
    let opcode = opcode_of(cx, operation)?;
    let &(_, compare) = CARRY_COMPARISONS.iter().find(|(add, _)| *add == opcode)?;
    let flags = *cx.operation(operation).results().last()?;
    for &use_ in cx.value(flags).uses() {
        let OperandOwner::Operation(user) = cx.operand(use_).owner else {
            return None;
        };
        if opcode_of(cx, user).is_some_and(is_carry_flag_user) {
            continue;
        }
        match property(cx, user, "cond") {
            Some(PropValue::Cond(c)) if *c == CondCode::BELOW || *c == CondCode::ABOVE_EQUAL => {}
            _ => return None,
        }
    }
    let block = block_of(cx, before);
    let immediate = int_property(cx, operation, "src2");
    let sum = flag_producer_result(cx, operation);
    let mut builder = MachineBuilder::new(compare, block)
        .before(before)
        .reg("src1", Input::Now(sum));
    match immediate {
        Some(immediate) => builder = builder.imm("src2", immediate),
        None => {
            let first = value_of(
                cx,
                cx.operation(operation).operands()[register_operand(opcode, "src1")?],
            );
            builder = builder.reg("src2", Input::Now(first));
        }
    }
    Some(builder.build(cx).expect("a comparison").op)
}

/// The comparisons that set the flags of a compare-exchange of each width.
const EXCHANGE_COMPARISONS: [(Opcode, Opcode); 4] = [
    (LCMPXCHG8, CMP8rr),
    (LCMPXCHG16, CMP16rr),
    (LCMPXCHG32, CMP32rr),
    (LCMPXCHG64, CMP64rr),
];

/// `cmp expected, old` in front of `before` for `lock cmpxchg`, which compares RAX, the expected
/// value, with memory and leaves what memory held in RAX either way: every flag is that of the
/// comparison, so any condition reads it. The compare-exchange itself cannot be repeated.
fn comparison_of_exchange(
    cx: &mut Context,
    operation: OperationId,
    before: OperationId,
) -> Option<OperationId> {
    let opcode = opcode_of(cx, operation)?;
    let &(_, compare) = EXCHANGE_COMPARISONS
        .iter()
        .find(|(exchange, _)| *exchange == opcode)?;
    let constraints = crate::x86::regalloc::support::operand_constraints(cx, operation);
    let mut expected = None;
    for (&operand, constraint) in cx.operation(operation).operands().iter().zip(&constraints) {
        if matches!(constraint, Some(crate::mir::Type::Register(_))) {
            expected = cx.operand(operand).value;
        }
    }
    let rax = crate::x86::registers::Register::by_text_name("rax")?;
    let old = cx
        .operation(operation)
        .results()
        .iter()
        .copied()
        .rfind(|&result| {
            matches!(&cx.value(result).ty, crate::mir::Type::Register(fixed) if fixed.register == rax)
        })?;
    let expected = expected?;
    let block = block_of(cx, before);
    let built = MachineBuilder::new(compare, block)
        .before(before)
        .reg("src1", Input::Now(expected))
        .reg("src2", Input::Now(old))
        .build(cx)
        .expect("a comparison");
    Some(built.op)
}

/// How to set the flag a SETcc read again from its zero-extended byte `v`, by its condition: the
/// instruction, its immediate (None for `test v, v`), and the conditions that read only that
/// flag.
fn flag_of_setcc_form(condition: CondCode) -> Option<(Opcode, Option<i128>, [CondCode; 2])> {
    let carry = [CondCode::BELOW, CondCode::ABOVE_EQUAL];
    let zero = [CondCode::EQUAL, CondCode::NOT_EQUAL];
    let sign = [CondCode::SIGN, CondCode::NOT_SIGN];
    Some(match condition {
        // CF = v, CF = !v.
        CondCode::BELOW => (BT32ri8, Some(0), carry),
        CondCode::ABOVE_EQUAL => (CMP32ri, Some(1), carry),
        // ZF = v, ZF = !v.
        CondCode::EQUAL => (CMP32ri, Some(1), zero),
        CondCode::NOT_EQUAL => (TEST32rr, None, zero),
        // SF = v: 1 + (2^31 - 1) overflows to the sign, 0 + (2^31 - 1) does not; SF = !v.
        CondCode::SIGN => (CMP32ri, Some(-((1 << 31) - 1)), sign),
        CondCode::NOT_SIGN => (CMP32ri, Some(1), sign),
        _ => return None,
    })
}

/// For a locked instruction, which cannot be repeated, whose flags are read for one flag alone,
/// by one condition or its negation, and one of whose readers is a SETcc whose byte `v` is
/// zero-extended: an instruction that sets that flag from `v` again (`flag_of_setcc_form`),
/// `bt $0, v` for the CF of SETB, `test v, v` for the ZF of SETNE and so on.
fn flag_of_setcc(
    cx: &mut Context,
    operation: OperationId,
    before: OperationId,
) -> Option<OperationId> {
    if !opcode_of(cx, operation)?
        .info()
        .has_trait(crate::x86::instructions::traits::MAY_STORE)
    {
        return None;
    }
    let flags = *cx.operation(operation).results().last()?;
    let mut setcc: Option<ValueId> = None;
    let mut found = None;
    let mut conditions: Vec<CondCode> = Vec::new();
    for &use_ in cx.value(flags).uses() {
        let OperandOwner::Operation(user) = cx.operand(use_).owner else {
            return None;
        };
        if opcode_of(cx, user).is_some_and(is_carry_flag_user) {
            conditions.push(CondCode::BELOW);
            continue;
        }
        let condition = match property(cx, user, "cond") {
            Some(PropValue::Cond(c)) => *c,
            _ => return None,
        };
        conditions.push(condition);
        if setcc.is_none()
            && opcode_of(cx, user) == Some(SETCCr)
            && let Some(form) = flag_of_setcc_form(condition)
        {
            let byte = cx.operation(user).results()[0];
            for &byte_use in cx.value(byte).uses() {
                if let OperandOwner::Operation(extension) = cx.operand(byte_use).owner
                    && opcode_of(cx, extension) == Some(MOVZX32rr8)
                {
                    setcc = Some(cx.operation(extension).results()[0]);
                    found = Some(form);
                    break;
                }
            }
        }
    }
    let (value, (opcode, immediate, readers)) = (setcc?, found?);
    if conditions.iter().any(|c| !readers.contains(c)) {
        return None;
    }
    let block = block_of(cx, before);
    let mut builder = MachineBuilder::new(opcode, block)
        .before(before)
        .reg("src1", Input::Now(value));
    builder = match immediate {
        Some(immediate) => builder.imm("src2", immediate),
        None => builder.reg("src2", Input::Now(value)),
    };
    Some(builder.build(cx).expect("a flag test").op)
}

fn test_result(
    cx: &mut Context,
    operation: OperationId,
    before: OperationId,
) -> Option<OperationId> {
    let opcode = opcode_of(cx, operation)?;
    let machine = cx
        .operation(operation)
        .properties::<OperationProperties>()?
        .machine
        .clone();
    let (logic, width) = flag_producer_kind(opcode, &machine)?;
    let flags = *cx.operation(operation).results().last()?;
    if !logic {
        for &use_ in cx.value(flags).uses() {
            let OperandOwner::Operation(user) = cx.operand(use_).owner else {
                return None;
            };
            match property(cx, user, "cond") {
                Some(PropValue::Cond(c)) if ZERO_SIGN.contains(c) => {}
                _ => return None,
            }
        }
    }
    let test = TEST_OF_WIDTH
        .iter()
        .find(|(w, _)| *w == width)
        .map(|&(_, t)| t)?;
    let block = block_of(cx, before);
    let result = flag_producer_result(cx, operation);
    let built = MachineBuilder::new(test, block)
        .before(before)
        .reg("src1", Input::Now(result))
        .reg("src2", Input::Now(result))
        .build(cx)
        .expect("a test");
    Some(built.op)
}
