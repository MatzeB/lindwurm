//! Existing-counter descriptions captured before the module borrow is released.
use super::expressions::{Kind, NodeId, Nodes};
use super::*;
use crate::llvm_analysis::recurrence::{Expression, ExpressionData, LoopRecurrences};
use crate::llvm_ir::{Attribute, AttributeKind, Instruction};

pub(super) struct Candidate {
    header: BlockId,
    expression: Expression,
    counter: ExistingCounter,
}
#[derive(Clone, Copy)]
pub(super) struct ExistingCounter {
    pub phi: ValueId,
    pub increment: ValueId,
}
/// An owned expansion snapshot. Capture after finishing recurrence analysis so
/// roots and existing-PHI descriptions use the same term arena and ordering.
/// Do not mutate the described graph before constructing the expander.
pub struct ExpansionInputs {
    pub(super) data: ExpressionData,
    candidates: Vec<Candidate>,
    function: Option<FunctionId>,
}
impl ExpansionInputs {
    /// Consume an analysis, retaining its algebra and eligible source counters.
    pub fn capture(mut analysis: LoopRecurrences<'_>) -> Result<Self, ExpansionError> {
        let module = analysis.module();
        let function = analysis.function();
        let loops = analysis.loop_info();
        let dominance = loops.dominance_info();
        let mut eligible = Vec::new();
        for loop_ in loops.loops() {
            let (Some(preheader), Some(latch)) = (loop_.preheader(), loop_.latch()) else {
                continue;
            };
            let entry = *module
                .block(preheader)?
                .instructions()
                .last()
                .ok_or(IrError::BrokenLink)?;
            for &phi in module.block(loop_.header())?.instructions() {
                let instruction = module.instruction(phi)?;
                if instruction.opcode != Opcode::Phi {
                    break;
                }
                let value = instruction.result.ok_or(IrError::InvalidPhi)?;
                let latch_value = module.block(latch)?.value;
                let mut increment = None;
                let mut agrees = true;
                for incoming in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
                    if input(module, incoming.predecessor)? == latch_value {
                        let next = input(module, incoming.value)?;
                        if increment.is_some_and(|previous| previous != next) {
                            agrees = false;
                        }
                        increment = Some(next);
                    }
                }
                let Some(increment) = increment.filter(|_| agrees) else {
                    continue;
                };
                let mut current = increment;
                let mut plain = false;
                for _ in 0..8 {
                    let ValueKind::Instruction(id) = module.value(current)?.kind else {
                        break;
                    };
                    let update = module.instruction(id)?;
                    let opcode = matches!(update.opcode, Opcode::Add | Opcode::Sub)
                        && update.integer_flags() == Some(IntegerFlags::default());
                    let byte_gep = update.opcode == Opcode::GetElementPtr
                        && update.gep_properties().is_some_and(|p| {
                            p.source_element_type == Type::Integer(8)
                                && !p.inbounds
                                && !p.nuw
                                && !p.nusw
                                && p.inrange.is_none()
                        });
                    if !(opcode || byte_gep) || update.operands().len() != 2 {
                        break;
                    }
                    let step = input(module, update.operands()[1])?;
                    if !dominance.value_available_before(step, entry)? {
                        break;
                    }
                    current = input(module, update.operands()[0])?;
                    if current == value {
                        plain = true;
                        break;
                    }
                }
                if plain {
                    eligible.push((
                        loop_.header(),
                        ExistingCounter {
                            phi: value,
                            increment,
                        },
                    ));
                }
            }
        }
        let mut candidates = Vec::new();
        for (header, counter) in eligible {
            if let Some(expression) = analysis.describe(header, counter.phi)? {
                candidates.push(Candidate {
                    header,
                    expression,
                    counter,
                });
            }
        }
        Ok(Self {
            data: analysis.into_data(),
            candidates,
            function: Some(function),
        })
    }
    pub fn data(&self) -> &ExpressionData {
        &self.data
    }
    /// Algebra-only inputs, for expressions built without LoopRecurrences.
    /// No existing counters are matched; emitted counters still share a cache.
    pub fn from_data(data: ExpressionData) -> Self {
        Self {
            data,
            candidates: Vec::new(),
            function: None,
        }
    }
    pub(super) fn index(
        &self,
        nodes: &mut Nodes,
        e: &InstructionEmitter<'_, '_>,
    ) -> Result<HashMap<NodeId, ExistingCounter>, ExpansionError> {
        if self.function.is_some_and(|f| f != e.function()) {
            return Err(IrError::CrossFunction.into());
        }
        let mut indexed = HashMap::new();
        for candidate in &self.candidates {
            let node = match nodes.project(&candidate.expression, candidate.header, &self.data, e) {
                Ok(node) => node,
                Err(
                    ExpansionError::PointerIndexWidth { .. } | ExpansionError::NonCanonicalLoop(_),
                ) => continue,
                Err(error) => return Err(error),
            };
            let Kind::Counter { start, step, .. } = nodes.node(node).kind else {
                continue;
            };
            let ValueKind::Instruction(phi) = e.module.value(candidate.counter.phi)?.kind else {
                return Err(IrError::InvalidPhi.into());
            };
            let mut safe = true;
            for incoming in e
                .module
                .instruction(phi)?
                .phi_incomings()
                .ok_or(IrError::InvalidPhi)?
            {
                if input(e.module, incoming.predecessor)?
                    == e.module
                        .block(
                            e.placement.loops[&candidate.header]
                                .preheader
                                .ok_or(IrError::InvalidPhi)?,
                        )?
                        .value
                {
                    safe &= dependencies_preserve_definedness(
                        input(e.module, incoming.value)?,
                        start,
                        None,
                        nodes,
                        e.module,
                    )?;
                }
            }
            safe &= dependencies_preserve_definedness(
                candidate.counter.increment,
                step,
                Some(candidate.counter.phi),
                nodes,
                e.module,
            )?;
            if safe {
                indexed.entry(node).or_insert(candidate.counter);
            }
        }
        Ok(indexed)
    }
}
fn input(module: &Module, slot: crate::llvm_ir::OperandId) -> Result<ValueId, IrError> {
    module.operand(slot)?.value.ok_or(IrError::InvalidPhi)
}
fn poison_attributes(attributes: &[Attribute]) -> bool {
    attributes.iter().any(|attribute| {
        matches!(
            attribute.kind(),
            Some(
                AttributeKind::Range
                    | AttributeKind::NonNull
                    | AttributeKind::Alignment
                    | AttributeKind::NoFPClass
            )
        )
    })
}
fn plain_properties(i: &Instruction) -> bool {
    !i.has_poison_generating_flags_or_metadata()
        && i.gep_properties().is_none_or(|p| p.inrange.is_none())
        && i.call_properties().is_none_or(|p| {
            !poison_attributes(&p.return_attributes)
                && p.argument_attributes.iter().all(|a| !poison_attributes(a))
                && p.operand_bundles.is_empty()
        })
}
/// Algebraic descriptions discard poison-generating promises. Reusing their
/// source computation is only sound when it cannot reintroduce such poison.
/// Opaque leaves are already part of the requested expression, so their exact
/// original value (including poison) is retained and is a traversal boundary.
fn dependencies_preserve_definedness(
    value: ValueId,
    root: NodeId,
    boundary: Option<ValueId>,
    nodes: &Nodes,
    module: &Module,
) -> Result<bool, ExpansionError> {
    let mut opaque: HashSet<_> = boundary.into_iter().collect();
    let mut pending = vec![root];
    let mut seen = HashSet::new();
    while let Some(id) = pending.pop() {
        if !seen.insert(id) {
            continue;
        }
        if let Kind::Unknown(value) = nodes.node(id).kind {
            opaque.insert(value);
        }
        pending.extend(nodes.node(id).kind.children());
    }
    let mut pending = vec![value];
    let mut seen = HashSet::new();
    while let Some(value) = pending.pop() {
        if opaque.contains(&value) || !seen.insert(value) {
            continue;
        }
        let value = module.value(value)?;
        match value.kind {
            ValueKind::Instruction(id) => {
                let instruction = module.instruction(id)?;
                if !plain_properties(instruction) {
                    return Ok(false);
                }
                // Freeze guarantees a non-poison result independently of its
                // operand. Other unmodeled producers must remain opaque leaves;
                // their algebraically cancelled result may still be poison.
                if instruction.opcode == Opcode::Freeze {
                    continue;
                }
                let plain_minmax = if instruction.opcode == Opcode::Call {
                    let call = instruction.call_operands().ok_or(IrError::InvalidCall)?;
                    let callee = module.strip_constant_identities(input(module, call.callee)?)?;
                    let name = module.name(callee)?.unwrap_or("");
                    call.arguments.len() == 2
                        && ["llvm.smin.i", "llvm.smax.i", "llvm.umin.i", "llvm.umax.i"]
                            .iter()
                            .any(|prefix| {
                                name.strip_prefix(prefix)
                                    .is_some_and(|bits| bits.parse::<u32>().is_ok())
                            })
                } else {
                    false
                };
                if !plain_minmax
                    && !matches!(
                        instruction.opcode,
                        Opcode::Phi
                            | Opcode::Add
                            | Opcode::Sub
                            | Opcode::Mul
                            | Opcode::And
                            | Opcode::Or
                            | Opcode::Xor
                            | Opcode::Trunc
                            | Opcode::ZExt
                            | Opcode::SExt
                            | Opcode::GetElementPtr
                            | Opcode::PtrToInt
                            | Opcode::IntToPtr
                            | Opcode::BitCast
                            | Opcode::ICmp
                            | Opcode::Select
                    )
                {
                    return Ok(false);
                }
                pending.extend(
                    instruction
                        .operands()
                        .iter()
                        .map(|&slot| input(module, slot))
                        .collect::<Result<Vec<_>, _>>()?,
                );
            }
            // An argument absent from the canonical expression is a cancelled
            // dependency. Its poison must not be reintroduced through a PHI.
            ValueKind::Argument { .. } => return Ok(false),
            ValueKind::Function(id) => {
                let f = module.function(id)?;
                if poison_attributes(f.return_attributes())
                    || (0..f.arguments().len())
                        .any(|index| f.argument_attributes(index).is_some_and(poison_attributes))
                {
                    return Ok(false);
                }
            }
            ValueKind::Constant
                if !matches!(
                    value.constant,
                    Some(Constant::Integer(_) | Constant::Bool(_) | Constant::Null)
                ) =>
            {
                return Ok(false);
            }
            _ => {}
        }
    }
    Ok(true)
}
