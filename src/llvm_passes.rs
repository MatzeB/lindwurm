//! LLVM passes ported from the first stage of `cg_test.py`.
mod dce;
mod linked_countdown;
mod linked_gep;
mod linked_lcssa;
mod linked_loop_simplify;
mod linked_phi_cleanup;
mod linked_pipeline;
mod linked_recurrence;
mod linked_scaled_address;
use crate::graph::loops::compute_loopinfo;
use crate::llvm_ir::syntax::{Function, Instruction, ValueRef, verify_function};
use crate::llvm_ir::{DataLayout, Opcode, Type};
use crate::llvm_parse::parse_instruction;
pub use dce::{eliminate_dead_code, eliminate_dead_code_in_module};
pub use linked_countdown::{reduce_simple_countdown, reduce_simple_countdown_in_loop};
pub use linked_gep::{GepPreparationError, lower_scalar_geps, lower_scalar_geps_in_module};
pub use linked_lcssa::form_lcssa;
pub use linked_loop_simplify::simplify_loop;
pub use linked_phi_cleanup::remove_trivial_phis;
pub use linked_pipeline::{LoopStageOutcome, LoopStageReport, LsrPipelineReport, run_lsr_stages};
pub use linked_recurrence::{LinkedAffineRecurrence, analyze_affine_recurrences};
pub use linked_scaled_address::{reduce_scaled_address_in_loop, reduce_scaled_address_loop};
use std::collections::HashMap;
use std::fmt;

mod mutate;
pub use mutate::replace_all_local_uses;
mod gep;
use gep::lower_simple_scalar_geps;
mod loop_simplify;
use loop_simplify::simplify_self_loop_exit;
pub use loop_simplify::split_self_loop_preheader;
mod lcssa;
pub use lcssa::form_simple_lcssa;
mod recurrence;
pub use recurrence::{AffineRecurrence, simple_affine_recurrences};
mod countdown_two_block;
use countdown_two_block::{is_two_block_countdown, rewrite_two_block_countdown};
mod countdown_branching;
use countdown_branching::{is_branching_countdown, rewrite_branching_countdown};
mod scaled_address;
use scaled_address::rewrite_scaled_address_loop;

pub const X86_DEFAULT_DATA_LAYOUT: &str =
    "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128";

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum StrengthReduceError {
    InvalidFunction(String),
    LoopUnsupported(String),
    PreparationUnsupported(String),
}

impl fmt::Display for StrengthReduceError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InvalidFunction(message) => f.write_str(message),
            Self::LoopUnsupported(name) => {
                write!(f, "@{name}: loop strength reduction is not ported yet")
            }
            Self::PreparationUnsupported(name) => {
                write!(f, "@{name}: scalar GEP preparation is not supported")
            }
        }
    }
}

impl std::error::Error for StrengthReduceError {}

/// Run the scalar GEP preparation subpass on one function, atomically.
pub fn prepare_scalar_geps_with_layout(
    function: &mut Function,
    layout: &DataLayout,
) -> Result<bool, StrengthReduceError> {
    verify_function(function)
        .map_err(|error| StrengthReduceError::InvalidFunction(error.to_string()))?;
    let mut rewritten = function.clone();
    let changed = lower_simple_scalar_geps(&mut rewritten, layout)
        .map_err(|()| StrengthReduceError::PreparationUnsupported(function.name.clone()))?;
    verify_function(&rewritten)
        .map_err(|error| StrengthReduceError::InvalidFunction(error.to_string()))?;
    *function = rewritten;
    Ok(changed)
}

/// The first `cg_test.py` stage. Its initial loop rewrite covers the simple
/// count-up recurrence that Python replaces with a countdown. Other loop
/// shapes fail explicitly until their transformations are ported.
pub fn x86_strength_reduce(function: &mut Function) -> Result<bool, StrengthReduceError> {
    let layout =
        DataLayout::new(X86_DEFAULT_DATA_LAYOUT).expect("the built-in x86-64 data layout is valid");
    x86_strength_reduce_with_layout(function, &layout)
}

