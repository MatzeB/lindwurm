//! LLVM passes ported from the first stage of `cg_test.py`.
use crate::graph::loops::compute_loopinfo;
use crate::llvm_ir::{Function, Instruction, Type, ValueRef, verify_function};
use crate::llvm_parse::parse_instruction;
use std::collections::HashMap;
use std::fmt;

mod mutate;
pub use mutate::replace_all_local_uses;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum StrengthReduceError {
    InvalidFunction(String),
    LoopUnsupported(String),
}

impl fmt::Display for StrengthReduceError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InvalidFunction(message) => f.write_str(message),
            Self::LoopUnsupported(name) => {
                write!(f, "@{name}: loop strength reduction is not ported yet")
            }
        }
    }
}

impl std::error::Error for StrengthReduceError {}

/// The first `cg_test.py` stage. Its initial loop rewrite covers the simple
/// count-up recurrence that Python replaces with a countdown. Other loop
/// shapes fail explicitly until their transformations are ported.
pub fn x86_strength_reduce(function: &mut Function) -> Result<bool, StrengthReduceError> {
    verify_function(function)
        .map_err(|error| StrengthReduceError::InvalidFunction(error.to_string()))?;
    if has_reachable_loop(function) {
        if rewrite_simple_countdown(function) {
            verify_function(function)
                .map_err(|error| StrengthReduceError::InvalidFunction(error.to_string()))?;
            return Ok(true);
        }
        if is_simple_countdown(function) {
            return Ok(false);
        }
        return Err(StrengthReduceError::LoopUnsupported(function.name.clone()));
    }
    Ok(false)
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

fn phi_incomings(text: &str) -> Option<(&str, Vec<&str>)> {
    let (result, rest) = text.strip_prefix('%')?.split_once(" = phi i64 ")?;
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
    if function.blocks.len() != 3
        || function.parameters.len() != 1
        || function.parameters[0].ty != Type::Integer(64)
    {
        return false;
    }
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
        || loop_block.instructions.len() != 6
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
    let [phi, distance, call, next, stop, branch] = loop_block.instructions.as_slice() else {
        return false;
    };
    let Some((counter, incoming)) = phi_incomings(&phi.text) else {
        return false;
    };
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
    let (Some(distance_name), Some(stop_name), Some(callee)) = (
        distance.result.as_deref(),
        stop.result.as_deref(),
        single_global(call),
    ) else {
        return false;
    };
    if distance.text != format!("%{distance_name} = sub i64 %{limit}, %{counter}")
        || call.text != format!("call void @{callee}(i64 %{distance_name})")
        || next.text != format!("%{next_name} = add i64 %{counter}, 1")
        || stop.text != format!("%{stop_name} = icmp eq i64 %{next_name}, %{limit}")
        || branch.text != format!("br i1 %{stop_name}, label %{exit_name}, label %{loop_name}")
    {
        return false;
    }
    let new_instructions = [
        format!("%lsr.iv = phi i64 [%lsr.iv.next, %{loop_name}], [%{limit}, %{entry_name}]"),
        format!("call void @{callee}(i64 %lsr.iv)"),
        "%lsr.iv.next = add i64 %lsr.iv, -1".to_string(),
        format!("%{stop_name} = icmp eq i64 %lsr.iv.next, 0"),
        branch.text.clone(),
    ];
    function.blocks[1].instructions = new_instructions.iter().map(|text| parsed(text)).collect();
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
    let [phi, call, next, stop, branch] = loop_block.instructions.as_slice() else {
        return false;
    };
    let Some(stop_name) = stop.result.as_deref() else {
        return false;
    };
    let Some(callee) = single_global(call) else {
        return false;
    };
    function.parameters.len() == 1
        && function.parameters[0].ty == Type::Integer(64)
        && entry.instructions.len() == 1
        && entry.instructions[0].text == format!("br label %{loop_name}")
        && exit.instructions.len() == 1
        && exit.instructions[0].text == "ret void"
        && phi.text
            == format!("%lsr.iv = phi i64 [%lsr.iv.next, %{loop_name}], [%{limit}, %{entry_name}]")
        && call.text == format!("call void @{callee}(i64 %lsr.iv)")
        && next.text == "%lsr.iv.next = add i64 %lsr.iv, -1"
        && stop.text == format!("%{stop_name} = icmp eq i64 %lsr.iv.next, 0")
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
