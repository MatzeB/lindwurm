//! Source-preserving LLVM instruction edits until the full typed SSA model is ported.
use crate::llvm_ir::syntax::Function;
use crate::llvm_parse::{ParseError, find_next_sigil, parse_instruction, sigil_name};

pub(super) fn replace_text_uses(
    text: &str,
    definition: Option<&str>,
    old: &str,
    replacement: &str,
) -> String {
    let mut output = String::with_capacity(text.len());
    let mut cursor = 0;
    while let Some(at) = find_next_sigil(text, cursor) {
        let Some((name, end)) = sigil_name(text, at) else {
            output.push_str(&text[cursor..at + 1]);
            cursor = at + 1;
            continue;
        };
        output.push_str(&text[cursor..at]);
        if text.as_bytes()[at] == b'%' && name == old && !(at == 0 && definition == Some(old)) {
            output.push_str(replacement);
        } else {
            output.push_str(&text[at..end]);
        }
        cursor = end;
    }
    output.push_str(&text[cursor..]);
    output
}

/// Replace every local SSA use of `old` with a complete local or global name.
/// Quoted strings, similarly prefixed names, and the defining result are left
/// alone. Reparse all changed instructions before mutating the function.
pub fn replace_all_local_uses(
    function: &mut Function,
    old: &str,
    replacement: &str,
) -> Result<usize, ParseError> {
    if !matches!(replacement.as_bytes().first(), Some(b'%' | b'@'))
        || sigil_name(replacement, 0).is_none_or(|(_, end)| end != replacement.len())
    {
        return Err(ParseError {
            line: 0,
            message: "replacement must be a complete LLVM value name".into(),
        });
    }
    let mut updates = Vec::new();
    for (block_index, block) in function.blocks.iter().enumerate() {
        for (instruction_index, instruction) in block.instructions.iter().enumerate() {
            let changed = replace_text_uses(
                &instruction.text,
                instruction.result.as_deref(),
                old,
                replacement,
            );
            if changed != instruction.text {
                updates.push((
                    block_index,
                    instruction_index,
                    parse_instruction(&changed, 0)?,
                ));
            }
        }
    }
    let count = updates.len();
    for (block_index, instruction_index, instruction) in updates {
        function.blocks[block_index].instructions[instruction_index] = instruction;
    }
    Ok(count)
}
