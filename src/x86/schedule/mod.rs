//! `x86_schedule` (Python `x86/passes.py:x86_schedule`): order the operations of each block,
//! with libfirm's normal scheduler, flag repair, macro-fusion adjacency and the pressure
//! scheduler (doc/scheduling.md).

pub(crate) mod adjacency;
mod flag_producers;
pub(crate) mod flags;
pub mod normal;
pub(crate) mod pressure;
mod pressure_schedule;

use crate::ir::OperationId;
use crate::mir::{Context, MIFunction};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::gen_tables::folds::COMMUTATIONS;
use crate::x86::instructions::OperandSpec;
use crate::x86::placement::can_invert_ccode_uses;
use crate::x86::policy::X86Policy;
use crate::x86::registers::{R_EFLAGS, R_RBP, R_RSP};
pub use adjacency::MacroFusion;
use normal::{Registers, check_unspillable_register_lifetimes, schedule_function_with_analyses};
use pressure::x86_pressure_banks;
use pressure_schedule::{DEFAULT_OPTIONS, schedule_adjacent, schedule_pressure};

/// The registers whose values must not overlap, as EFLAGS.
pub fn unspillable_registers() -> Registers {
    Registers::new(&[R_EFLAGS])
}

/// The operand swaps `operation` allows, the most natural first.
fn can_commute(cx: &Context, operation: OperationId) -> Vec<(usize, usize)> {
    let Some(opcode) = opcode_of(cx, operation) else {
        return Vec::new();
    };
    let Some(&(_, mirrored, pairs)) = COMMUTATIONS.iter().find(|(name, ..)| *name == opcode) else {
        return Vec::new();
    };
    // Only where every flags user has a condition for swapped operands.
    if mirrored {
        let flags = opcode
            .info()
            .operands()
            .iter()
            .find_map(|spec| match *spec {
                OperandSpec::WriteRegister {
                    name: "eflags",
                    result,
                    ..
                } => Some(usize::from(result)),
                _ => None,
            });
        let Some(flags) = flags else {
            return Vec::new();
        };
        if !can_invert_ccode_uses(cx, cx.operation(operation).results()[flags]) {
            return Vec::new();
        }
    }
    pairs
        .iter()
        .map(|&(a, b)| (usize::from(a), usize::from(b)))
        .collect()
}

/// Schedule each block of `function`; with `pressure`, then reorder by register pressure.
pub fn x86_schedule(
    context: &mut Context,
    function: &mut MIFunction,
    policy: &X86Policy,
    pressure: bool,
    carried_readers_unreached: bool,
    am: &mut crate::mir::analyses::Manager<'_>,
) -> Result<(), String> {
    // The stack and frame pointers are not allocated: their values must not overlap, as those of
    // EFLAGS.
    let mut reserved = vec![R_RSP];
    if policy.reserve_frame_pointer(context, function) {
        reserved.push(R_RBP);
    }
    let reserved = Registers::new(&reserved);
    let unspillable = unspillable_registers();
    let fusion = MacroFusion {
        features: policy.features.clone(),
    };
    let fused = |cx: &Context, first: OperationId, second: OperationId| {
        fusion.should_schedule_adjacent(cx, first, second)
    };
    let adjacency: Option<pressure_schedule::Policy> = fusion.enabled().then_some(&fused as _);
    let rebase = |cx: &mut Context, first: OperationId, mover: OperationId| {
        fusion.rebase_read(cx, first, mover)
    };
    let banks = x86_pressure_banks(context, function, policy);

    schedule_function_with_analyses(
        context,
        function,
        &unspillable,
        &reserved,
        true,
        if carried_readers_unreached {
            &banks
        } else {
            &[]
        },
        am,
    )?;
    function
        .properties
        .insert(crate::mir::FunctionProperty::Scheduled);
    let everything = unspillable.union(&reserved);
    // The pressure scheduler clusters the requested pairs itself, before and after its search.
    if let Some(policy) = adjacency
        && !pressure
    {
        schedule_adjacent(context, function, &banks, &everything, policy, None, None)?;
    }
    if pressure {
        schedule_pressure(
            context,
            function,
            &banks,
            &everything,
            &DEFAULT_OPTIONS,
            adjacency,
            Some(&can_commute),
            fusion.enabled().then_some(&rebase as _),
        )?;
    }
    flag_producers::hoist_flag_producers(context, function, &unspillable, adjacency);
    if pressure {
        check_unspillable_register_lifetimes(context, function, &unspillable, true)?;
    }
    crate::mir::analyses::preserve_flow(am);
    Ok(())
}
