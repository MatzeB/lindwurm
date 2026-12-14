//! Transformations over the module-owned LLVM value graph.
use crate::hash::HashSet;

use crate::llvm_ir::{
    BlockId, Constant, FunctionId, InstructionId, IrError, MetadataAsValueData, MetadataId,
    MetadataNodeData, MetadataValue, Module, Opcode, OperandOwner, ValueId, ValueKind,
};

/// Which instructions of one function are live, as dead code elimination would decide it,
/// answered when asked. The passes of a loop ask about a few counters and their users; walking
/// the whole function for each of their steps was the largest cost of strength reduction in a
/// function with many loops.
///
/// An instruction is live when a root (an instruction that may not be removed when unused)
/// reads it, directly or through other instructions. That is followed forward from the
/// instruction asked about. Where one of the values on the way is read by something other than
/// an instruction or a debug record (metadata), the whole function is walked once instead
/// (`live_marks`), which decides every case.
///
/// The answers are remembered: the module must not change while one of these is in use.
pub(crate) struct LiveInstructions {
    function: FunctionId,
    known: std::cell::RefCell<crate::hash::HashMap<usize, bool>>,
    all: std::cell::OnceCell<Marks>,
}

impl LiveInstructions {
    pub(crate) fn contains(&self, module: &Module, id: &InstructionId) -> Result<bool, IrError> {
        if let Some(all) = self.all.get() {
            return Ok(all.contains(id.creation_index()));
        }
        if let Some(&known) = self.known.borrow().get(&id.creation_index()) {
            return Ok(known);
        }
        let mut seen = crate::hash::HashSet::from_iter([*id]);
        let mut work = vec![*id];
        let mut live = false;
        while let Some(current) = work.pop() {
            let known = self.known.borrow().get(&current.creation_index()).copied();
            if known == Some(false) {
                continue;
            }
            if known == Some(true) || !module.instruction_is_removable_if_unused(current)? {
                live = true;
                break;
            }
            let Some(result) = module.instruction(current)?.result else {
                continue;
            };
            for slot in module.uses(result)? {
                match module.operand(slot)?.owner {
                    OperandOwner::Instruction(user) => {
                        if seen.insert(user) {
                            work.push(user);
                        }
                    }
                    // A debug record keeps nothing alive.
                    OperandOwner::DebugRecord(_) => {}
                    _ => {
                        let all = live_marks(module, self.function, Removable::Any)?;
                        let answer = all.contains(id.creation_index());
                        let _ = self.all.set(all);
                        return Ok(answer);
                    }
                }
            }
        }
        let mut known = self.known.borrow_mut();
        if live {
            known.insert(id.creation_index(), true);
        } else {
            // Nothing that reads any of them is live.
            for instruction in seen {
                known.insert(instruction.creation_index(), false);
            }
        }
        Ok(live)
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
    crate::llvm_transform::verify_between_passes(module)?;
    let removed = eliminate_dead_code_impl(module, function, Removable::Any)?;
    crate::llvm_transform::verify_between_passes(module)?;
    Ok(removed)
}

/// Python's `_delete_dead` (`RecursivelyDeleteTriviallyDeadInstructions`) for what the
/// rewrite of a loop left unused: instructions of `_REMOVABLE` that nothing reads go, then
/// their operands that became so. A call that became unused stays, also a pure one such as
/// `llvm.smax`, and so does a cycle of values that read only each other.
///
/// Python starts from the operands its rewrite replaced. Here the starts are the values that
/// lost a read since `module` records them (`Module::record_released_values`), and those made
/// since then, from creation index `made_since` on, which may never have had one.
pub(super) fn delete_released(module: &mut Module, made_since: usize) -> Result<usize, IrError> {
    let mut starts = module.take_released_values();
    for (value, _) in module.values().rev() {
        if value.creation_index() < made_since {
            break;
        }
        starts.push(value);
    }
    let worklist = starts
        .into_iter()
        .filter_map(|value| match module.value(value).ok()?.kind {
            ValueKind::Instruction(id) => Some(id),
            _ => None,
        })
        .collect();
    delete_dead_from(module, worklist)
}

/// [`delete_released`] for a rewrite that was not recorded: every unused instruction of
/// `function` is a start, also one unused before the rewrite.
pub(super) fn delete_all_dead(module: &mut Module, function: FunctionId) -> Result<usize, IrError> {
    let mut worklist = Vec::new();
    for &block in module.function(function)?.blocks() {
        for &id in module.block(block)?.instructions() {
            if unused_removable(module, id)? {
                worklist.push(id);
            }
        }
    }
    delete_dead_from(module, worklist)
}

fn unused_removable(module: &Module, id: InstructionId) -> Result<bool, IrError> {
    let instruction = module.instruction(id)?;
    Ok(strength_reduction_removes(&instruction.opcode)
        && match instruction.result {
            Some(result) => module.uses(result)?.is_empty(),
            None => false,
        })
}

pub(super) fn delete_dead_from(
    module: &mut Module,
    mut worklist: Vec<InstructionId>,
) -> Result<usize, IrError> {
    let mut removed = 0;
    while let Some(id) = worklist.pop() {
        // Erased already: it was in the list twice.
        if module.instruction(id).is_err() || !unused_removable(module, id)? {
            continue;
        }
        let mut operands = Vec::new();
        for &slot in module.instruction(id)?.operands() {
            if let Some(value) = module.operand(slot)?.value
                && let ValueKind::Instruction(operand) = module.value(value)?.kind
                && operand != id
            {
                operands.push(operand);
            }
        }
        module.erase_instructions(&[id])?;
        removed += 1;
        worklist.extend(operands);
    }
    Ok(removed)
}

/// Python's `_dead_cycle`: the phi and the instructions of `_REMOVABLE` that only feed each
/// other and it, if nothing else reads any of them; at most 17 of them.
fn dead_cycle(module: &Module, phi: InstructionId) -> Result<Option<Vec<InstructionId>>, IrError> {
    let mut members = vec![phi];
    let mut seen: HashSet<InstructionId> = HashSet::from_iter([phi]);
    let mut index = 0;
    while index < members.len() {
        let current = members[index];
        index += 1;
        let Some(result) = module.instruction(current)?.result else {
            return Ok(None);
        };
        for slot in module.uses(result)? {
            let OperandOwner::Instruction(user) = module.operand(slot)?.owner else {
                return Ok(None);
            };
            if !strength_reduction_removes(&module.instruction(user)?.opcode) {
                return Ok(None);
            }
            if !seen.contains(&user) {
                if seen.len() > 16 {
                    return Ok(None);
                }
                seen.insert(user);
                members.push(user);
            }
        }
    }
    Ok(Some(members))
}

/// Python's `_delete_dead_phis` (`DeleteDeadPHIs`): the phis of `header` nothing reads but
/// themselves and a chain of increments back to them, and then what fed the cycle from
/// outside and became dead with it.
pub(super) fn delete_dead_phis(module: &mut Module, header: BlockId) -> Result<usize, IrError> {
    let mut removed = 0;
    let mut changed = true;
    while changed {
        changed = false;
        let phis: Vec<_> = module
            .block(header)?
            .instructions()
            .iter()
            .copied()
            .take_while(|&id| {
                module
                    .instruction(id)
                    .is_ok_and(|i| i.opcode == Opcode::Phi)
            })
            .collect();
        for phi in phis {
            // Deleting what fed an earlier cycle may have taken this phi.
            if module.instruction(phi).is_err() {
                continue;
            }
            let Some(cycle) = dead_cycle(module, phi)? else {
                continue;
            };
            let members: HashSet<_> = cycle.iter().copied().collect();
            let mut feeding = Vec::new();
            for &id in &cycle {
                for &slot in module.instruction(id)?.operands() {
                    if let Some(value) = module.operand(slot)?.value
                        && let ValueKind::Instruction(operand) = module.value(value)?.kind
                        && !members.contains(&operand)
                    {
                        feeding.push(operand);
                    }
                }
            }
            module.erase_instructions(&cycle)?;
            removed += cycle.len();
            removed += delete_dead_from(module, feeding)?;
            changed = true;
        }
    }
    Ok(removed)
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Removable {
    /// Whatever has no effect.
    Any,
    /// Only what Python's strength reduction removes.
    AsStrengthReduction,
}

fn strength_reduction_removes(opcode: &crate::llvm_ir::Opcode) -> bool {
    use crate::llvm_ir::Opcode::*;
    matches!(
        opcode,
        Add | Sub
            | Mul
            | Shl
            | LShr
            | AShr
            | And
            | Or
            | Xor
            | UDiv
            | Trunc
            | SExt
            | ZExt
            | PtrToInt
            | BitCast
            | GetElementPtr
            | ICmp
            | Phi
            | Select
    )
}

/// Eliminate dead code throughout a module with one verification at each
/// boundary, suitable for a pass pipeline or corpus driver.
pub fn eliminate_dead_code_in_module(module: &mut Module) -> Result<usize, IrError> {
    crate::llvm_transform::verify_between_passes(module)?;
    let functions: Vec<_> = module.functions().map(|(id, _)| id).collect();
    let mut removed = 0;
    for function in functions {
        removed += eliminate_dead_code_impl(module, function, Removable::Any)?;
    }
    crate::llvm_transform::verify_between_passes(module)?;
    Ok(removed)
}

/// Shared conservative root walk. Analysis users can ignore pure dead users
/// without erasing LCSSA handles that a surrounding pipeline still owns.
pub(super) fn live_instructions(
    module: &Module,
    function: FunctionId,
) -> Result<LiveInstructions, IrError> {
    module.function(function)?;
    Ok(LiveInstructions {
        function,
        known: Default::default(),
        all: Default::default(),
    })
}

/// The instructions of `function` that its roots reach: every live instruction is marked.
fn live_marks(
    module: &Module,
    function: FunctionId,
    removable: Removable,
) -> Result<Marks, IrError> {
    let data = module.function(function)?;
    if data.declaration {
        return Ok(Marks::default());
    }
    let mut work = Vec::new();
    for attachment in data.metadata() {
        work.push(Reference::Metadata(attachment.node));
    }
    for &block in data.blocks() {
        for &id in module.block(block)?.instructions() {
            if !module.instruction_is_removable_if_unused(id)?
                || (removable == Removable::AsStrengthReduction
                    && !strength_reduction_removes(&module.instruction(id)?.opcode))
            {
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
                        if let Some(constant) = value.constant() {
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
    Ok(live)
}

fn eliminate_dead_code_impl(
    module: &mut Module,
    function: FunctionId,
    removable: Removable,
) -> Result<usize, IrError> {
    let live = live_marks(module, function, removable)?;
    let mut dead = Vec::new();
    for &block in module.function(function)?.blocks() {
        dead.extend(
            module
                .block(block)?
                .instructions()
                .iter()
                .copied()
                .filter(|id| !live.contains(id.creation_index())),
        );
    }
    for &id in &dead {
        if let Some(result) = module.instruction(id)?.result {
            let ty = module.value(result)?.ty;
            let undef = module.add_constant_value(ty, Constant::Undef)?;
            module.replace_all_uses(result, undef)?;
        }
    }
    module.erase_instructions(&dead)?;
    Ok(dead.len())
}
