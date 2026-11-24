//! Names of the values the strength reduction pipeline adds to a function, made unique the
//! way Python's `Namer` does: `base`, then `base1`, `base2`, ... in creation order.
//!
//! The passes give the names of the sites that make the values; several may repeat one.
use crate::llvm_ir::{FunctionId, IrError, Module, ValueId, ValueName};
use std::collections::{HashMap, HashSet};

fn local_values(module: &Module, function: FunctionId) -> Result<Vec<ValueId>, IrError> {
    let data = module.function(function)?;
    let mut values = data.arguments().to_vec();
    for &block in data.blocks() {
        let block = module.block(block)?;
        values.push(block.value);
        for &instruction in block.instructions() {
            values.extend(module.instruction(instruction)?.result);
        }
    }
    Ok(values)
}

/// The values of `function` that exist now.
pub fn snapshot_values(module: &Module, function: FunctionId) -> Result<HashSet<ValueId>, IrError> {
    Ok(local_values(module, function)?.into_iter().collect())
}

/// Rename the values made since `before` that share a name with another value of the function.
pub fn uniquify_new_names(
    module: &mut Module,
    function: FunctionId,
    before: &HashSet<ValueId>,
) -> Result<(), IrError> {
    let values = local_values(module, function)?;
    let mut names: HashSet<Vec<u8>> = HashSet::new();
    for &value in values.iter().filter(|v| before.contains(v)) {
        if let Some(ValueName::Named(name)) = module.value_name(value)? {
            names.insert(name.clone());
        }
    }
    let mut added: Vec<ValueId> = values.into_iter().filter(|v| !before.contains(v)).collect();
    added.sort_by_key(|v| v.creation_index());
    let mut serials: HashMap<Vec<u8>, usize> = HashMap::new();
    for value in added {
        let Some(ValueName::Named(base)) = module.value_name(value)?.cloned() else {
            continue;
        };
        let mut name = base.clone();
        let mut serial = serials.get(&base).copied().unwrap_or(0);
        while names.contains(&name) {
            serial += 1;
            name = base.clone();
            name.extend_from_slice(serial.to_string().as_bytes());
        }
        serials.insert(base.clone(), serial);
        names.insert(name.clone());
        if name != base {
            module.set_value_name(value, Some(ValueName::Named(name)))?;
        }
    }
    Ok(())
}

/// Give the new blocks `added` their unique names now, in creation order, as Python's `Namer`
/// does when it makes them: later names are built from them (`{source}.{target}_crit_edge`,
/// `{header}.preheader`).
pub fn uniquify_new_blocks(
    module: &mut Module,
    function: FunctionId,
    added: &[crate::llvm_ir::BlockId],
) -> Result<(), IrError> {
    let mut added_values = Vec::new();
    for &block in added {
        added_values.push(module.block(block)?.value);
    }
    let before: HashSet<ValueId> = local_values(module, function)?
        .into_iter()
        .filter(|value| !added_values.contains(value))
        .collect();
    uniquify_new_names(module, function, &before)
}
