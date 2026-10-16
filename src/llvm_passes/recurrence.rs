//! Simple integer recurrences for loop strength reduction.
use crate::graph::loops::{LoopId, compute_loopinfo};
use crate::llvm_ir::syntax::{Function, Instruction};
use crate::llvm_ir::{Opcode, Type, parse_type};
use crate::llvm_parse::split_top_level;
use std::collections::{HashMap, HashSet};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AffineRecurrence {
    pub header: String,
    pub preheader: String,
    pub latch: String,
    pub phi: String,
    pub update: String,
    pub bits: u32,
    /// The incoming value from the preheader, as an LLVM value spelling.
    pub start: String,
    pub step: i64,
}

fn incoming(text: &str) -> Option<(&str, &str)> {
    let body = text.trim().strip_prefix('[')?.strip_suffix(']')?;
    let (value, block) = body.split_once(',')?;
    let block = block.trim().strip_prefix('%')?;
    Some((value.trim(), block))
}

fn phi_fields(instruction: &Instruction) -> Option<(u32, Vec<(&str, &str)>)> {
    let text = instruction.text.split_once(" = phi ")?.1;
    let (ty, consumed) = parse_type(text).ok()?;
    let Type::Integer(bits @ (8 | 16 | 32 | 64)) = ty else {
        return None;
    };
    let fields = split_top_level(text[consumed..].trim(), ',');
    if fields.len() != 2 {
        return None;
    }
    Some((
        bits,
        fields
            .into_iter()
            .map(incoming)
            .collect::<Option<Vec<_>>>()?,
    ))
}

fn update_step(instruction: &Instruction, phi: &str, bits: u32) -> Option<i64> {
    let (_, mut text) = instruction.text.split_once(" = ")?;
    let (subtract, tail) = if let Some(tail) = text.strip_prefix("add ") {
        (false, tail)
    } else {
        (true, text.strip_prefix("sub ")?)
    };
    text = tail;
    while let Some(tail) = text
        .strip_prefix("nuw ")
        .or_else(|| text.strip_prefix("nsw "))
    {
        text = tail;
    }
    let type_prefix = format!("i{bits} ");
    let (left, right) = text.strip_prefix(&type_prefix)?.split_once(',')?;
    let (left, right) = (left.trim(), right.trim());
    let phi_ref = format!("%{phi}");
    if left == phi_ref {
        let step = right.parse::<i64>().ok()?;
        if subtract {
            step.checked_neg()
        } else {
            Some(step)
        }
    } else if !subtract && right == phi_ref {
        left.parse::<i64>().ok()
    } else {
        None
    }
}

/// Recognize integer phis with constant-stride updates in a unique loop latch.
/// This analysis does not mutate IR or choose an LSR formula.
pub fn simple_affine_recurrences(function: &Function) -> Vec<AffineRecurrence> {
    if function.blocks.is_empty() {
        return Vec::new();
    }
    let names: HashMap<_, _> = function
        .blocks
        .iter()
        .enumerate()
        .filter_map(|(index, block)| block.label.as_ref().map(|name| (name.as_str(), index)))
        .collect();
    let entry = function.blocks.len();
    let mut successors = vec![Vec::new(); entry + 1];
    successors[entry].push(0);
    for (index, block) in function.blocks.iter().enumerate() {
        successors[index] = block
            .successors()
            .iter()
            .filter_map(|name| names.get(name.as_str()).copied())
            .collect();
    }
    let mut predecessors = vec![Vec::new(); entry + 1];
    for (from, targets) in successors.iter().enumerate() {
        for &to in targets {
            predecessors[to].push(from);
        }
    }
    let loops = compute_loopinfo(
        entry,
        |block| predecessors[block].clone(),
        |block| successors[block].clone(),
    );
    let mut result = Vec::new();
    for id in 1..loops.loops.len() {
        let loop_id = LoopId(id);
        let header_index = loops.header(loop_id);
        let Some(block) = function.blocks.get(header_index) else {
            continue;
        };
        let Some(header) = block.label.as_deref() else {
            continue;
        };
        let members: HashSet<_> = loops.nodes_in(loop_id).into_iter().collect();
        let outside: HashSet<_> = predecessors[header_index]
            .iter()
            .copied()
            .filter(|index| !members.contains(index))
            .collect();
        let inside: HashSet<_> = predecessors[header_index]
            .iter()
            .copied()
            .filter(|index| members.contains(index))
            .collect();
        let (Some(&preheader_index), Some(&latch_index)) =
            (outside.iter().next(), inside.iter().next())
        else {
            continue;
        };
        if outside.len() != 1
            || inside.len() != 1
            || successors[preheader_index].as_slice() != [header_index]
        {
            continue;
        }
        let (Some(preheader), Some(latch)) = (
            function
                .blocks
                .get(preheader_index)
                .and_then(|block| block.label.as_deref()),
            function
                .blocks
                .get(latch_index)
                .and_then(|block| block.label.as_deref()),
        ) else {
            continue;
        };
        for phi in block
            .instructions
            .iter()
            .take_while(|instruction| instruction.opcode == Opcode::Phi)
        {
            let (Some(phi_name), Some((bits, fields))) = (phi.result.as_deref(), phi_fields(phi))
            else {
                continue;
            };
            let Some(&(backedge_value, _)) = fields.iter().find(|(_, name)| *name == latch) else {
                continue;
            };
            let Some(&(start, _)) = fields.iter().find(|(_, name)| *name == preheader) else {
                continue;
            };
            let Some(update_name) = backedge_value.strip_prefix('%') else {
                continue;
            };
            let Some(update) = function.blocks[latch_index]
                .instructions
                .iter()
                .find(|instruction| instruction.result.as_deref() == Some(update_name))
            else {
                continue;
            };
            let Some(step) = update_step(update, phi_name, bits) else {
                continue;
            };
            result.push(AffineRecurrence {
                header: header.to_string(),
                preheader: preheader.to_string(),
                latch: latch.to_string(),
                phi: phi_name.to_string(),
                update: update_name.to_string(),
                bits,
                start: start.to_string(),
                step,
            });
        }
    }
    result
}
