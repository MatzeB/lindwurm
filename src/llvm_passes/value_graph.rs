//! Transformations over the module-owned LLVM value graph.
use crate::llvm_ir::{
    FunctionId, GraphError, InstructionId, MetadataAsValueData, MetadataId, MetadataNodeData,
    MetadataValue, ValueId, ValueKind, ValueModule,
};
use std::collections::HashSet;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
enum Reference {
    Value(ValueId),
    Metadata(MetadataId),
    Instruction(InstructionId),
}

/// Remove dead pure instructions, including dead SSA cycles, in one function.
/// Calls and effectful/structural instructions are conservative liveness roots.
/// Debug-record-only references to removed values become undef. Live instruction
/// and function attachments are followed conservatively, including metadata
/// cycles. The input and completed output undergo module verification.
pub fn eliminate_dead_code(
    module: &mut ValueModule,
    function: FunctionId,
) -> Result<usize, GraphError> {
    module.verify()?;
    let removed = eliminate_dead_code_impl(module, function)?;
    module.verify()?;
    Ok(removed)
}

/// Eliminate dead code throughout a module with one verification at each
/// boundary, suitable for a pass pipeline or corpus driver.
pub fn eliminate_dead_code_in_module(module: &mut ValueModule) -> Result<usize, GraphError> {
    module.verify()?;
    let functions: Vec<_> = module.functions().map(|(id, _)| id).collect();
    let mut removed = 0;
    for function in functions {
        removed += eliminate_dead_code_impl(module, function)?;
    }
    module.verify()?;
    Ok(removed)
}

fn eliminate_dead_code_impl(
    module: &mut ValueModule,
    function: FunctionId,
) -> Result<usize, GraphError> {
    let data = module.function(function)?;
    if data.declaration {
        return Ok(0);
    }
    let mut instructions = Vec::new();
    let mut work = Vec::new();
    for attachment in data.metadata() {
        work.push(Reference::Metadata(attachment.node));
    }
    for &block in data.blocks() {
        for &id in module.block(block)?.instructions() {
            instructions.push(id);
            if !module.instruction(id)?.is_removable_if_unused() {
                work.push(Reference::Instruction(id));
            }
        }
    }
    let mut seen = HashSet::new();
    let mut live = HashSet::new();
    while let Some(reference) = work.pop() {
        if !seen.insert(reference) {
            continue;
        }
        match reference {
            Reference::Instruction(id) => {
                live.insert(id);
                let instruction = module.instruction(id)?;
                for &slot in instruction.operands() {
                    work.push(Reference::Value(
                        module.operand(slot)?.value.ok_or(GraphError::BrokenLink)?,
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
                            module
                                .operand(*operand)?
                                .value
                                .ok_or(GraphError::BrokenLink)?,
                        )),
                        MetadataAsValueData::Node(id) => work.push(Reference::Metadata(*id)),
                        _ => {}
                    },
                    _ => {
                        if let Some(constant) = &value.constant {
                            for &slot in constant.operands() {
                                work.push(Reference::Value(
                                    module.operand(slot)?.value.ok_or(GraphError::BrokenLink)?,
                                ));
                            }
                        }
                    }
                }
            }
            Reference::Metadata(id) => {
                let node = module.metadata_node(id)?;
                let fields: Vec<_> = match node.data.as_ref().ok_or(GraphError::InvalidMetadata)? {
                    MetadataNodeData::Tuple { operands, .. } => operands.iter().collect(),
                    MetadataNodeData::Specialized { fields, .. } => {
                        fields.iter().map(|(_, value)| value).collect()
                    }
                };
                for field in fields {
                    match field {
                        MetadataValue::Node(id) => work.push(Reference::Metadata(*id)),
                        MetadataValue::TypedValue { operand, .. } => work.push(Reference::Value(
                            module
                                .operand(*operand)?
                                .value
                                .ok_or(GraphError::BrokenLink)?,
                        )),
                        _ => {}
                    }
                }
            }
        }
    }
    let dead: Vec<_> = instructions
        .into_iter()
        .filter(|id| !live.contains(id))
        .collect();
    for &id in &dead {
        if let Some(result) = module.instruction(id)?.result {
            let ty = module.value(result)?.ty.clone();
            let undef = module.add_literal_constant(ty, "undef")?;
            module.replace_all_uses(result, undef)?;
        }
    }
    module.erase_instructions(&dead)?;
    Ok(dead.len())
}
