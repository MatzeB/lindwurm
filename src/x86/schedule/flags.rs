//! Recomputing flags cheaply for the scheduler (Python `x86/flags.py`): the hooks that restore
//! EFLAGS after a clobber, and the splitting of a memory comparison or read-modify-write
//! instruction into a load and a register operation whose flags can be repeated.

use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::mir::{Context, OperationProperties};
use crate::x86::access::{block_of, owner_of, value_of_operand as value_of};
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::combine::frame_state_of;
use crate::x86::extension_analysis::{immediate_number, memory_property, opcode_of, property};
use crate::x86::gen_tables::folds::{
    COMPARISON_OF_SUBTRACTION, UNFOLD_COMPARISON, UNFOLD_READ_MODIFY_WRITE, is_carry_flag_user,
};
use crate::x86::instructions::*;
use crate::x86::operands::{CondCode, PropValue};
use crate::x86::regalloc::support::assigned_register;
use crate::x86::registers::R_EFLAGS;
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

/// The flag-producing `add`s and `sub`s of memory, which have a data result as well as a state and
/// flags, as `UNFOLD_COMPARISON` has the comparisons.
const UNFOLD_ARITHMETIC: [(Opcode, Opcode, Opcode, bool); 4] = [
    (ADD32rm, MOV32rm, ADD32rr, false),
    (ADD64rm, MOV64rm, ADD64rr, false),
    (SUB32rm, MOV32rm, SUB32rr, false),
    (SUB64rm, MOV64rm, SUB64rr, false),
];