pub fn x86_strength_reduce_with_layout(
    function: &mut Function,
    layout: &DataLayout,
) -> Result<bool, StrengthReduceError> {
    verify_function(function)
        .map_err(|error| StrengthReduceError::InvalidFunction(error.to_string()))?;
    if has_reachable_loop(function) {
        if rewrite_simple_countdown(function)
            || rewrite_two_block_countdown(function)
            || rewrite_branching_countdown(function)
        {
            verify_function(function)
                .map_err(|error| StrengthReduceError::InvalidFunction(error.to_string()))?;
            return Ok(true);
        }
        if is_simple_countdown(function)
            || is_two_block_countdown(function)
            || is_branching_countdown(function)
        {
            return Ok(false);
        }
        let mut rewritten = function.clone();
        if lower_simple_scalar_geps(&mut rewritten, layout).is_ok()
            && rewrite_scaled_address_loop(&mut rewritten)
        {
            verify_function(&rewritten)
                .map_err(|error| StrengthReduceError::InvalidFunction(error.to_string()))?;
            *function = rewritten;
            return Ok(true);
        }
        if is_simple_noninduction_loop(function) {
            let mut rewritten = function.clone();
            if let Ok(changed) = lower_simple_scalar_geps(&mut rewritten, layout) {
                verify_function(&rewritten)
                    .map_err(|error| StrengthReduceError::InvalidFunction(error.to_string()))?;
                *function = rewritten;
                return Ok(changed);
            }
        }
        if let Some(changed) = simplify_self_loop_exit(function) {
            verify_function(function)
                .map_err(|error| StrengthReduceError::InvalidFunction(error.to_string()))?;
            return Ok(changed);
        }
        return Err(StrengthReduceError::LoopUnsupported(function.name.clone()));
    }
    Ok(false)
}

fn is_simple_noninduction_loop(function: &Function) -> bool {
    let [entry, loop_block, exit] = function.blocks.as_slice() else {
        return false;
    };
    let (Some(loop_name), Some(exit_name)) = (loop_block.label.as_deref(), exit.label.as_deref())
    else {
        return false;
    };
    let Some(branch) = loop_block.instructions.last() else {
        return false;
    };
    let Some(condition) = branch.references.first() else {
        return false;
    };
    let ValueRef::Local(condition) = condition else {
        return false;
    };
    entry.instructions.len() == 1
        && entry.instructions[0].text == format!("br label %{loop_name}")
        && loop_block
            .instructions
            .iter()
            .all(|instruction| instruction.opcode != Opcode::Phi)
        && branch.text == format!("br i1 %{condition}, label %{exit_name}, label %{loop_name}")
        && exit.instructions.len() == 1
        && exit.instructions[0].text == "ret void"
}

fn single_global(instruction: &Instruction) -> Option<&str> {
    let globals: Vec<_> = instruction
        .references
        .iter()
        .filter_map(|reference| match reference {
            ValueRef::Global(name) => Some(name.as_str()),
            _ => None,
        })
        .collect();
    (globals.len() == 1).then(|| globals[0])
}

fn phi_incomings<'a>(text: &'a str, ty: &str) -> Option<(&'a str, Vec<&'a str>)> {
    let (result, rest) = text
        .strip_prefix('%')?
        .split_once(&format!(" = phi {ty} "))?;
    let fields: Vec<_> = rest
        .split(|c: char| c.is_whitespace() || matches!(c, '[' | ']' | ','))
        .filter(|field| !field.is_empty())
        .collect();
    (fields.len() == 4).then_some((result, fields))
}

fn parsed(text: &str) -> Instruction {
    parse_instruction(text, 0).expect("the pass emits a fixed LLVM instruction form")
}

