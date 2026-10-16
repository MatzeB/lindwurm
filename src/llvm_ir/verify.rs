//! Structural checks for the modeled subset of LLVM IR.
use super::{Function, Item, Module};
use std::collections::{BTreeMap, BTreeSet};
use std::fmt;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VerifyError {
    pub function: Option<String>,
    pub block: Option<String>,
    pub message: String,
}
impl fmt::Display for VerifyError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        if let Some(function) = &self.function {
            write!(f, "@{function}: ")?;
        }
        if let Some(block) = &self.block {
            write!(f, "{block}: ")?;
        }
        f.write_str(&self.message)
    }
}
impl std::error::Error for VerifyError {}

fn problem(function: &Function, block: Option<&str>, message: impl Into<String>) -> VerifyError {
    VerifyError {
        function: Some(function.name.clone()),
        block: block.map(str::to_string),
        message: message.into(),
    }
}

pub fn verify_module(module: &Module) -> Result<(), VerifyError> {
    let mut globals = BTreeSet::new();
    let mut functions = BTreeMap::new();
    for item in &module.items {
        if let Item::Global(global) = item
            && (!globals.insert(global.name.as_str())
                || functions.contains_key(global.name.as_str()))
        {
            return Err(VerifyError {
                function: None,
                block: None,
                message: format!("duplicate global @{}", global.name),
            });
        }
        if let Item::Function(function) = item {
            let state = functions
                .entry(function.name.as_str())
                .or_insert((false, false));
            let seen = if function.declaration {
                &mut state.0
            } else {
                &mut state.1
            };
            if globals.contains(function.name.as_str()) || *seen {
                return Err(VerifyError {
                    function: None,
                    block: None,
                    message: format!("duplicate function @{}", function.name),
                });
            }
            *seen = true;
            verify_function(function)?;
        }
    }
    Ok(())
}

pub fn verify_function(function: &Function) -> Result<(), VerifyError> {
    if function.declaration {
        if !function.blocks.is_empty() {
            return Err(problem(function, None, "declaration has a body"));
        }
        return Ok(());
    }
    if function.blocks.is_empty() {
        return Err(problem(function, None, "definition has no basic blocks"));
    }
    let mut names = BTreeSet::new();
    let mut blocks = BTreeSet::new();
    for parameter in &function.parameters {
        if let Some(name) = &parameter.name
            && !names.insert(name.as_str())
        {
            return Err(problem(function, None, format!("duplicate local %{name}")));
        }
    }
    for block in &function.blocks {
        let last_real = block
            .instructions
            .iter()
            .rposition(|instruction| !instruction.is_directive());
        if let Some(label) = &block.label {
            if !blocks.insert(label.as_str()) {
                return Err(problem(function, Some(label), "duplicate block label"));
            }
            if !names.insert(label.as_str()) {
                return Err(problem(
                    function,
                    Some(label),
                    "block label conflicts with local value",
                ));
            }
        }
        for (index, instruction) in block.instructions.iter().enumerate() {
            if instruction.terminator && Some(index) != last_real {
                return Err(problem(
                    function,
                    block.label.as_deref(),
                    "terminator is not last",
                ));
            }
            if let Some(name) = &instruction.result
                && !names.insert(name.as_str())
            {
                return Err(problem(
                    function,
                    block.label.as_deref(),
                    format!("duplicate local %{name}"),
                ));
            }
        }
        if block.terminator().is_none() {
            return Err(problem(
                function,
                block.label.as_deref(),
                "basic block has no terminator",
            ));
        }
    }
    for block in &function.blocks {
        for successor in block.successors() {
            if !blocks.contains(successor.as_str()) {
                return Err(problem(
                    function,
                    block.label.as_deref(),
                    format!("unknown successor %{successor}"),
                ));
            }
        }
    }
    Ok(())
}
