//! LLVM passes ported from the first stage of `cg_test.py`.
use crate::graph::loops::compute_loopinfo;
use crate::llvm_ir::{Function, verify_function};
use std::collections::HashMap;
use std::fmt;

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

/// The first `cg_test.py` stage. Python leaves loop-free functions unchanged.
/// Loop transformations are explicitly unsupported until their rewrites can
/// update instructions and SSA uses, so callers cannot mistake a no-op for a
/// successful optimization.
pub fn x86_strength_reduce(function: &mut Function) -> Result<bool, StrengthReduceError> {
    verify_function(function)
        .map_err(|error| StrengthReduceError::InvalidFunction(error.to_string()))?;
    if has_reachable_loop(function) {
        return Err(StrengthReduceError::LoopUnsupported(function.name.clone()));
    }
    Ok(false)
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
