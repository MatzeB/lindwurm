//! The scheduler's flag rematerialization on x86 (Python `test/unit/test_flag_rematerialization.py`).

use llparse::ir::OperandOwner;
use llparse::mir::{Context, MIFunction};
use llparse::x86::access::value_of_operand;
use llparse::x86::extension_analysis::{opcode_of, property};
use llparse::x86::instructions::{
    ADC32rr, ADD32ri, CMOV32rr, CMP8ri, LOCK_SUB32mr, SETCCr, TEST8rr,
};
use llparse::x86::operands::{CondCode, PropValue};
use llparse::x86::schedule::normal::{Registers, schedule_function};
use llparse::x86::schedule::unspillable_registers;

const HEADER: &str = "target triple = \"x86_64-unknown-linux-gnu\"\ntarget datalayout = \"e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128\"\nx = import x86\n";

/// A function around `body`, returning the state `state` and the value `result`.
fn parse(body: &str, state: &str, result: &str) -> llparse::mir::Module {
    let saves = "%sp:x.rsp, %bx:x.rbx, %bp:x.rbp, %r12:x.r12, %r13:x.r13, %r14:x.r14, %r15:x.r15";
    let restored =
        "%sp1:x.rsp, %bx1:x.rbx, %bp1:x.rbp, %r121:x.r12, %r131:x.r13, %r141:x.r14, %r151:x.r15";
    let text = format!(
        "
    func @repaired {{
      ^entry(%s:state, %p:x.rdi, %q:x.rsi, {saves}):
        %zero:g = x.MOV32ri [0]
        {body}
        x.RET64
        > ^exit %{state}, %{result}, %sp, %bx, %bp, %r12, %r13, %r14, %r15
        ^exit(%end:state, %result:x.rax, {restored}):
    }}
    "
    )
    .replace(":g", ":x.gr64<sub_32bit>");
    llparse::mir_parse::parse_file(format!("{HEADER}{text}")).unwrap()
}

fn schedule(cx: &mut Context, function: &MIFunction) {
    try_schedule(cx, function).unwrap();
}

fn try_schedule(cx: &mut Context, function: &MIFunction) -> Result<(), String> {
    schedule_function(
        cx,
        function,
        &unspillable_registers(),
        &Registers::default(),
        false,
        &[],
    )
}

#[test]
fn a_carry_link_keeps_its_condition_in_a_byte() {
    let mut module = parse(
        "
        %carry:x.eflags = x.TEST32rr %p:g, %p:g
        %sum:g, %f:x.eflags = x.ADC32rr %carry:x.eflags, %p:g, %q:g
        %clobber:g, %dead:x.eflags = x.ADD32ri [1] %sum:g
        %r:g = x.CMOV32rr [$x.equal] %f:x.eflags, %clobber:g, %sum:g
    ",
        "s",
        "r",
    );
    let (cx, function) = (&mut module.contexts[0], &module.functions[0]);
    schedule(cx, function);
    let entry = function.entry(cx).unwrap();
    let names: Vec<_> = cx
        .block(entry)
        .operations()
        .iter()
        .map(|&op| opcode_of(cx, op))
        .collect();
    let index = |opcode| names.iter().position(|n| *n == Some(opcode)).unwrap();
    assert_eq!(names.iter().filter(|n| **n == Some(ADC32rr)).count(), 1);
    assert!(index(ADC32rr) < index(SETCCr) && index(SETCCr) < index(ADD32ri));
    assert_eq!(names[index(CMOV32rr) - 1], Some(TEST8rr));
}

#[test]
fn an_unsupported_carry_rematerialization_reports_the_conflict() {
    // One byte does not hold two conditions.
    let mut module = parse(
        "
        %carry:x.eflags = x.TEST32rr %p:g, %p:g
        %sum:g, %f:x.eflags = x.ADC32rr %carry:x.eflags, %p:g, %q:g
        %c:g, %dead:x.eflags = x.ADD32ri [1] %sum:g
        %d:g = x.CMOV32rr [$x.equal] %f:x.eflags, %c:g, %sum:g
        %r:g = x.CMOV32rr [$x.below] %f:x.eflags, %c:g, %d:g
    ",
        "s",
        "r",
    );
    let (cx, function) = (&mut module.contexts[0], &module.functions[0]);
    let error = try_schedule(cx, function).unwrap_err();
    let mut rest = error.as_str();
    for part in ["ADC32rr", "CMOV32rr", "ADD32ri", "unsupported"] {
        let at = rest
            .find(part)
            .unwrap_or_else(|| panic!("{part} in {error}"));
        rest = &rest[at + part.len()..];
    }
}

#[test]
fn locked_flags_are_kept_in_a_byte() {
    // Folly's SharedMutex: a branch on the flags of a LOCK DEC after a call raised "cannot
    // restore LOCK_DEC32m". A locked instruction cannot be repeated; a SETcc right after it keeps
    // its condition pair in a byte.
    let mut module = parse(
        "
        %sa:state, %f:x.eflags = x.LOCK_SUB32mr [(#2)] %s:state, %q:g, %p:x.gr64
        %early:g = x.CMOV32rr [$x.less] %f:x.eflags, %zero:g, %q:g
        %clobber:g, %unused:x.eflags = x.ADD32ri [1] %early:g
        %late:g = x.CMOV32rr [$x.greater_equal] %f:x.eflags, %clobber:g, %q:g
    ",
        "sa",
        "late",
    );
    let llparse::mir::Module {
        contexts,
        functions,
        ..
    } = &mut module;
    let (cx, function) = (&mut contexts[0], &functions[0]);
    schedule(cx, function);
    let entry = function.entry(cx).unwrap();
    let operations = cx.block(entry).operations().to_vec();
    let names: Vec<_> = operations
        .iter()
        .map(|&op| opcode_of(cx, op).map(|o| o.name()))
        .collect();
    assert_eq!(
        names
            .iter()
            .filter(|n| **n == Some(LOCK_SUB32mr.name()))
            .count(),
        1
    );
    let lock = names
        .iter()
        .position(|n| *n == Some(LOCK_SUB32mr.name()))
        .unwrap();
    let setcc = operations[lock + 1];
    assert_eq!(opcode_of(cx, setcc), Some(SETCCr));
    assert_eq!(
        property(cx, setcc, "cond"),
        Some(&PropValue::Cond(CondCode::GREATER_EQUAL))
    );
    let byte = cx.operation(setcc).results()[0];
    let restores: Vec<_> = operations
        .iter()
        .copied()
        .filter(|&op| opcode_of(cx, op) == Some(CMP8ri))
        .collect();
    let sources: Vec<_> = restores
        .iter()
        .map(|&op| value_of_operand(cx, cx.operation(op).operands()[0]))
        .collect();
    assert_eq!(sources, vec![byte, byte]);
    // The first comparison serves the early reader, the copy the late one.
    for &restore in &restores {
        let flags = cx.operation(restore).results()[0];
        let readers: Vec<_> = cx
            .value(flags)
            .uses()
            .iter()
            .filter_map(|&use_| match cx.operand(use_).owner {
                OperandOwner::Operation(owner) => opcode_of(cx, owner).map(|o| o.name()),
                _ => None,
            })
            .collect();
        assert_eq!(readers, vec!["CMOV32rr"]);
    }
    let add = names.iter().position(|n| *n == Some("ADD32ri")).unwrap();
    let late = operations.iter().position(|&op| op == restores[1]).unwrap();
    assert!(add < late);
    assert!(module.verify().is_empty());
}
