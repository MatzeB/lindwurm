//! The single-exit LCSSA form used before loop strength reduction.
use super::mutate::replace_text_uses;
use crate::llvm_ir::Opcode;
use crate::llvm_ir::syntax::{Function, ValueRef, verify_function};
use crate::llvm_parse::parse_instruction;
use std::collections::HashSet;

/// Add exit phis for values of a three-block self-loop read in its sole exit.
/// `None` means this form needs more general dominance or SSA reconstruction.
pub fn form_simple_lcssa(function: &mut Function) -> Option<bool> {
    verify_function(function).ok()?;
    let [entry, loop_block, exit] = function.blocks.as_slice() else {
        return None;
    };
    let (Some(loop_name), Some(exit_name)) = (loop_block.label.as_deref(), exit.label.as_deref())
    else {
        return None;
    };
    if entry.successors() != [loop_name]
        || !loop_block.successors().iter().any(|name| name == loop_name)
        || !loop_block.successors().iter().any(|name| name == exit_name)
        || loop_block
            .successors()
            .iter()
            .any(|name| name != loop_name && name != exit_name)
        || exit.successors().iter().any(|name| name == loop_name)
        || function.predecessors(exit_name).len() != 1
    {
        return None;
    }
    if exit
        .instructions
        .iter()
        .any(|instruction| instruction.opcode == Opcode::Phi)
    {
        let defined: HashSet<_> = loop_block
            .instructions
            .iter()
            .filter_map(|instruction| instruction.result.as_deref())
            .collect();
        let escaped = exit
            .instructions
            .iter()
            .filter(|instruction| instruction.opcode != Opcode::Phi)
            .any(|instruction| {
                instruction.references.iter().any(|reference| {
                    matches!(reference, ValueRef::Local(name) if defined.contains(name.as_str()))
                })
            });
        return (!escaped).then_some(false);
    }
    let mut occupied: HashSet<String> = function
        .parameters
        .iter()
        .filter_map(|parameter| parameter.name.clone())
        .chain(
            function
                .blocks
                .iter()
                .filter_map(|block| block.label.clone()),
        )
        .chain(
            function
                .instructions()
                .filter_map(|instruction| instruction.result.clone()),
        )
        .collect();
    let mut escapes = Vec::new();
    for instruction in &loop_block.instructions {
        let Some(old) = instruction.result.as_deref() else {
            continue;
        };
        let used_in_exit = exit.instructions.iter().any(|user| {
            user.references
                .iter()
                .any(|reference| matches!(reference, ValueRef::Local(name) if name == old))
        });
        if !used_in_exit {
            continue;
        }
        let ty = instruction.result_type.as_ref()?;
        if entry.instructions.iter().any(|user| {
            user.references
                .iter()
                .any(|reference| matches!(reference, ValueRef::Local(name) if name == old))
        }) {
            return None;
        }
        let base = format!("{old}.lcssa");
        let mut name = base.clone();
        let mut serial = 0;
        while occupied.contains(&name) {
            serial += 1;
            name = format!("{base}{serial}");
        }
        occupied.insert(name.clone());
        escapes.push((old.to_string(), name, ty.clone()));
    }
    if escapes.is_empty() {
        return Some(false);
    }
    let mut rewritten = function.clone();
    for instruction in &mut rewritten.blocks[2].instructions {
        let mut text = instruction.text.clone();
        for (old, name, _) in &escapes {
            text = replace_text_uses(
                &text,
                instruction.result.as_deref(),
                old,
                &format!("%{name}"),
            );
        }
        if text != instruction.text {
            *instruction = parse_instruction(&text, 0).ok()?;
        }
    }
    for (old, name, ty) in escapes {
        rewritten.blocks[2].instructions.insert(
            0,
            parse_instruction(&format!("%{name} = phi {ty} [%{old}, %{loop_name}]"), 0).ok()?,
        );
    }
    verify_function(&rewritten).ok()?;
    *function = rewritten;
    Some(true)
}
