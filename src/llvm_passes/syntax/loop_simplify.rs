//! One LoopSimplify edge split used before loop strength reduction.
use super::mutate::replace_text_uses;
use crate::llvm_ir::syntax::{BasicBlock, Function, ValueRef, verify_function};
use crate::llvm_ir::{Opcode, parse_type};
use crate::llvm_parse::{parse_instruction, split_top_level};
use std::collections::{HashMap, HashSet};

fn simple_label(name: &str) -> bool {
    !name.is_empty()
        && name
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'$' | b'-'))
}

fn reachable(function: &Function, target: usize, names: &HashMap<&str, usize>) -> bool {
    let mut seen = HashSet::new();
    let mut work = vec![0];
    while let Some(index) = work.pop() {
        if !seen.insert(index) {
            continue;
        }
        if index == target {
            return true;
        }
        for successor in function.blocks[index].successors() {
            if let Some(&next) = names.get(successor.as_str()) {
                work.push(next);
            }
        }
    }
    false
}

/// Split the entry edge of one reachable self-loop when its predecessor also
/// branches elsewhere. `None` means this narrow utility cannot handle the
/// function; `Some(false)` means it already has a dedicated preheader.
pub fn split_self_loop_preheader(function: &mut Function) -> Option<bool> {
    verify_function(function).ok()?;
    let names: HashMap<_, _> = function
        .blocks
        .iter()
        .enumerate()
        .filter_map(|(index, block)| block.label.as_deref().map(|name| (name, index)))
        .collect();
    let candidates: Vec<_> = function
        .blocks
        .iter()
        .enumerate()
        .filter(|(index, block)| {
            block.label.as_deref().is_some_and(|name| {
                block.successors().iter().any(|successor| successor == name)
                    && reachable(function, *index, &names)
            })
        })
        .map(|(index, _)| index)
        .collect();
    let [loop_index] = candidates.as_slice() else {
        return None;
    };
    let loop_index = *loop_index;
    let loop_name = function.blocks[loop_index].label.as_deref()?.to_string();
    if !simple_label(&loop_name) {
        return None;
    }
    let outside: Vec<_> = function
        .predecessors(&loop_name)
        .into_iter()
        .filter(|block| block.label.as_deref() != Some(loop_name.as_str()))
        .collect();
    let [predecessor] = outside.as_slice() else {
        return None;
    };
    let predecessor_name = predecessor.label.as_deref()?.to_string();
    if !simple_label(&predecessor_name) {
        return None;
    }
    let distinct_successors: HashSet<_> = predecessor.successors().iter().collect();
    if distinct_successors.len() == 1 {
        return Some(false);
    }
    let &predecessor_index = names.get(predecessor_name.as_str())?;
    let branch = predecessor.terminator()?;
    if branch.opcode != Opcode::Br {
        return None;
    }
    let occupied: HashSet<_> = function
        .parameters
        .iter()
        .filter_map(|parameter| parameter.name.as_deref())
        .chain(
            function
                .blocks
                .iter()
                .filter_map(|block| block.label.as_deref()),
        )
        .chain(
            function
                .instructions()
                .filter_map(|instruction| instruction.result.as_deref()),
        )
        .collect();
    let base = format!("{loop_name}.preheader");
    let mut new_name = base.clone();
    let mut serial = 0;
    while occupied.contains(new_name.as_str()) {
        serial += 1;
        new_name = format!("{base}{serial}");
    }
    let mut rewritten = function.clone();
    let branch = rewritten.blocks[predecessor_index]
        .instructions
        .last_mut()?;
    let changed = replace_text_uses(
        &branch.text,
        branch.result.as_deref(),
        &loop_name,
        &format!("%{new_name}"),
    );
    *branch = parse_instruction(&changed, 0).ok()?;
    if branch.successors.iter().any(|name| name == &loop_name)
        || !branch.successors.iter().any(|name| name == &new_name)
    {
        return None;
    }
    for phi in rewritten.blocks[loop_index]
        .instructions
        .iter_mut()
        .take_while(|instruction| instruction.opcode == Opcode::Phi)
    {
        let (result, body) = phi.text.split_once(" = phi ")?;
        let (ty, consumed) = parse_type(body).ok()?;
        let fields = split_top_level(body[consumed..].trim(), ',');
        let [first, second] = fields.as_slice() else {
            return None;
        };
        let first_changed =
            replace_text_uses(first, None, &predecessor_name, &format!("%{new_name}"));
        let second_changed =
            replace_text_uses(second, None, &predecessor_name, &format!("%{new_name}"));
        let (kept, moved) = if first_changed != *first && second_changed == *second {
            (second.trim(), first_changed.trim())
        } else if second_changed != *second && first_changed == *first {
            (first.trim(), second_changed.trim())
        } else {
            return None;
        };
        *phi = parse_instruction(&format!("{result} = phi {ty} {kept}, {moved}"), 0).ok()?;
    }
    rewritten.blocks.insert(
        loop_index,
        BasicBlock {
            label: Some(new_name.clone()),
            label_text: Some(format!("{new_name}:")),
            instructions: vec![parse_instruction(&format!("br label %{loop_name}"), 0).ok()?],
        },
    );
    verify_function(&rewritten).ok()?;
    *function = rewritten;
    Some(true)
}

