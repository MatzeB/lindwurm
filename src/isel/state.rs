//! Plan basic-block state dependencies before instruction selection.
//!
//! Ordinary loads share a base state until an ordered effect or terminator joins their
//! outputs. Pure data operations do not close the group. References are LLVM instructions
//! (their output state), LLVM blocks (their incoming state), or joins of references. This
//! side table does not mutate the LLVM module.
//!
//! A load that `unordered` accepts reads bytes nothing writes: it takes the block's incoming
//! state, and no join waits for its output, so the effects of its block do not order it, while
//! the state keeps it in its block.
use super::Error;
use crate::hash::{HashMap, HashSet};
use crate::llvm_ir::{BlockId, InstructionId, IrError, Module, Opcode, Type};

/// A join of states, identified by its position in `StatePlan::joins`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct JoinId(pub usize);

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum StateRef {
    Block(BlockId),
    Instruction(InstructionId),
    Join(JoinId),
}

#[derive(Debug, Default)]
pub struct StatePlan {
    pub inputs: HashMap<InstructionId, StateRef>,
    pub independent: HashSet<InstructionId>,
    pub transparent: HashSet<InstructionId>,
    /// State immediately before control transfer.
    pub ends: HashMap<BlockId, StateRef>,
    pub previous: HashMap<InstructionId, Option<InstructionId>>,
    /// The block and inputs of each join.
    pub joins: Vec<(BlockId, Vec<StateRef>)>,
}

/// Ordered effects, including unsupported ones which must not disappear.
pub fn opcode_needs_state(opcode: Opcode) -> bool {
    matches!(
        opcode,
        Opcode::Call
            | Opcode::Invoke
            | Opcode::CallBr
            | Opcode::Load
            | Opcode::Store
            | Opcode::SDiv
            | Opcode::SRem
            | Opcode::UDiv
            | Opcode::URem
            | Opcode::VAArg
            | Opcode::CmpXchg
            | Opcode::AtomicRmw
            | Opcode::Fence
            | Opcode::CatchPad
            | Opcode::CleanupPad
    )
}

pub fn is_parallel_load(module: &Module, instruction: InstructionId) -> Result<bool, IrError> {
    let data = module.instruction(instruction)?;
    if data.opcode != Opcode::Load {
        return Ok(false);
    }
    let Some(memory) = data.memory_properties() else {
        return Ok(false);
    };
    let pointer = module
        .operand(data.operands()[0])?
        .value
        .ok_or(IrError::BrokenLink)?;
    Ok(!memory.volatile
        && memory.atomic.is_none()
        && matches!(
            module.value_type(pointer)?,
            Type::Pointer { address_space: 0 }
        ))
}

/// An explicit allowlist prevents a newly introduced effectful opcode from silently
/// becoming transparent to memory ordering.
fn is_pure(opcode: Opcode) -> bool {
    opcode.is_binary_operator()
        || opcode.is_cast()
        || matches!(
            opcode,
            Opcode::Alloca
                | Opcode::ICmp
                | Opcode::FCmp
                | Opcode::ExtractElement
                | Opcode::ExtractValue
                | Opcode::FNeg
                | Opcode::Freeze
                | Opcode::GetElementPtr
                | Opcode::InsertElement
                | Opcode::InsertValue
                | Opcode::LandingPad
                | Opcode::Phi
                | Opcode::PtrAdd
                | Opcode::Select
                | Opcode::ShuffleVector
        )
}

/// What the plan asks of each instruction beyond the defaults.
pub struct PlanPolicy<'a> {
    pub parallel_loads: bool,
    pub independent: &'a dyn Fn(InstructionId) -> bool,
    pub unordered: &'a dyn Fn(InstructionId) -> bool,
    pub transparent: &'a dyn Fn(InstructionId) -> bool,
    pub parallel_read: &'a dyn Fn(InstructionId) -> bool,
    pub extra_ordered: &'a dyn Fn(InstructionId) -> bool,
}

impl StatePlan {
    fn flush(&mut self, block: BlockId, base: StateRef, pending: &[StateRef]) -> StateRef {
        match pending {
            [] => base,
            [only] => *only,
            _ => {
                self.joins.push((block, pending.to_vec()));
                StateRef::Join(JoinId(self.joins.len() - 1))
            }
        }
    }
}

/// Linear-time plan; unknown effects are an error.
pub fn compute_state_plan(
    module: &Module,
    blocks: &[BlockId],
    policy: &PlanPolicy<'_>,
) -> Result<StatePlan, Error> {
    let mut plan = StatePlan::default();
    for &block in blocks {
        let mut base = StateRef::Block(block);
        let mut pending: Vec<StateRef> = Vec::new();
        let mut previous = None;
        for &instruction in module.block(block)?.instructions() {
            let opcode = module.instruction(instruction)?.opcode;
            plan.previous.insert(instruction, previous);
            let ordered = opcode_needs_state(opcode) || (policy.extra_ordered)(instruction);
            if opcode.is_terminator() {
                let state = plan.flush(block, base, &pending);
                plan.inputs.insert(instruction, state);
                plan.ends.insert(block, state);
            } else if (policy.transparent)(instruction) {
                plan.transparent.insert(instruction);
            } else if (policy.independent)(instruction) {
                plan.independent.insert(instruction);
            } else if is_parallel_load(module, instruction)? && (policy.unordered)(instruction) {
                // It reads at the block's incoming state, and nothing waits for its output: no
                // effect of the block orders it.
                plan.inputs.insert(instruction, StateRef::Block(block));
            } else if policy.parallel_loads
                && (is_parallel_load(module, instruction)? || (policy.parallel_read)(instruction))
            {
                plan.inputs.insert(instruction, base);
                pending.push(StateRef::Instruction(instruction));
            } else if ordered {
                let state = plan.flush(block, base, &pending);
                plan.inputs.insert(instruction, state);
                base = StateRef::Instruction(instruction);
                pending.clear();
            } else if !is_pure(opcode) {
                return Err(Error::Unsupported(format!(
                    "no state classification for {opcode:?}"
                )));
            }
            if ordered {
                previous = Some(instruction);
            }
        }
        assert!(
            plan.ends.contains_key(&block),
            "State planning requires a block terminator"
        );
    }
    Ok(plan)
}
