//! Simple integer recurrences for loop strength reduction.
use crate::llvm_ir::{Function, Instruction, Type, parse_type};
use crate::llvm_parse::split_top_level;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AffineRecurrence {
    pub header: String,
    pub preheader: String,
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

/// Recognize self-latching integer phis with constant-stride updates. This
/// analysis does not mutate IR or choose an LSR formula.
pub fn simple_affine_recurrences(function: &Function) -> Vec<AffineRecurrence> {
    let mut result = Vec::new();
    for block in &function.blocks {
        let Some(header) = block.label.as_deref() else {
            continue;
        };
        if !block.successors().iter().any(|name| name == header) {
            continue;
        }
        for phi in block
            .instructions
            .iter()
            .take_while(|instruction| instruction.opcode == "phi")
        {
            let (Some(phi_name), Some((bits, fields))) = (phi.result.as_deref(), phi_fields(phi))
            else {
                continue;
            };
            let Some(&(backedge_value, _)) = fields.iter().find(|(_, name)| *name == header) else {
                continue;
            };
            let Some(&(start, preheader)) = fields.iter().find(|(_, name)| *name != header) else {
                continue;
            };
            let Some(update_name) = backedge_value.strip_prefix('%') else {
                continue;
            };
            let Some(update) = block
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