/// Return `None` if this shape needs unported LoopSimplify/LSR work. A
/// dedicated exit returns `Some(false)` and a newly split edge `Some(true)`.
pub(super) fn simplify_self_loop_exit(function: &mut Function) -> Option<bool> {
    if function
        .instructions()
        .any(|instruction| instruction.text.contains("getelementptr"))
    {
        return None;
    }
    let names: HashMap<_, _> = function
        .blocks
        .iter()
        .enumerate()
        .filter_map(|(index, block)| block.label.as_deref().map(|name| (name, index)))
        .collect();
    let mut candidates = Vec::new();
    for (index, block) in function.blocks.iter().enumerate() {
        let Some(name) = block.label.as_deref() else {
            continue;
        };
        let Some(branch) = block.terminator() else {
            continue;
        };
        if branch.opcode == Opcode::Br
            && branch.successors.len() == 2
            && branch.successors.iter().any(|successor| successor == name)
            && reachable(function, index, &names)
        {
            candidates.push(index);
        }
    }
    let [loop_index] = candidates.as_slice() else {
        return None;
    };
    let loop_index = *loop_index;
    let block = &function.blocks[loop_index];
    let loop_name = block.label.as_deref()?.to_string();
    if block
        .instructions
        .iter()
        .any(|instruction| instruction.opcode == Opcode::Phi)
    {
        return None;
    }
    let outside: Vec<_> = function
        .predecessors(&loop_name)
        .into_iter()
        .filter(|predecessor| predecessor.label.as_deref() != Some(loop_name.as_str()))
        .collect();
    let [preheader] = outside.as_slice() else {
        return None;
    };
    if preheader.successors().len() != 1 || preheader.successors()[0] != loop_name {
        return None;
    }
    let exit_name = block
        .successors()
        .iter()
        .find(|name| name.as_str() != loop_name)?
        .clone();
    if !simple_label(&loop_name) || !simple_label(&exit_name) {
        return None;
    }
    let &exit_index = names.get(exit_name.as_str())?;
    let exit = &function.blocks[exit_index];
    if exit
        .instructions
        .iter()
        .any(|instruction| instruction.opcode == Opcode::Phi)
    {
        return None;
    }
    let results: HashSet<_> = block
        .instructions
        .iter()
        .filter_map(|instruction| instruction.result.as_deref())
        .collect();
    if function.blocks.iter().enumerate().any(|(index, other)| {
        index != loop_index
            && other.instructions.iter().any(|instruction| {
                instruction.references.iter().any(|reference| {
                    matches!(reference, ValueRef::Local(name) if results.contains(name.as_str()))
                })
            })
    }) {
        return None;
    }
    let exit_predecessors = function.predecessors(&exit_name);
    if exit_predecessors.len() == 1 {
        return Some(false);
    }
    let new_name = format!("{loop_name}.loopexit");
    if names.contains_key(new_name.as_str()) {
        return None;
    }
    let old_label = format!("label %{exit_name}");
    let new_label = format!("label %{new_name}");
    let branch = function.blocks[loop_index].instructions.last()?;
    if !branch.text.contains(&old_label) {
        return None;
    }
    let rewritten_branch =
        parse_instruction(&branch.text.replacen(&old_label, &new_label, 1), 0).ok()?;
    let bridge = parse_instruction(&format!("br label %{exit_name}"), 0).ok()?;
    *function.blocks[loop_index].instructions.last_mut()? = rewritten_branch;
    function.blocks.insert(
        exit_index,
        BasicBlock {
            label: Some(new_name.clone()),
            label_text: Some(format!("{new_name}:")),
            instructions: vec![bridge],
        },
    );
    Some(true)
}
