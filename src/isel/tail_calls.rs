//! Target-independent tail call eligibility on generic MIR.
use super::call_signature::{
    call_argument_attributes, call_return_attributes, data_names, llvm_names,
};
use super::rewrite::matchers;
use crate::ir::{BlockId, OperationId, ValueId};
use crate::llvm_ir::{Function, Module};
use crate::mir::generic::TailCallKind;
use crate::mir::{Context, GenericOp, LlvmType, MIFunction, Type};

pub(crate) fn ends_lifetime(cx: &Context, owner: OperationId) -> bool {
    cx.opcode(owner) == GenericOp::BuiltinCall.id()
        && matchers::builtin_record(cx, owner).is_some_and(|call| {
            call.callee_name
                .as_bytes()
                .starts_with(b"llvm.lifetime.end")
        })
}

/// The call that can be the last thing a returning block does: the one its last state comes
/// from, or the one whose value it returns if nothing waits for that call's state, as with
/// a libcall on the arbitrary state. The state edges say so, not the operation list
/// (Python `last_call`).
pub(crate) fn last_call(
    cx: &Context,
    block: BlockId,
    state: Option<ValueId>,
) -> Option<OperationId> {
    let is_call = |cx: &crate::mir::Context, value: ValueId| match cx.value(value).owner {
        crate::ir::ValueProducer::Operation(owner) if cx.opcode(owner) == GenericOp::Call.id() => {
            Some(owner)
        }
        _ => None,
    };
    // Lifetime ends disappear with the frame. The argument check still
    // guards against a call that can reach an ending alloca.
    let mut state = state;
    while let Some(owner) = state.and_then(|v| matchers::defining_op(cx, v))
        && ends_lifetime(cx, owner)
    {
        state = Some(crate::mir::state::input_state(cx, owner));
    }
    if let Some(state) = state
        && let Some(call) = is_call(cx, state)
    {
        return Some(call);
    }

    let edge = cx.block(block).outgoing()[0];
    let values = &cx.edge(edge).operands()[1..];
    let [value] = values else {
        return None;
    };
    let call = is_call(cx, cx.operand(*value).value?)?;
    (cx.operation(call).block == Some(block)
        && cx
            .value(crate::mir::state::state_result(cx, call))
            .uses()
            .is_empty())
    .then_some(call)
}

pub(crate) fn is_musttail(cx: &Context, call: OperationId) -> bool {
    matchers::call_view(cx, call).is_some_and(|v| v.tail_kind == TailCallKind::Musttail)
}
pub(crate) fn musttail_error(reason: &str) -> String {
    format!("Unsupported musttail call: {reason}")
}

fn sret_index(
    view: &matchers::CallView<'_>,
    callee: Option<&Function>,
    count: usize,
) -> Option<usize> {
    (0..count).find(|&i| {
        call_argument_attributes(view, callee, i)
            .iter()
            .any(|(name, string)| !string && name == "sret")
    })
}

/// Declaration facts from the target's ABI plan, also available on a MIR restart.
pub(crate) struct TailCaller<'a> {
    pub enabled: bool,
    pub sret_argument: Option<ValueId>,
    pub checked_extension_bits: u32,
    pub variadic: bool,
    pub result: Option<&'a LlvmType>,
    pub returns_void: bool,
}

/// Only the protector writes this slot and loads read it. Its address cannot
/// escape to a callee, so the guard check may be followed by a tail jump.
fn guard_slot(cx: &Context, alloca: OperationId) -> bool {
    let slot = matchers::result_value(cx, alloca);
    let mut protector = 0;
    for &usage in matchers::data_uses(cx, slot) {
        let crate::ir::OperandOwner::Operation(user) = cx.operand(usage).owner else {
            return false;
        };
        let operands = cx.operation(user).operands();
        if cx.opcode(user) == GenericOp::Load.id() && operands.first() == Some(&usage) {
            continue;
        }
        if cx.opcode(user) == GenericOp::BuiltinCall.id()
            && matchers::builtin_record(cx, user)
                .is_some_and(|call| call.callee_name.as_bytes() == b"llvm.stackprotector")
            && operands.get(1) == Some(&usage)
            && cx.operand(operands[0]).value != Some(slot)
        {
            protector += 1;
            continue;
        }
        return false;
    }
    protector == 1
}