/// Recognize one complete three-block recurrence. Requiring the entire shape
/// keeps the source-text rewrite safe while LLVM operands are not yet mutable
/// SSA objects. Every old use is accounted for before the old values are gone.
fn rewrite_simple_countdown(function: &mut Function) -> bool {
    if function.blocks.len() != 3 || function.parameters.len() != 1 {
        return false;
    }
    let Type::Integer(bits @ (8 | 16 | 32 | 64)) = function.parameters[0].ty else {
        return false;
    };
    let ty = format!("i{bits}");
    let Some(limit) = function.parameters[0].name.as_deref() else {
        return false;
    };
    let [entry, loop_block, exit] = function.blocks.as_slice() else {
        return false;
    };
    let (Some(entry_name), Some(loop_name), Some(exit_name)) = (
        entry.label.as_deref(),
        loop_block.label.as_deref(),
        exit.label.as_deref(),
    ) else {
        return false;
    };
    if matches!(limit, "lsr.iv" | "lsr.iv.next")
        || [entry_name, loop_name, exit_name]
            .iter()
            .any(|name| matches!(*name, "lsr.iv" | "lsr.iv.next"))
        || entry.instructions.len() != 1
        || entry.instructions[0].text != format!("br label %{loop_name}")
        || loop_block.instructions.len() < 6
        || exit.instructions.len() != 1
        || exit.instructions[0].text != "ret void"
        || function.instructions().any(|instruction| {
            matches!(
                instruction.result.as_deref(),
                Some("lsr.iv" | "lsr.iv.next")
            )
        })
    {
        return false;
    }
    let instructions = loop_block.instructions.as_slice();
    let (phi, distance) = (&instructions[0], &instructions[1]);
    let calls = &instructions[2..instructions.len() - 3];
    let (next, stop, branch) = (
        &instructions[instructions.len() - 3],
        &instructions[instructions.len() - 2],
        &instructions[instructions.len() - 1],
    );
    let Some((counter, incoming)) = phi_incomings(&phi.text, &ty) else {
        return false;
    };
    if !simple_affine_recurrences(function)
        .iter()
        .any(|recurrence| {
            recurrence.header == loop_name
                && recurrence.preheader == entry_name
                && recurrence.phi == counter
                && recurrence.bits == bits
                && recurrence.start == "0"
                && recurrence.step == 1
        })
    {
        return false;
    }
    let Some(next_name) = next.result.as_deref() else {
        return false;
    };
    let preheader = format!("%{entry_name}");
    let backedge = format!("%{loop_name}");
    let next_ref = format!("%{next_name}");
    let valid_incoming = (incoming[0] == "0"
        && incoming[1] == preheader
        && incoming[2] == next_ref
        && incoming[3] == backedge)
        || (incoming[0] == next_ref
            && incoming[1] == backedge
            && incoming[2] == "0"
            && incoming[3] == preheader);
    if !valid_incoming {
        return false;
    }
    let (Some(distance_name), Some(stop_name)) =
        (distance.result.as_deref(), stop.result.as_deref())
    else {
        return false;
    };
    if calls.is_empty()
        || calls.iter().any(|call| {
            let Some(callee) = single_global(call) else {
                return true;
            };
            call.text != format!("call void @{callee}({ty} %{distance_name})")
        })
    {
        return false;
    }
    if distance.text != format!("%{distance_name} = sub {ty} %{limit}, %{counter}")
        || next.text != format!("%{next_name} = add {ty} %{counter}, 1")
        || stop.text != format!("%{stop_name} = icmp eq {ty} %{next_name}, %{limit}")
        || branch.text != format!("br i1 %{stop_name}, label %{exit_name}, label %{loop_name}")
    {
        return false;
    }
    let mut rewritten = function.clone();
    if replace_all_local_uses(&mut rewritten, distance_name, "%lsr.iv").is_err() {
        return false;
    }
    let rewritten_calls = rewritten.blocks[1].instructions[2..instructions.len() - 3].to_vec();
    let new_instructions = [
        parsed(&format!(
            "%lsr.iv = phi {ty} [%lsr.iv.next, %{loop_name}], [%{limit}, %{entry_name}]"
        )),
        parsed(&format!("%lsr.iv.next = add {ty} %lsr.iv, -1")),
        parsed(&format!("%{stop_name} = icmp eq {ty} %lsr.iv.next, 0")),
        parsed(&branch.text),
    ];
    let mut body = vec![new_instructions[0].clone()];
    body.extend(rewritten_calls);
    body.extend(new_instructions[1..].iter().cloned());
    rewritten.blocks[1].instructions = body;
    *function = rewritten;
    true
}

