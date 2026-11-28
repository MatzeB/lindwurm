//! Names of the values the strength reduction pipeline adds to a function, made unique the
//! way Python's `Namer` does: `base`, then `base1`, `base2`, ... in creation order.
//!
//! The passes give the names of the sites that make the values; several may repeat one.
//!
//! Python's `Namer` is called where a value is made. Here the passes make their values with
//! the base names and `name_new_values` makes them unique afterwards, in creation order: the
//! same names as long as it runs before a pass deletes any of the new values (see the list
//! of adaptations in `strength_reduction`).
use crate::hash::{HashMap, HashSet};
use crate::llvm_ir::{FunctionId, IrError, Module, ValueId, ValueName};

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
    let mut names: HashSet<Vec<u8>> = HashSet::default();
    for &value in values.iter().filter(|v| before.contains(v)) {
        if let Some(ValueName::Named(name)) = module.value_name(value)? {
            names.insert(name.clone());
        }
    }
    let mut added: Vec<ValueId> = values.into_iter().filter(|v| !before.contains(v)).collect();
    added.sort_by_key(|v| v.creation_index());
    let mut serials: HashMap<Vec<u8>, usize> = HashMap::default();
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

/// Python's `Namer` for one function, for the time its loops are reduced: the names in use
/// and the serial reached for each base name. A name stays taken when its value is deleted,
/// so the values made since the last call are named before a pass removes any of them.
struct Namer {
    names: HashSet<Vec<u8>>,
    serials: HashMap<Vec<u8>, usize>,
    /// Values with a creation index below this one have their names.
    watermark: usize,
}

thread_local! {
    static NAMER: std::cell::RefCell<Option<Namer>> = const { std::cell::RefCell::new(None) };
}

fn next_value_index(module: &Module) -> usize {
    module
        .values()
        .next_back()
        .map_or(0, |(value, _)| value.creation_index() + 1)
}

/// Starts the naming of the values made from now on in `function`, until the guard drops.
pub(crate) struct Naming(Option<Namer>);
impl Naming {
    pub(crate) fn start(module: &Module, function: FunctionId) -> Result<Self, IrError> {
        let mut names = HashSet::default();
        for value in local_values(module, function)? {
            if let Some(ValueName::Named(name)) = module.value_name(value)? {
                names.insert(name.clone());
            }
        }
        let namer = Namer {
            names,
            serials: HashMap::default(),
            watermark: next_value_index(module),
        };
        Ok(Self(NAMER.with(|cell| cell.replace(Some(namer)))))
    }
}
impl Drop for Naming {
    fn drop(&mut self) {
        NAMER.with(|cell| *cell.borrow_mut() = self.0.take());
    }
}

/// Give the blocks and instructions made since the last call their unique names, in
/// creation order, as Python's `Namer` does when it makes them: `base`, then `base1`, ...
/// Does nothing outside a `Naming`.
pub(crate) fn name_new_values(module: &mut Module) -> Result<(), IrError> {
    NAMER.with(|cell| {
        let mut slot = cell.borrow_mut();
        let Some(namer) = slot.as_mut() else {
            return Ok(());
        };
        let mut added = Vec::new();
        for (value, data) in module.values().rev() {
            if value.creation_index() < namer.watermark {
                break;
            }
            if matches!(
                data.kind,
                crate::llvm_ir::ValueKind::Instruction(_) | crate::llvm_ir::ValueKind::Block(_)
            ) {
                added.push(value);
            }
        }
        namer.watermark = next_value_index(module).max(namer.watermark);
        for value in added.into_iter().rev() {
            let Some(ValueName::Named(base)) = module.value_name(value)?.cloned() else {
                continue;
            };
            let mut name = base.clone();
            let mut serial = namer.serials.get(&base).copied().unwrap_or(0);
            while namer.names.contains(&name) {
                serial += 1;
                name = base.clone();
                name.extend_from_slice(serial.to_string().as_bytes());
            }
            namer.serials.insert(base.clone(), serial);
            namer.names.insert(name.clone());
            if name != base {
                module.set_value_name(value, Some(ValueName::Named(name)))?;
            }
        }
        Ok(())
    })
}
