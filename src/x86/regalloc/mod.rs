//! Register allocation for scheduled MIR (Python `x86/regalloc.py`).
//!
//! `driver` runs the block walk from Python `regalloc/regalloc.py`. The other
//! phases share the records in `context` and follow the module names in
//! Python `regalloc/`. See `doc/x86_passes.md` for the phase boundaries.

pub mod analyses;
mod calls;
pub mod check;
pub mod class_constraints;
mod context;
mod costs;
mod deferred_spills;
mod driver;
mod entry;
pub mod evex;
pub mod filled_stores;
pub mod flow;
pub mod hooks;
pub mod loop_invariants;
mod operation;
pub mod ordered;
mod post;
pub mod prelude;
mod reconcile;
mod state;
pub mod support;
pub mod trap;
pub mod vex;

use crate::hash::HashMap;
use crate::mir::{Context, FunctionProperty, MIFunction};
use crate::x86::features::FeatureBWI;
use crate::x86::policy::X86Policy;
use crate::x86::registers::{CLS_VR128, CLS_VR128X, R_RBP, R_RSP, Register};
use crate::x86::schedule::pressure::{PressureBank, compute_liveness};
use context::{Env, Moves, RegAllocContext};

/// Allocate registers for `function` (Python `x86/regalloc.py:x86_allocate_registers`, with the
/// "current" allocator).
pub fn x86_allocate_registers(
    cx: &mut Context,
    function: &mut MIFunction,
    policy: &X86Policy,
    carry_loop_invariants: bool,
    experiments: &[String],
    check_liveness: bool,
    am: &mut crate::mir::analyses::Manager<'_>,
) -> Result<(), String> {
    allocate_with_narrow_reads(
        cx,
        function,
        policy,
        carry_loop_invariants,
        experiments,
        check_liveness,
        am,
        hooks::narrow_reads,
    )
}

// Like Python's replaceable narrow_reads hook, let tests force whole-register spills.
#[allow(clippy::too_many_arguments)]
fn allocate_with_narrow_reads(
    cx: &mut Context,
    function: &mut MIFunction,
    policy: &X86Policy,
    carry_loop_invariants: bool,
    experiments: &[String],
    check_liveness: bool,
    am: &mut crate::mir::analyses::Manager<'_>,
    narrow_reads: fn(&Context, &MIFunction) -> crate::hash::HashSet<crate::ir::ValueId>,
) -> Result<(), String> {
    let mut unallocatable_units = prelude::reserved_units();

    // Of edges that run equally often, a join takes the first.
    crate::mir::definition_order::sort_incoming_edges(cx, function);
    evex::widen_evex_classes(cx, function, policy);
    let forms = evex::evex_forms(&policy.features);
    prelude::narrow_to_use_classes(cx, function, &forms);
    prelude::widen_sign_extended_arguments(cx, function, &|cx, v| hooks::is_narrow(cx, v));
    let narrow = prelude::narrow_arguments(cx, function, &narrow_reads);
    let whole = hooks::folded_whole_reads(cx, function);
    let moves = Moves {
        narrow,
        whole,
        wide_masks: policy.features.contains(FeatureBWI),
        slot_classes: HashMap::default(),
    };
    let mut unallocatable_modeled: Vec<Register> = vec![R_RSP];
    if policy.reserve_frame_pointer(cx, function) {
        unallocatable_units.insert(&R_RBP.units());
        unallocatable_modeled.push(R_RBP);
    }
    // High-byte reads and NOREX addresses (doc/x86_isel.md).
    {
        constrain(cx, function, &moves, &unallocatable_units);
    }
    let liveness = compute_liveness(cx, function);
    // What the allocator hands out, to measure a loop's room in.
    let gpr: Vec<Register> = crate::x86::registers::CLS_GR64
        .members()
        .filter(|r| !r.units().intersects(&unallocatable_units))
        .collect();
    let xmm: Vec<Register> = if evex::evex_forms(&policy.features).is_empty() {
        CLS_VR128.members().collect()
    } else {
        CLS_VR128X.members().collect()
    };
    let banks = vec![PressureBank::new("GPR", gpr), PressureBank::new("XMM", xmm)];
    let cheaper: HashMap<_, _> = prelude::cheaper_registers(policy).into_iter().collect();
    let ctx = RegAllocContext::new(
        liveness,
        unallocatable_units,
        unallocatable_modeled,
        moves,
        cheaper,
        banks,
        carry_loop_invariants,
    );
    let mut ctx = ctx;
    ctx.experiments = experiments.to_vec();
    ctx.evex_forms = forms;
    let mut env = Env { cx, function, ctx };
    driver::allocate_registers(&mut env, am, check_liveness)?;
    vex::use_vex_moves(cx, function, policy);
    evex::admit_extended_registers(cx, function, policy);
    function
        .properties
        .insert(FunctionProperty::RegistersAssigned);
    Ok(())
}

fn constrain(
    cx: &mut Context,
    function: &MIFunction,
    moves: &Moves,
    units: &crate::x86::registers::RegisterUnits,
) {
    class_constraints::constrain_operand_classes(
        cx,
        function,
        &mut |cx, before, value, class| {
            let narrow = moves.narrow.contains(&value);
            hooks::make_copy(cx, before, value, narrow, class, moves.wide_masks)
        },
        &|cx, v| hooks::copy_register_class(cx, v),
        units,
        4,
    );
}