/// A marked tail call promises not to access the caller's frame. Keep a
/// call if an argument visibly comes from an alloca despite that promise,
/// or if the walk runs out of work (Python `_passes_alloca`).
fn passes_alloca(cx: &Context, call: OperationId) -> bool {
    use crate::ir::ValueProducer;
    const ARGUMENT_WORK: usize = 64;
    const PASS_ADDRESS: &[GenericOp] = &[
        GenericOp::PtrAdd,
        GenericOp::Gep,
        GenericOp::Select,
        GenericOp::Freeze,
        GenericOp::Inttoptr,
        GenericOp::Ptrtoint,
        GenericOp::AddrSpaceCast,
        GenericOp::Add,
        GenericOp::Sub,
        GenericOp::And,
        GenericOp::Or,
        GenericOp::Xor,
    ];
    let mut pending = matchers::call_arguments(cx, call);
    let mut seen: crate::hash::HashSet<_> = pending.iter().copied().collect();
    let mut work = ARGUMENT_WORK;
    while let Some(value) = pending.pop() {
        if work == 0 {
            return true;
        }
        work -= 1;
        let inputs = match cx.value(value).owner {
            ValueProducer::Block(block) => cx
                .block(block)
                .incoming()
                .iter()
                .map(|&edge| {
                    matchers::operand_value(cx, cx.edge(edge).operands()[cx.value(value).number()])
                })
                .collect(),
            ValueProducer::Operation(op) if cx.opcode(op) == GenericOp::Alloca.id() => return true,
            ValueProducer::Operation(op) if matchers::matches(cx, value, PASS_ADDRESS) => {
                matchers::data_inputs(cx, op)
            }
            ValueProducer::Operation(_) => continue,
        };
        for input in inputs {
            if seen.insert(input) {
                pending.push(input);
            }
        }
    }
    false
}

