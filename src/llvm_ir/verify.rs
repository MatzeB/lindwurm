//! Structural checks of an LLVM IR function, for the passes that change LLVM IR before the
//! transfer to generic MIR (Python's `llvm_ir/verify.py`, run after `x86_strength_reduce`).
//!
//! [`verify_function`] names the function and block where LLVM's verifier would reject the IR:
//!
//! - every block ends in its only terminator;
//! - its phis come first, before any other instruction or debug record (a record is attached to
//!   the instruction after it, which LLVM does not allow to be a phi);
//! - each phi has one incoming value per edge into its block (two from a block that branches
//!   here twice);
//! - a landing pad is the first instruction after the phis and debug records.
//!
//! Unlike [`Module::verify`], which only runs when verification between passes is on, these
//! checks always run, as in Python.
use super::{BlockId, BlockItem, FunctionId, IrError, Module, Opcode, Type, ValueKind, ValueName};
use crate::hash::HashMap;

/// The name of each block as written behind `%`: its own, or its number among the unnamed values
/// of the function, as the printer numbers them (Python's `block_labels`).
pub(crate) fn block_labels(
    module: &Module,
    function: FunctionId,
) -> Result<HashMap<BlockId, String>, IrError> {
    let named = |value| -> Result<Option<String>, IrError> {
        Ok(match module.value_name(value)? {
            Some(name @ ValueName::Named(_)) => Some(name.to_string()),
            _ => None,
        })
    };
    let data = module.function(function)?;
    let mut number = 0usize;
    for &argument in data.arguments() {
        if named(argument)?.is_none() {
            number += 1;
        }
    }
    let mut labels = HashMap::default();
    for &block in data.blocks() {
        let label = match named(module.block(block)?.value)? {
            Some(name) => name,
            None => {
                number += 1;
                (number - 1).to_string()
            }
        };
        labels.insert(block, label);
        for &id in module.block(block)?.instructions() {
            if let Some(result) = module.instruction(id)?.result
                && *module.value_type(result)? != Type::Void
                && named(result)?.is_none()
            {
                number += 1;
            }
        }
    }
    Ok(labels)
}

/// `Err` with Python's message where a block of `function` is not one LLVM accepts.
pub fn verify_function(module: &Module, function: FunctionId) -> Result<(), String> {
    let error = |e: IrError| format!("{e:?}");
    let labels = block_labels(module, function).map_err(error)?;
    let name = module
        .value_name(module.function(function).map_err(error)?.value)
        .map_err(error)?
        .map(ToString::to_string)
        .unwrap_or_default();
    for &block in module.function(function).map_err(error)?.blocks() {
        if let Some(problem) = block_problem(module, block).map_err(error)? {
            return Err(format!(
                "Invalid IR in @{name}, block %{}: {problem}",
                labels[&block]
            ));
        }
    }
    Ok(())
}

fn block_problem(module: &Module, block: BlockId) -> Result<Option<String>, IrError> {
    let instructions = module.block(block)?.instructions();
    match instructions.last() {
        Some(&last) if module.instruction(last)?.opcode.is_terminator() => {}
        _ => return Ok(Some("no terminator at its end".into())),
    }
    for &id in &instructions[..instructions.len() - 1] {
        if module.instruction(id)?.opcode.is_terminator() {
            return Ok(Some("a terminator before its end".into()));
        }
    }
    let phi_name = |id| -> Result<String, IrError> {
        Ok(match module.instruction(id)?.result {
            Some(result) => match module.value_name(result)? {
                Some(ValueName::Named(_)) => {
                    format!("'{}'", module.value_name(result)?.expect("a name"))
                }
                _ => "None".into(),
            },
            None => "None".into(),
        })
    };
    let mut phis = true;
    let mut first = true;
    let mut predecessors: Option<HashMap<BlockId, usize>> = None;
    for &item in module.block(block)?.items() {
        let id = match item {
            BlockItem::DebugRecord(_) => {
                phis = false;
                continue;
            }
            BlockItem::Instruction(id) => id,
        };
        let instruction = module.instruction(id)?;
        if instruction.opcode == Opcode::Phi {
            if !phis {
                return Ok(Some(format!(
                    "phi {} after other instructions",
                    phi_name(id)?
                )));
            }
            if predecessors.is_none() {
                let mut counts = HashMap::default();
                for predecessor in module.predecessors(block)? {
                    *counts.entry(predecessor).or_default() += 1;
                }
                predecessors = Some(counts);
            }
            let mut incoming = HashMap::<BlockId, usize>::default();
            for pair in instruction.operands().chunks_exact(2) {
                let value = module.operand(pair[1])?.value.ok_or(IrError::BrokenLink)?;
                let ValueKind::Block(from) = module.value(value)?.kind else {
                    return Err(IrError::InvalidPhi);
                };
                *incoming.entry(from).or_default() += 1;
            }
            if Some(&incoming) != predecessors.as_ref() {
                return Ok(Some(format!(
                    "phi {} does not match the predecessors",
                    phi_name(id)?
                )));
            }
            continue;
        }
        phis = false;
        if instruction.opcode == Opcode::LandingPad && !first {
            return Ok(Some("a landing pad after other instructions".into()));
        }
        first = false;
    }
    Ok(None)
}

#[cfg(test)]
mod tests {
    use super::*;

    const SOURCE: &str = "define i64 @f(i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %j = phi i64 [ 1, %entry ], [ %i, %loop ]
  %i.next = add i64 %i, %j
  %done = icmp ugt i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i64 %i
}
";

    fn parsed() -> (Module, FunctionId, Vec<BlockId>) {
        let module = crate::llvm_parse::parse_module(SOURCE).unwrap();
        let (function, data) = module.functions().next().unwrap();
        let blocks = data.blocks().to_vec();
        (module, function, blocks)
    }

    #[test]
    fn valid() {
        let (module, function, _) = parsed();
        assert_eq!(verify_function(&module, function), Ok(()));
    }

    #[test]
    fn instruction_among_phis() {
        let (mut module, function, blocks) = parsed();
        let instructions = module.block(blocks[1]).unwrap().instructions().to_vec();
        module
            .move_instruction_before(instructions[2], instructions[1])
            .unwrap();
        let error = verify_function(&module, function).unwrap_err();
        assert!(
            error.contains("phi 'j' after other instructions"),
            "{error}"
        );
        assert!(
            error.starts_with("Invalid IR in @f, block %loop: "),
            "{error}"
        );
    }

    #[test]
    fn phi_incoming_blocks() {
        let (mut module, function, blocks) = parsed();
        let phi = module.block(blocks[1]).unwrap().instructions()[0];
        let slot = module.instruction(phi).unwrap().operands()[3];
        let entry = module.block(blocks[0]).unwrap().value;
        module.set_operands(&[(slot, entry)]).unwrap();
        let error = verify_function(&module, function).unwrap_err();
        assert!(error.contains("does not match the predecessors"), "{error}");
    }
}