/// Split a memory CMP, TEST, ADD or SUB into a load and a register operation that can be repeated.
/// Both replacements start at the old instruction's position. All memory users follow the load, so later flag
/// copies never repeat a memory access or observe memory after an intervening store/call.
/// Unsupported producers are left unchanged.
///
/// An instruction updating memory, `add $1, (p)`, becomes load, register operation and store in
/// its place: the register operation's flags can be moved, copied or recomputed.
///
/// Any other producer, one that cannot be repeated such as a locked instruction or the last `sbb`
/// of a wide subtraction, keeps the condition its readers test in a byte with a SETcc right after
/// it; a comparison of that byte sets the flags again (`capture_flags`).
pub fn prepare_rematerialization(cx: &mut Context, flags: ValueId) -> Option<ValueId> {
    let operation = owner_of(cx, flags)?;
    let opcode = opcode_of(cx, operation)?;
    if UNFOLD_READ_MODIFY_WRITE.iter().any(|(m, ..)| *m == opcode) {
        return unfold_read_modify_write(cx, operation, flags);
    }
    let data_result = UNFOLD_ARITHMETIC.iter().find(|(m, ..)| *m == opcode);
    let arithmetic = data_result.is_some();
    let Some(&(_, load, compare, memory_left)) =
        data_result.or_else(|| UNFOLD_COMPARISON.iter().find(|(m, ..)| *m == opcode))
    else {
        return capture_flags(cx, operation, flags);
    };
    let (load_opcode, compare_opcode) = (load, compare);
    let results = cx.operation(operation).results().to_vec();
    if results.len() != if arithmetic { 3 } else { 2 } || Some(&flags) != results.last() {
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
        Some(property(cx, operation, "src2")?.clone())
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
        builder = builder.value("src2", constant);
    }
    let computed = builder.build(cx).expect("a register operation");
    let new_flags = computed.result("eflags");
    if arithmetic {
        cx.replace_uses_with(results[1], Some(computed.result("dst")));
    }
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
        builder = builder.value(
            "src2",
            property(cx, operation, "src2").expect("immediate").clone(),
        );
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
/// `cmp` of the expected value with the old one (`comparison_of_exchange`). The flags of an
/// instruction that cannot be repeated (`needs_capture`), read for one condition pair by a SETcc
/// among others, are set again from the SETcc's byte or its zero extension (`flag_of_setcc`): the
/// old bit of a locked bit test, the zero or sign test of a LOCK ADD, the borrow of a wide
/// subtraction.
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
        if let Some(test) = test_result(cx, operation, before) {
            return Some(test);
        }
        return flag_of_setcc(cx, operation, before);
    };
    let block = block_of(cx, before);
    let immediate = has_immediate(compare, "src2");
    let values: Vec<ValueId> = cx
        .operation(operation)
        .operands()
        .iter()
        .map(|&o| value_of(cx, o))
        .collect();
    let mut builder = MachineBuilder::new(compare, block)
        .before(before)
        .reg("src1", Input::Now(values[0]));
    if immediate {
        builder = builder.value(
            "src2",
            property(cx, operation, "src2").expect("immediate").clone(),
        );
    } else {
        builder = builder.reg("src2", Input::Now(values[1]));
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
    let sum = flag_producer_result(cx, operation);
    let mut builder = MachineBuilder::new(compare, block)
        .before(before)
        .reg("src1", Input::Now(sum));
    if has_immediate(compare, "src2") {
        builder = builder.value(
            "src2",
            property(cx, operation, "src2").expect("immediate").clone(),
        );
    } else {
        let first = value_of(
            cx,
            cx.operation(operation).operands()[register_operand(opcode, "src1")?],
        );
        builder = builder.reg("src2", Input::Now(first));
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
    for (&operand, constraint) in cx.operation(operation).operands().iter().zip(constraints) {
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

/// How to set the flags a condition reads again from the byte `v` of its SETcc, 0 or 1, so that
/// the condition holds exactly where `v` is 1: the instruction and its immediate (None for `test
/// v, v`). A condition shares its flags with its negation alone, which the same instruction
/// serves.
fn byte_restore(condition: CondCode) -> Option<(Opcode, Option<i128>)> {
    Some(match condition {
        // ZF = v, ZF = !v.
        CondCode::EQUAL => (CMP8ri, Some(1)),
        CondCode::NOT_EQUAL => (TEST8rr, None),
        // CF = !v.
        CondCode::ABOVE_EQUAL => (CMP8ri, Some(1)),
        // SF = v: 1 + 127 is negative, 0 + 127 is not; SF = !v: 0 - 1 is.
        CondCode::SIGN => (CMP8ri, Some(-127)),
        CondCode::NOT_SIGN => (CMP8ri, Some(1)),
        // OF = v: 1 + 127 overflows, 0 + 127 does not.
        CondCode::OVERFLOW => (CMP8ri, Some(-127)),
        // CF = 0, ZF = !v.
        CondCode::ABOVE => (TEST8rr, None),
        // SF = OF = 0, ZF = !v.
        CondCode::GREATER => (TEST8rr, None),
        // 1 - 1 is zero, 0 - 1 negative without overflow: SF != OF = !v.
        CondCode::GREATER_EQUAL => (CMP8ri, Some(1)),
        // One set bit is odd parity: PF = !v.
        CondCode::NOT_PARITY => (TEST8rr, None),
        _ => return None,
    })
}

/// The same from `v` zero-extended to 32 bits, as a SETcc's result often is.
fn word_restore(condition: CondCode) -> Option<(Opcode, Option<i128>)> {
    Some(match condition {
        // CF = v, CF = !v.
        CondCode::BELOW => (BT32ri8, Some(0)),
        CondCode::ABOVE_EQUAL => (CMP32ri, Some(1)),
        CondCode::EQUAL => (CMP32ri, Some(1)),
        CondCode::NOT_EQUAL => (TEST32rr, None),
        // SF = v: 1 + (2^31 - 1) is negative, 0 + (2^31 - 1) is not.
        CondCode::SIGN => (CMP32ri, Some(-((1 << 31) - 1))),
        CondCode::NOT_SIGN => (CMP32ri, Some(1)),
        _ => return None,
    })
}

/// The SETcc that keeps each pair of a condition and its negation, by the pair's even member,
/// where the flags are captured in a byte.
fn capture(pair: u8) -> CondCode {
    [
        CondCode::NOT_EQUAL,
        CondCode::ABOVE_EQUAL,
        CondCode::SIGN,
        CondCode::OVERFLOW,
        CondCode::ABOVE,
        CondCode::GREATER,
        CondCode::GREATER_EQUAL,
        CondCode::NOT_PARITY,
    ]
    .into_iter()
    .find(|condition| condition.0 & !CondCode::NEGATED == pair)
    .expect("a captured condition pair")
}

/// The condition pair all readers of `flags` test, by its even member: one condition or its
/// negation, the carry of ADC and SBB being BELOW. None where they read other flags too, or read
/// them otherwise.
fn condition_pair(cx: &Context, flags: ValueId) -> Option<u8> {
    let mut pairs: Vec<u8> = Vec::new();
    for &use_ in cx.value(flags).uses() {
        let OperandOwner::Operation(user) = cx.operand(use_).owner else {
            return None;
        };
        let pair = if opcode_of(cx, user).is_some_and(is_carry_flag_user) {
            CondCode::BELOW.0
        } else {
            match property(cx, user, "cond") {
                Some(PropValue::Cond(c)) if c.0 < CondCode::FLOAT => c.0 & !CondCode::NEGATED,
                _ => return None,
            }
        };
        if !pairs.contains(&pair) {
            pairs.push(pair);
        }
    }
    match pairs[..] {
        [pair] => Some(pair),
        _ => None,
    }
}

/// `opcode` of `value` in front of `before`, and its flags: `cmp $immediate, value`, or `test
/// value, value` or `bt $immediate, value`.
fn restore(
    cx: &mut Context,
    (opcode, immediate): (Opcode, Option<i128>),
    value: ValueId,
    before: OperationId,
) -> (OperationId, ValueId) {
    let block = block_of(cx, before);
    let mut builder = MachineBuilder::new(opcode, block)
        .before(before)
        .reg("src1", Input::Now(value));
    builder = match immediate {
        Some(immediate) => builder.imm("src2", immediate),
        None => builder.reg("src2", Input::Now(value)),
    };
    let built = builder.build(cx).expect("a flag restore");
    (built.op, built.result("eflags"))
}

/// Whether `operation` cannot be repeated to set its flags again: it stores, has other side
/// effects, or reads flags itself, as `adc` and `sbb` do, which are gone where its own are.
fn needs_capture(cx: &Context, operation: OperationId) -> bool {
    opcode_of(cx, operation).is_some_and(|opcode| {
        let info = opcode.info();
        info.has_trait(traits::MAY_STORE) || info.has_trait(traits::HAS_SIDE_EFFECTS)
    }) || cx.operation(operation).operands().iter().any(|&operand| {
        cx.operand(operand)
            .value
            .is_some_and(|value| assigned_register(cx, value) == Some(R_EFLAGS))
    })
}

/// For an instruction that cannot be repeated, whose flags are read for one condition or its
/// negation alone, one of whose readers is a SETcc of a byte `v`: an instruction that sets
/// those flags from `v` again (`byte_restore`), or from `v` zero-extended (`word_restore`): `bt
/// $0, v` for the CF of SETB, `test v, v` for the ZF of SETNE and so on.
fn flag_of_setcc(
    cx: &mut Context,
    operation: OperationId,
    before: OperationId,
) -> Option<OperationId> {
    if !needs_capture(cx, operation) {
        return None;
    }
    let flags = *cx.operation(operation).results().last()?;
    condition_pair(cx, flags)?;
    for use_ in cx.value(flags).uses().to_vec() {
        let OperandOwner::Operation(user) = cx.operand(use_).owner else {
            continue;
        };
        if opcode_of(cx, user) != Some(SETCCr) {
            continue;
        }
        let Some(PropValue::Cond(condition)) = property(cx, user, "cond").cloned() else {
            continue;
        };
        let byte = cx.operation(user).results()[0];
        if let Some(form) = word_restore(condition) {
            for &byte_use in cx.value(byte).uses() {
                if let OperandOwner::Operation(extension) = cx.operand(byte_use).owner
                    && opcode_of(cx, extension) == Some(MOVZX32rr8)
                {
                    let word = cx.operation(extension).results()[0];
                    return Some(restore(cx, form, word, before).0);
                }
            }
        }
        if let Some(form) = byte_restore(condition) {
            return Some(restore(cx, form, byte, before).0);
        }
    }
    None
}

/// Keep the flags of `operation`, which cannot be repeated, in a byte: a SETcc right after it of the one condition pair its readers test, and a
/// comparison of that byte which sets those flags again (`byte_restore`) and which all readers
/// read instead. That comparison can be repeated wherever the flags are clobbered or read in
/// another block:
///
/// ```text
///     lock decl (%rdi)          lock decl (%rdi)
///                               setne %al
///     call f              ->    call f
///     je .done                  testb %al, %al
///                               je .done
/// ```
fn capture_flags(cx: &mut Context, operation: OperationId, flags: ValueId) -> Option<ValueId> {
    let info = opcode_of(cx, operation)?.info();
    if info.has_trait(traits::TERMINATOR)
        || !needs_capture(cx, operation)
        || cx.operation(operation).results().last() != Some(&flags)
    {
        return None;
    }
    let condition = capture(condition_pair(cx, flags)?);
    let block = block_of(cx, operation);
    let operations = cx.block(block).operations();
    let position = operations.iter().position(|&o| o == operation)?;
    let following = operations[position + 1];
    let setcc = MachineBuilder::new(SETCCr, block)
        .before(following)
        .cond("cond", condition)
        .reg("eflags", Input::Now(flags))
        .build(cx)
        .expect("a SETcc");
    let byte = setcc.result("dst");
    let (_, restored) = restore(
        cx,
        byte_restore(condition).expect("a byte restore"),
        byte,
        following,
    );
    // Every reader but the SETcc reads the restored flags.
    let readers: Vec<_> = cx
        .value(flags)
        .uses()
        .iter()
        .copied()
        .filter(|&use_| cx.operand(use_).owner != OperandOwner::Operation(setcc.op))
        .collect();
    for use_ in readers {
        cx.set_operand(use_, Some(restored));
    }
    Some(restored)
}

/// The flags a SETcc read where `operation` sets them again from its byte, or from that byte
/// zero-extended (`byte_restore`, `word_restore`), and all readers of `operation` test the
/// SETcc's condition or its negation; else None.
pub(crate) fn restored_flags(cx: &Context, operation: OperationId) -> Option<ValueId> {
    let operands = cx.operation(operation).operands();
    let source = value_of(cx, *operands.first()?);
    if operands[1..]
        .iter()
        .any(|&operand| value_of(cx, operand) != source)
    {
        return None;
    }
    let mut setcc = owner_of(cx, source)?;
    let mut word = false;
    if opcode_of(cx, setcc) == Some(MOVZX32rr8) {
        let operand = cx.operation(setcc).operands()[0];
        setcc = owner_of(cx, value_of(cx, operand))?;
        word = true;
    }
    if opcode_of(cx, setcc) != Some(SETCCr) {
        return None;
    }
    let Some(PropValue::Cond(condition)) = property(cx, setcc, "cond").cloned() else {
        return None;
    };
    let form = if word {
        word_restore(condition)
    } else {
        byte_restore(condition)
    };
    let opcode = opcode_of(cx, operation)?;
    let immediate = if has_immediate(opcode, "src2") {
        Some(immediate_number(cx, operation, "src2")?)
    } else {
        None
    };
    if form != Some((opcode, immediate)) {
        return None;
    }
    let flags = value_of(cx, cx.operation(setcc).operands()[0]);
    let result = cx.operation(operation).results()[0];
    if condition_pair(cx, result) != Some(condition.0 & !CondCode::NEGATED) {
        return None;
    }
    Some(flags)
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
        .fields()
        .to_vec();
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