/// Check the shared conditions before looking at the target's register and stack locations.
pub(crate) fn tail_call_obstacle(
    cx: &Context,
    data: Option<&Module>,
    function: &MIFunction,
    block: BlockId,
    call: OperationId,
    caller: TailCaller<'_>,
) -> Option<&'static str> {
    let Some(view) = matchers::call_view(cx, call) else {
        return Some("the call has no record");
    };
    let musttail = view.tail_kind == TailCallKind::Musttail;
    if view.tail_kind == TailCallKind::Notail || (!caller.enabled && !musttail) {
        return Some("tail calls are disabled");
    }
    if !musttail && (caller.variadic || view.forwards_variadic_arguments) {
        return Some("the caller is variadic");
    }
    let Type::Llvm(text) = view.function_type else {
        return Some("the call has no function type");
    };
    let LlvmType::Function {
        result: callee_type,
        ..
    } = LlvmType::from_mir_text(text)
    else {
        return Some("the call has no function type");
    };
    let declaration = |name: &[u8]| {
        let data = data?;
        data.function(super::calls::declared_function(data, name)?)
            .ok()
    };
    let own = declaration(&function.name);
    let target = matchers::direct_callee(cx, call);
    let callee = target.and_then(|name| declaration(name));
    let edge = cx.block(block).outgoing()[0];
    let returned = &cx.edge(edge).operands()[1..];
    let result = cx
        .operation(call)
        .results()
        .iter()
        .copied()
        .find(|&r| cx.value(r).ty != Type::State);
    let uses = result.map_or(0, |r| cx.value(r).uses().len());
    if let Some(&operand) = returned.first() {
        let value = matchers::operand_value(cx, operand);
        let undefined = musttail
            && uses == 0
            && matchers::matches(
                cx,
                value,
                &[GenericOp::Arbitrary, GenericOp::Undef, GenericOp::Poison],
            );
        let same_type = caller.result.map_or_else(
            || {
                let exit = function.exit(cx).expect("an exit block");
                *callee_type == matchers::value_type(cx, cx.block(exit).arguments()[1])
            },
            |ty| *ty == *callee_type,
        );
        if matches!(*callee_type, LlvmType::Void)
            || !(undefined || (Some(value) == result && uses == 1))
            || !same_type
        {
            return Some("the call's result is not what the function returns");
        }
        if let LlvmType::Integer(bits) = *callee_type
            && bits <= caller.checked_extension_bits
            && let Some(own) = own
        {
            let given = call_return_attributes(&view, callee);
            if llvm_names(own.return_attributes()).iter().any(|(name, _)| {
                matches!(name.as_str(), "zeroext" | "signext")
                    && !given.iter().any(|(given, _)| given == name)
            }) {
                return Some("the callee does not extend the result as the function does");
            }
        }
    } else if *callee_type != LlvmType::Void
        && (musttail
            || !caller.returns_void
            || !matches!(
                *callee_type,
                LlvmType::Pointer { .. } | LlvmType::Integer(..=64)
            )
            || uses != 0)
    {
        return Some("the call's result is not what the function returns");
    }
    if target.is_none()
        && view.calling_convention != own.map_or(0, |f| i64::from(f.calling_convention.number()))
    {
        return Some("an indirect callee has another calling convention");
    }
    if !musttail
        && function.blocks(cx).iter().any(|&b| {
            cx.block(b)
                .operations()
                .iter()
                .any(|&op| cx.opcode(op) == GenericOp::Alloca.id() && !guard_slot(cx, op))
        })
        && (view.tail_kind != TailCallKind::Tail || passes_alloca(cx, call))
    {
        return Some("the function has an alloca");
    }
    let unsupported = |(name, _): (String, bool)| {
        matches!(name.as_str(), "inalloca" | "preallocated") || !musttail && name == "byval"
    };
    if view
        .argument_attributes
        .iter()
        .any(|a| data_names(a).into_iter().any(unsupported))
        || [own, callee].into_iter().flatten().any(|f| {
            (0..f.arguments().len()).any(|i| {
                llvm_names(f.argument_attributes(i).unwrap_or_default())
                    .into_iter()
                    .any(unsupported)
            })
        })
    {
        return Some("an argument is byval, inalloca or preallocated");
    }
    let args = matchers::call_arguments(cx, call);
    let sret = sret_index(&view, callee, args.len()).map(|i| args[i]);
    if caller.sret_argument != sret {
        return Some("the call does not pass on the function's own sret pointer");
    }
    None
}

/// The shared reasons alone, for a target whose own need selection's context: x86, whose
/// callers trust only `i1` extensions.
pub(crate) fn shared_tail_obstacle(
    cx: &Context,
    data: Option<&Module>,
    function: &MIFunction,
    enabled: bool,
    block: BlockId,
    call: OperationId,
) -> Option<&'static str> {
    let exit = function.exit(cx).expect("an exit block");
    let own = data.and_then(|data| {
        data.function(super::calls::declared_function(data, &function.name)?)
            .ok()
    });
    let result = data.zip(own).and_then(|(data, own)| {
        LlvmType::from_llvm_identified(Some(data))(data.ty(own.return_type))
    });
    let returns_void = result.as_ref().map_or_else(
        || cx.block(exit).arguments().len() == 1,
        |ty| *ty == LlvmType::Void,
    );
    // The function's own `sret` pointer where it returns nothing, which a tail call may pass on.
    let sret = own.filter(|_| returns_void).and_then(|own| {
        (0..own.arguments().len()).find(|&i| {
            llvm_names(own.argument_attributes(i).unwrap_or_default())
                .iter()
                .any(|(name, string)| !string && name == "sret")
        })
    });
    let entry = function.entry(cx).expect("an entry block");
    tail_call_obstacle(
        cx,
        data,
        function,
        block,
        call,
        TailCaller {
            enabled,
            sret_argument: sret.map(|i| cx.block(entry).arguments()[1 + i]),
            checked_extension_bits: 1,
            variadic: own.is_some_and(|own| own.variadic),
            result: result.as_ref(),
            returns_void,
        },
    )
}