fn is_simple_countdown(function: &Function) -> bool {
    let [entry, loop_block, exit] = function.blocks.as_slice() else {
        return false;
    };
    let (Some(entry_name), Some(loop_name), Some(exit_name)) = (
        entry.label.as_deref(),
        loop_block.label.as_deref(),
        exit.label.as_deref(),
    ) else {
        return false;
    };
    let Some(limit) = function
        .parameters
        .first()
        .and_then(|parameter| parameter.name.as_deref())
    else {
        return false;
    };
    if loop_block.instructions.len() < 5 {
        return false;
    }
    let instructions = loop_block.instructions.as_slice();
    let phi = &instructions[0];
    let calls = &instructions[1..instructions.len() - 3];
    let (next, stop, branch) = (
        &instructions[instructions.len() - 3],
        &instructions[instructions.len() - 2],
        &instructions[instructions.len() - 1],
    );
    let Some(stop_name) = stop.result.as_deref() else {
        return false;
    };
    let Type::Integer(bits @ (8 | 16 | 32 | 64)) = function.parameters[0].ty else {
        return false;
    };
    let ty = format!("i{bits}");
    function.parameters.len() == 1
        && entry.instructions.len() == 1
        && entry.instructions[0].text == format!("br label %{loop_name}")
        && exit.instructions.len() == 1
        && exit.instructions[0].text == "ret void"
        && phi.text
            == format!("%lsr.iv = phi {ty} [%lsr.iv.next, %{loop_name}], [%{limit}, %{entry_name}]")
        && !calls.is_empty()
        && calls.iter().all(|call| {
            single_global(call)
                .is_some_and(|callee| call.text == format!("call void @{callee}({ty} %lsr.iv)"))
        })
        && next.text == format!("%lsr.iv.next = add {ty} %lsr.iv, -1")
        && stop.text == format!("%{stop_name} = icmp eq {ty} %lsr.iv.next, 0")
        && branch.text == format!("br i1 %{stop_name}, label %{exit_name}, label %{loop_name}")
}

fn has_reachable_loop(function: &Function) -> bool {
    if function.blocks.is_empty() {
        return false;
    }
    let names: HashMap<_, _> = function
        .blocks
        .iter()
        .enumerate()
        .filter_map(|(index, block)| block.label.as_ref().map(|name| (name.as_str(), index)))
        .collect();
    // A synthetic entry keeps the graph utility's entry-predecessor invariant
    // even when the LLVM entry block is itself the target of a back edge.
    let entry = function.blocks.len();
    let mut successors = vec![Vec::new(); entry + 1];
    successors[entry].push(0);
    for (index, block) in function.blocks.iter().enumerate() {
        successors[index] = block
            .successors()
            .iter()
            .map(|name| names[name.as_str()])
            .collect();
    }
    let mut predecessors = vec![Vec::new(); entry + 1];
    for (from, targets) in successors.iter().enumerate() {
        for &to in targets {
            predecessors[to].push(from);
        }
    }
    compute_loopinfo(
        entry,
        |block| predecessors[block].clone(),
        |block| successors[block].clone(),
    )
    .loops
    .len()
        > 1
}
