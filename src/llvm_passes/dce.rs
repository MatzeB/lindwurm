//! Transformations over the module-owned LLVM value graph.
use crate::llvm_ir::{
    Constant, FunctionId, InstructionId, IrError, MetadataAsValueData, MetadataId,
    MetadataNodeData, MetadataValue, Module, ValueId, ValueKind,
};

/// The instructions of one function that `live_instructions` reached.
pub(super) struct LiveInstructions(Marks);

impl LiveInstructions {
    pub(super) fn contains(&self, id: &InstructionId) -> bool {
        self.0.contains(id.creation_index())
    }
}

/// A set of creation indices. The walk below marks every instruction, value and metadata node
/// it reaches, in every step of the strength reduction of every loop: hashing the handles made
/// it the most expensive part of that pass.
#[derive(Default)]
struct Marks(Vec<bool>);

impl Marks {
    fn contains(&self, index: usize) -> bool {
        self.0.get(index).copied().unwrap_or(false)
    }
    /// Whether `index` was not in the set before.
    fn insert(&mut self, index: usize) -> bool {
        if index >= self.0.len() {
            self.0.resize(index + 1, false);
        }
        !std::mem::replace(&mut self.0[index], true)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
enum Reference {
    Value(ValueId),
    Metadata(MetadataId),
    Instruction(InstructionId),
}

/// Remove dead pure instructions, including dead SSA cycles, in one function.
/// Effectful/structural instructions and calls without sufficient native
/// memory/control guarantees are conservative liveness roots.
/// Debug-record-only references to removed values become undef. Live instruction
/// and function attachments are followed conservatively, including metadata
/// cycles. The input and completed output undergo module verification.
pub fn eliminate_dead_code(module: &mut Module, function: FunctionId) -> Result<usize, IrError> {
    crate::llvm_passes::verify_between_passes(module)?;
    let removed = eliminate_dead_code_impl(module, function)?;
    crate::llvm_passes::verify_between_passes(module)?;
    Ok(removed)
}

/// Eliminate dead code throughout a module with one verification at each
/// boundary, suitable for a pass pipeline or corpus driver.
pub fn eliminate_dead_code_in_module(module: &mut Module) -> Result<usize, IrError> {
    crate::llvm_passes::verify_between_passes(module)?;
    let functions: Vec<_> = module.functions().map(|(id, _)| id).collect();
    let mut removed = 0;
    for function in functions {
        removed += eliminate_dead_code_impl(module, function)?;
    }
    crate::llvm_passes::verify_between_passes(module)?;
    Ok(removed)
}

/// Shared conservative root walk. Analysis users can ignore pure dead users
/// without erasing LCSSA handles that a surrounding pipeline still owns.
pub(super) fn live_instructions(
    module: &Module,
    function: FunctionId,
) -> Result<LiveInstructions, IrError> {
    let data = module.function(function)?;
    if data.declaration {
        return Ok(LiveInstructions(Marks::default()));
    }
    let mut work = Vec::new();
    for attachment in data.metadata() {
        work.push(Reference::Metadata(attachment.node));
    }
    for &block in data.blocks() {
        for &id in module.block(block)?.instructions() {
            if !module.instruction_is_removable_if_unused(id)? {
                work.push(Reference::Instruction(id));
            }
        }
    }
    // All handles are of this module, so the creation index identifies each of its kind. An
    // instruction is live exactly when it was reached.
    let (mut live, mut values, mut metadata) =
        (Marks::default(), Marks::default(), Marks::default());
    while let Some(reference) = work.pop() {
        let new = match reference {
            Reference::Instruction(id) => live.insert(id.creation_index()),
            Reference::Value(id) => values.insert(id.creation_index()),
            Reference::Metadata(id) => metadata.insert(id.creation_index()),
        };
        if !new {
            continue;
        }
        match reference {
            Reference::Instruction(id) => {
                let instruction = module.instruction(id)?;
                for &slot in instruction.operands() {
                    work.push(Reference::Value(
                        module.operand(slot)?.value.ok_or(IrError::BrokenLink)?,
                    ));
                }
                for attachment in instruction.metadata() {
                    work.push(Reference::Metadata(attachment.node));
                }
            }
            Reference::Value(id) => {
                let value = module.value(id)?;
                match value.kind {
                    ValueKind::Instruction(id) => work.push(Reference::Instruction(id)),
                    ValueKind::MetadataAsValue(id) => match module.metadata_as_value(id)?.data() {
                        MetadataAsValueData::Value { operand, .. } => work.push(Reference::Value(
                            module.operand(*operand)?.value.ok_or(IrError::BrokenLink)?,
                        )),
                        MetadataAsValueData::Node(id) => work.push(Reference::Metadata(*id)),
                        _ => {}
                    },
                    _ => {
                        if let Some(constant) = &value.constant {
                            for &slot in constant.operands() {
                                work.push(Reference::Value(
                                    module.operand(slot)?.value.ok_or(IrError::BrokenLink)?,
                                ));
                            }
                        }
                    }
                }
            }
            Reference::Metadata(id) => {
                let node = module.metadata_node(id)?;
                let fields: Vec<_> = match node.data.as_ref().ok_or(IrError::InvalidMetadata)? {
                    MetadataNodeData::Tuple { operands, .. } => operands.iter().collect(),
                    MetadataNodeData::Specialized { fields, .. } => {
                        fields.iter().map(|(_, value)| value).collect()
                    }
                };
                for field in fields {
                    match field {
                        MetadataValue::Node(id) => work.push(Reference::Metadata(*id)),
                        MetadataValue::TypedValue { operand, .. } => work.push(Reference::Value(
                            module.operand(*operand)?.value.ok_or(IrError::BrokenLink)?,
                        )),
                        _ => {}
                    }
                }
            }
        }
    }
    Ok(LiveInstructions(live))
}

fn eliminate_dead_code_impl(module: &mut Module, function: FunctionId) -> Result<usize, IrError> {
    let live = live_instructions(module, function)?;
    let mut dead = Vec::new();
    for &block in module.function(function)?.blocks() {
        dead.extend(
            module
                .block(block)?
                .instructions()
                .iter()
                .copied()
                .filter(|id| !live.contains(id)),
        );
    }
    for &id in &dead {
        if let Some(result) = module.instruction(id)?.result {
            let ty = module.value(result)?.ty.clone();
            let undef = module.add_constant_value(ty, Constant::Undef)?;
            module.replace_all_uses(result, undef)?;
        }
    }
    module.erase_instructions(&dead)?;
    Ok(dead.len())
}
