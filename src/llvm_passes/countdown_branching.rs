//! Apply the existing countdown formula after splitting a branching entry.
use super::{
    is_simple_countdown, rewrite_simple_countdown, simple_affine_recurrences,
    split_self_loop_preheader,
};
use crate::llvm_ir::Type;
use crate::llvm_ir::syntax::{Function, ValueRef, verify_function};
use std::collections::HashSet;

fn isolated(function: &Function, finished: bool) -> Option<(Function, usize)> {
    let recurrences: Vec<_> = simple_affine_recurrences(function)
        .into_iter()
        .filter(|recurrence| {
            recurrence.header == recurrence.latch
                && if finished {
                    recurrence.phi == "lsr.iv"
                        && recurrence.update == "lsr.iv.next"
                        && recurrence.step == -1
                } else {
                    recurrence.start == "0" && recurrence.step == 1
                }
        })
        .collect();
    let [recurrence] = recurrences.as_slice() else {
        return None;
    };
    let preheader_index = function
        .blocks
        .iter()
        .position(|block| block.label.as_deref() == Some(recurrence.preheader.as_str()))?;
    let loop_index = function
        .blocks
        .iter()
        .position(|block| block.label.as_deref() == Some(recurrence.header.as_str()))?;
    let loop_block = &function.blocks[loop_index];
    let exit_name = loop_block
        .successors()
        .iter()
        .find(|name| name.as_str() != recurrence.header)?;
    let exit_index = function
        .blocks
        .iter()
        .position(|block| block.label.as_deref() == Some(exit_name.as_str()))?;
    if function.predecessors(exit_name).len() != 1 {
        return None;
    }
    let parameter = function.parameters.iter().find(|parameter| {
        parameter.ty == Type::Integer(recurrence.bits)
            && parameter.name.as_deref().is_some_and(|name| {
                if finished {
                    recurrence.start == format!("%{name}")
                } else {
                    loop_block.instructions.get(1).is_some_and(|distance| {
                        distance.text.starts_with(&format!(
                            "%{} = sub i{} %{name}, %{}",
                            distance.result.as_deref().unwrap_or(""),
                            recurrence.bits,
                            recurrence.phi
                        ))
                    })
                }
            })
    })?;
    if !finished {
        let removed: HashSet<_> = [
            recurrence.phi.as_str(),
            recurrence.update.as_str(),
            loop_block.instructions.get(1)?.result.as_deref()?,
        ]
        .into();
        if function.blocks.iter().enumerate().any(|(index, block)| {
            index != loop_index
                && block.instructions.iter().any(|instruction| {
                    instruction.references.iter().any(|reference| {
                        matches!(reference, ValueRef::Local(name) if removed.contains(name.as_str()))
                    })
                })
        }) {
            return None;
        }
    }
    let mut selected = function.clone();
    selected.blocks = [preheader_index, loop_index, exit_index]
        .into_iter()
        .map(|index| function.blocks[index].clone())
        .collect();
    selected.parameters = vec![parameter.clone()];
    Some((selected, loop_index))
}

pub(super) fn rewrite_branching_countdown(function: &mut Function) -> bool {
    let mut candidate = function.clone();
    if split_self_loop_preheader(&mut candidate) != Some(true) {
        return false;
    }
    let Some((mut selected, loop_index)) = isolated(&candidate, false) else {
        return false;
    };
    if !rewrite_simple_countdown(&mut selected) {
        return false;
    }
    candidate.blocks[loop_index].instructions = selected.blocks[1].instructions.clone();
    if verify_function(&candidate).is_err() {
        return false;
    }
    *function = candidate;
    true
}

pub(super) fn is_branching_countdown(function: &Function) -> bool {
    isolated(function, true).is_some_and(|(selected, _)| is_simple_countdown(&selected))
}
