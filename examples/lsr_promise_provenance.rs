//! Audit retained source instructions by native identity, not assembly names.
use llparse::hash::{HashMap, HashSet};
use llparse::llvm_ir::{
    BlockId, Constant, FunctionId, IcmpPredicate, InstructionData, InstructionId, IrError,
    MetadataAttachment, Module, Opcode, OperandId, OperandOwner, Type, ValueId, ValueKind,
};
use llparse::{llvm_parse, llvm_print, llvm_transform};
use num_bigint::BigInt;

#[derive(Clone, Debug, PartialEq, Eq)]
enum ConstantInteger {
    Literal(u32, BigInt),
    Counter {
        bits: u32,
        header: BlockId,
        entry: BlockId,
        latch: BlockId,
        start: BigInt,
        step: BigInt,
    },
}
fn literal(module: &Module, value: ValueId) -> Result<Option<BigInt>, IrError> {
    Ok(match &module.value(value)?.constant {
        Some(Constant::Integer(value)) => Some(value.to_bigint()),
        Some(Constant::Bool(value)) => Some(BigInt::from(u8::from(*value))),
        _ => None,
    })
}
fn modulo(value: BigInt, bits: u32) -> BigInt {
    let modulus = BigInt::from(1) << bits;
    ((value % &modulus) + &modulus) % modulus
}
// A value view at the same program point, not an unqualified algebraic
// equivalence proof. The original constant recurrence may have promises: its
// description holds whenever that original value is defined. A replacement
// must be entirely plain, with no opaque/undef/freeze dependencies. Exact
// header and incoming-edge identities align iteration phases. Callers also
// require the original consuming instruction, properties and parent block.
fn constant_integer(
    module: &Module,
    value: ValueId,
    plain: bool,
    depth: usize,
) -> Result<Option<ConstantInteger>, IrError> {
    if depth > 16 {
        return Ok(None);
    }
    let Type::Integer(bits) = *module.value_type(value)? else {
        return Ok(None);
    };
    if let Some(number) = literal(module, value)? {
        return Ok(Some(ConstantInteger::Literal(bits, modulo(number, bits))));
    }
    let ValueKind::Instruction(id) = module.value(value)?.kind else {
        return Ok(None);
    };
    let instruction = module.instruction(id)?;
    if !instruction.metadata().is_empty() {
        return Ok(None);
    }
    let operands = inputs(module, id)?;
    if matches!(instruction.opcode, Opcode::Add | Opcode::Sub)
        && instruction.integer_flags() == Some(Default::default())
        && operands.len() == 2
    {
        let Some(mut offset) = literal(module, operands[1])? else {
            return Ok(None);
        };
        if instruction.opcode == Opcode::Sub {
            offset = -offset;
        }
        return Ok(
            constant_integer(module, operands[0], plain, depth + 1)?.map(|mut shape| {
                let start = match &mut shape {
                    ConstantInteger::Literal(_, start) | ConstantInteger::Counter { start, .. } => {
                        start
                    }
                };
                *start = modulo(start.clone() + offset, bits);
                shape
            }),
        );
    }
    if instruction.opcode != Opcode::Phi || operands.len() != 4 {
        return Ok(None);
    }
    for (back, initial) in [(0, 2), (2, 0)] {
        let Some(start) = literal(module, operands[initial])? else {
            continue;
        };
        let ValueKind::Instruction(update_id) = module.value(operands[back])?.kind else {
            continue;
        };
        let update = module.instruction(update_id)?;
        if update.opcode != Opcode::Add
            || update.operands().len() != 2
            || !update.metadata().is_empty()
            || (plain && update.integer_flags() != Some(Default::default()))
        {
            continue;
        }
        let update_inputs = inputs(module, update_id)?;
        if update_inputs[0] != value {
            continue;
        }
        let Some(step) = literal(module, update_inputs[1])? else {
            continue;
        };
        let (ValueKind::Block(entry), ValueKind::Block(latch)) = (
            module.value(operands[initial + 1])?.kind,
            module.value(operands[back + 1])?.kind,
        ) else {
            continue;
        };
        if entry == latch {
            continue;
        }
        return Ok(Some(ConstantInteger::Counter {
            bits,
            header: instruction.parent,
            entry,
            latch,
            start: modulo(start, bits),
            step: modulo(step, bits),
        }));
    }
    Ok(None)
}

struct Source {
    opcode: Opcode,
    data: InstructionData,
    metadata: Vec<MetadataAttachment>,
    inputs: Vec<ValueId>,
    constant_inputs: Vec<Option<ConstantInteger>>,
    uses: HashSet<OperandId>,
    use_sites: HashSet<(OperandOwner, usize)>,
    result_type: Option<Type>,
    parent: BlockId,
    block_index: usize,
    position: usize,
}
struct Leaf {
    ty: Type,
    kind: ValueKind,
    constant: Option<Constant>,
}
struct Snapshot {
    instructions: HashMap<InstructionId, Source>,
    leaves: HashMap<ValueId, Leaf>,
    blocks: HashSet<BlockId>,
}
type PhiInput = (ValueId, BlockId, (OperandOwner, usize));
fn inputs(module: &Module, id: InstructionId) -> Result<Vec<ValueId>, IrError> {
    module
        .instruction(id)?
        .operands()
        .iter()
        .map(|&slot| module.operand(slot)?.value.ok_or(IrError::BrokenLink))
        .collect()
}
impl Snapshot {
    fn capture(module: &Module, function: FunctionId) -> Result<Self, IrError> {
        let blocks: HashSet<_> = module
            .function(function)?
            .blocks()
            .iter()
            .copied()
            .collect();
        let mut instructions = HashMap::default();
        let mut leaves = HashMap::default();
        for (block_index, &block) in module.function(function)?.blocks().iter().enumerate() {
            for (position, &id) in module.block(block)?.instructions().iter().enumerate() {
                let inst = module.instruction(id)?;
                let operands = inputs(module, id)?;
                let constant_inputs = operands
                    .iter()
                    .map(|&value| constant_integer(module, value, false, 0))
                    .collect::<Result<_, _>>()?;
                for &value in &operands {
                    let data = module.value(value)?;
                    let ty = module.value_type(value)?;
                    if !matches!(data.kind, ValueKind::Instruction(_)) {
                        leaves.entry(value).or_insert_with(|| Leaf {
                            ty: ty.clone(),
                            kind: data.kind,
                            constant: data.constant.clone(),
                        });
                    }
                }
                instructions.insert(
                    id,
                    Source {
                        opcode: inst.opcode,
                        data: inst.data().clone(),
                        metadata: inst.metadata().to_vec(),
                        inputs: operands,
                        constant_inputs,
                        uses: inst
                            .result
                            .map(|value| {
                                module
                                    .value(value)
                                    .map(|v| v.uses().iter().copied().collect())
                            })
                            .transpose()?
                            .unwrap_or_default(),
                        use_sites: inst
                            .result
                            .map(|value| {
                                module
                                    .value(value)?
                                    .uses()
                                    .iter()
                                    .map(|&slot| {
                                        let operand = module.operand(slot)?;
                                        Ok((operand.owner, operand.index))
                                    })
                                    .collect::<Result<HashSet<_>, IrError>>()
                            })
                            .transpose()?
                            .unwrap_or_default(),
                        result_type: inst
                            .result
                            .map(|value| module.value_type(value).cloned())
                            .transpose()?,
                        parent: block,
                        block_index,
                        position,
                    },
                );
            }
        }
        Ok(Self {
            instructions,
            leaves,
            blocks,
        })
    }
    // Loop preparation may put an empty forwarding block on an existing edge.
    // Accept only new, single-predecessor, unconditional forwarding blocks.
    fn original_predecessor(
        &self,
        module: &Module,
        mut block: BlockId,
    ) -> Result<Option<BlockId>, IrError> {
        let mut seen = HashSet::default();
        while !self.blocks.contains(&block) {
            if !seen.insert(block) {
                return Ok(None);
            }
            let instructions = module.block(block)?.instructions();
            if instructions.len() != 1
                || module.instruction(instructions[0])?.opcode != Opcode::Br
                || module.successors(block)?.len() != 1
            {
                return Ok(None);
            }
            let predecessors = module.predecessors(block)?;
            if predecessors.len() != 1 {
                return Ok(None);
            }
            block = predecessors[0];
        }
        Ok(Some(block))
    }
    fn same_properties(&self, module: &Module, id: InstructionId) -> Result<bool, IrError> {
        let Some(source) = self.instructions.get(&id) else {
            return Ok(false);
        };
        let inst = module.instruction(id)?;
        Ok(source.opcode == inst.opcode
            && source.data == *inst.data()
            && source.metadata == inst.metadata()
            && source.result_type
                == inst
                    .result
                    .map(|value| module.value_type(value).cloned())
                    .transpose()?)
    }
    fn uses_equivalent(&self, module: &Module, id: InstructionId) -> Result<bool, IrError> {
        let Some(source) = self.instructions.get(&id) else {
            return Ok(false);
        };
        let Some(value) = module.instruction(id)?.result else {
            return Ok(false);
        };
        let mut remaining = source.use_sites.clone();
        for &slot in module.value(value)?.uses() {
            let operand = module.operand(slot)?;
            if remaining.remove(&(operand.owner, operand.index)) {
                continue;
            }
            let OperandOwner::Instruction(user) = operand.owner else {
                return Ok(false);
            };
            let Some(old) = self.instructions.get(&user) else {
                return Ok(false);
            };
            let current = module.instruction(user)?;
            if operand.index > 1
                || current.opcode != Opcode::ICmp
                || !current
                    .icmp_properties()
                    .is_some_and(|p| matches!(p.predicate, IcmpPredicate::Eq | IcmpPredicate::Ne))
                || !self.same_properties(module, user)?
                || old.inputs.iter().rev().copied().collect::<Vec<_>>() != inputs(module, user)?
                || !remaining.remove(&(operand.owner, 1 - operand.index))
            {
                return Ok(false);
            }
        }
        Ok(remaining.is_empty())
    }
    fn uses_subset(&self, module: &Module, id: InstructionId) -> Result<bool, IrError> {
        let Some(source) = self.instructions.get(&id) else {
            return Ok(false);
        };
        let Some(value) = module.instruction(id)?.result else {
            return Ok(false);
        };
        for &slot in module.value(value)?.uses() {
            let operand = module.operand(slot)?;
            if !source.use_sites.contains(&(operand.owner, operand.index)) {
                return Ok(false);
            }
        }
        Ok(true)
    }
    // Expand only newly inserted, effect-free PHI/branch exit collectors. A
    // carrier has exactly one consumer, so forwarding cannot introduce a new
    // observation. Keep the actual leaf use site as well as its original edge.
    fn expand_phi_input(
        &self,
        module: &Module,
        destination: BlockId,
        incoming: PhiInput,
        seen: &mut HashSet<BlockId>,
    ) -> Result<Option<Vec<PhiInput>>, IrError> {
        let (value, block, site) = incoming;
        if !module.successors(block)?.contains(&destination) {
            return Ok(None);
        }
        if self.blocks.contains(&block) {
            return Ok(Some(vec![(value, block, site)]));
        }
        if !seen.insert(block) {
            return Ok(None);
        }
        let instructions = module.block(block)?.instructions();
        let Some((&branch, phis)) = instructions.split_last() else {
            return Ok(None);
        };
        if module.instruction(branch)?.opcode != Opcode::Br
            || module.successors(block)? != [destination]
            || !module.instruction(branch)?.metadata().is_empty()
        {
            return Ok(None);
        }
        for &id in phis {
            let inst = module.instruction(id)?;
            if inst.data() != &InstructionData::Phi(Default::default())
                || !inst.metadata().is_empty()
            {
                return Ok(None);
            }
        }
        let mut result = Vec::new();
        if let ValueKind::Instruction(id) = module.value(value)?.kind
            && module.instruction(id)?.parent == block
        {
            if !phis.contains(&id) || module.value(value)?.uses().len() != 1 {
                return Ok(None);
            }
            for (index, pair) in inputs(module, id)?.chunks_exact(2).enumerate() {
                let ValueKind::Block(predecessor) = module.value(pair[1])?.kind else {
                    return Ok(None);
                };
                let Some(leaves) = self.expand_phi_input(
                    module,
                    block,
                    (
                        pair[0],
                        predecessor,
                        (OperandOwner::Instruction(id), index * 2),
                    ),
                    seen,
                )?
                else {
                    return Ok(None);
                };
                result.extend(leaves);
            }
        } else {
            let predecessors = module.predecessors(block)?;
            if predecessors.len() != 1 {
                return Ok(None);
            }
            let Some(leaves) =
                self.expand_phi_input(module, block, (value, predecessors[0], site), seen)?
            else {
                return Ok(None);
            };
            result.extend(leaves);
        }
        seen.remove(&block);
        Ok(Some(result))
    }
    fn transported_phi_inputs(
        &self,
        module: &Module,
        id: InstructionId,
    ) -> Result<Option<Vec<PhiInput>>, IrError> {
        let inst = module.instruction(id)?;
        let mut result = Vec::new();
        for (index, pair) in inputs(module, id)?.chunks_exact(2).enumerate() {
            let ValueKind::Block(block) = module.value(pair[1])?.kind else {
                return Ok(None);
            };
            let Some(leaves) = self.expand_phi_input(
                module,
                inst.parent,
                (pair[0], block, (OperandOwner::Instruction(id), index * 2)),
                &mut HashSet::default(),
            )?
            else {
                return Ok(None);
            };
            result.extend(leaves);
        }
        Ok(Some(result))
    }
    fn original_phi_inputs(&self, source: &Source) -> Option<HashMap<BlockId, (ValueId, usize)>> {
        let mut result = HashMap::default();
        for (index, pair) in source.inputs.chunks_exact(2).enumerate() {
            let ValueKind::Block(block) = self.leaves.get(&pair[1])?.kind else {
                return None;
            };
            if result.insert(block, (pair[0], index * 2)).is_some() {
                return None; // Parallel edges need another proof.
            }
        }
        Some(result)
    }
    fn uses_equivalent_through_phi_transport(
        &self,
        module: &Module,
        id: InstructionId,
    ) -> Result<bool, IrError> {
        let Some(source) = self.instructions.get(&id) else {
            return Ok(false);
        };
        let Some(value) = module.instruction(id)?.result else {
            return Ok(false);
        };
        let mut aliases = HashMap::default();
        for (&phi, old) in &self.instructions {
            if old.opcode != Opcode::Phi
                || module.instruction(phi).is_err()
                || !self.same_properties(module, phi)?
                || module.instruction(phi)?.parent != old.parent
            {
                continue;
            }
            let (Some(mut original), Some(current)) = (
                self.original_phi_inputs(old),
                self.transported_phi_inputs(module, phi)?,
            ) else {
                continue;
            };
            let mut candidate = Vec::new();
            for (incoming, predecessor, site) in current {
                let Some((before, index)) = original.remove(&predecessor) else {
                    break;
                };
                if before != incoming {
                    break;
                }
                candidate.push((site, (OperandOwner::Instruction(phi), index)));
            }
            if original.is_empty() && candidate.len() == old.inputs.len() / 2 {
                aliases.extend(candidate);
            }
        }
        let mut remaining = source.use_sites.clone();
        for &slot in module.value(value)?.uses() {
            let operand = module.operand(slot)?;
            let site = (operand.owner, operand.index);
            let OperandOwner::Instruction(user) = operand.owner else {
                return Ok(false);
            };
            if module.instruction(user)?.opcode == Opcode::Phi {
                if !aliases
                    .get(&site)
                    .is_some_and(|original| remaining.remove(original))
                {
                    return Ok(false);
                }
            } else if !self.same_properties(module, user)? {
                return Ok(false);
            } else if !remaining.remove(&site) {
                let Some(old) = self.instructions.get(&user) else {
                    return Ok(false);
                };
                if operand.index > 1
                    || !self.same_properties(module, user)?
                    || !module
                        .instruction(user)?
                        .icmp_properties()
                        .is_some_and(|p| {
                            matches!(p.predicate, IcmpPredicate::Eq | IcmpPredicate::Ne)
                        })
                    || old.inputs.iter().rev().copied().collect::<Vec<_>>() != inputs(module, user)?
                    || !remaining.remove(&(operand.owner, 1 - operand.index))
                {
                    return Ok(false);
                }
            }
        }
        Ok(remaining.is_empty())
    }
    fn constant_inputs_equivalent(
        &self,
        module: &Module,
        id: InstructionId,
    ) -> Result<bool, IrError> {
        let Some(source) = self.instructions.get(&id) else {
            return Ok(false);
        };
        let now = inputs(module, id)?;
        if source.inputs.len() != now.len() {
            return Ok(false);
        }
        for (index, value) in now.into_iter().enumerate() {
            if source.inputs[index] == value && self.dependencies_unchanged(module, value)? {
                continue;
            }
            let Some(old) = &source.constant_inputs[index] else {
                return Ok(false);
            };
            let mut current = constant_integer(module, value, true, 0)?;
            if let Some(ConstantInteger::Counter { entry, latch, .. }) = &mut current {
                let (Some(pre), Some(back)) = (
                    self.original_predecessor(module, *entry)?,
                    self.original_predecessor(module, *latch)?,
                ) else {
                    return Ok(false);
                };
                *entry = pre;
                *latch = back;
            }
            if current.as_ref() != Some(old) {
                return Ok(false);
            }
        }
        Ok(true)
    }
    fn dependencies_unchanged(&self, module: &Module, root: ValueId) -> Result<bool, IrError> {
        Ok(self.dependency_difference(module, root)?.is_none())
    }
    fn dependency_difference(
        &self,
        module: &Module,
        root: ValueId,
    ) -> Result<Option<String>, IrError> {
        self.dependency_difference_with_transport(module, root, false)
    }
    fn dependency_difference_with_transport(
        &self,
        module: &Module,
        root: ValueId,
        transport: bool,
    ) -> Result<Option<String>, IrError> {
        let mut pending = vec![root];
        let mut seen = HashSet::default();
        while let Some(value) = pending.pop() {
            if !seen.insert(value) {
                continue;
            }
            let current = module.value(value)?;
            let current_type = module.value_type(value)?;
            let ValueKind::Instruction(id) = current.kind else {
                if !self.leaves.get(&value).is_some_and(|old| {
                    old.ty == *current_type
                        && old.kind == current.kind
                        && old.constant == current.constant
                }) {
                    return Ok(Some(format!("leaf {value:?} changed")));
                }
                continue;
            };
            if !self.same_properties(module, id)? {
                return Ok(Some(format!(
                    "properties of {id:?} changed or instruction is new"
                )));
            }
            let old = &self.instructions[&id];
            let now = inputs(module, id)?;
            let location = format!("{:?} at {}:{}", old.opcode, old.block_index, old.position);
            if old.opcode == Opcode::Phi && transport {
                let (Some(mut original), Some(current)) = (
                    self.original_phi_inputs(old),
                    self.transported_phi_inputs(module, id)?,
                ) else {
                    return Ok(Some(format!("{location} transport is not transparent")));
                };
                if module.instruction(id)?.parent != old.parent {
                    return Ok(Some(format!("{location} moved")));
                }
                for (incoming, block, _) in current {
                    if original.remove(&block).map(|(v, _)| v) != Some(incoming) {
                        return Ok(Some(format!("{location} transported incoming changed")));
                    }
                    pending.push(incoming);
                }
                if !original.is_empty() {
                    return Ok(Some(format!("{location} lost incoming edges")));
                }
            } else if old.opcode == Opcode::Phi {
                if old.inputs.len() != now.len() {
                    return Ok(Some(format!("{location} incoming count changed")));
                }
                let mut original = HashMap::default();
                for pair in old.inputs.chunks_exact(2) {
                    let Some(leaf) = self.leaves.get(&pair[1]) else {
                        return Ok(Some(format!("{location} original incoming block missing")));
                    };
                    let ValueKind::Block(block) = leaf.kind else {
                        return Ok(Some(format!("{location} original incoming is not a block")));
                    };
                    // Parallel incoming edges require a separate proof.
                    if original.insert(block, pair[0]).is_some() {
                        return Ok(Some(format!("{location} has parallel incoming edges")));
                    }
                }
                for pair in now.chunks_exact(2) {
                    let ValueKind::Block(block) = module.value(pair[1])?.kind else {
                        return Ok(Some(format!("{location} current incoming is not a block")));
                    };
                    let Some(block) = self.original_predecessor(module, block)? else {
                        return Ok(Some(format!(
                            "{location} incoming predecessor is not mapped"
                        )));
                    };
                    let before = original.remove(&block);
                    if before != Some(pair[0]) {
                        return Ok(Some(format!(
                            "{location} incoming value changed: {before:?} -> {:?}",
                            pair[0]
                        )));
                    }
                    pending.push(pair[0]);
                }
                if !original.is_empty() {
                    return Ok(Some(format!("{location} lost incoming edges")));
                }
            } else {
                if old.inputs != now {
                    return Ok(Some(format!(
                        "{location} inputs changed: {:?} -> {now:?}",
                        old.inputs
                    )));
                }
                pending.extend(now);
            }
        }
        Ok(None)
    }
}
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut args: Vec<_> = std::env::args().skip(1).collect();
    let explain = args.first().is_some_and(|a| a == "--explain-dependencies");
    if explain {
        args.remove(0);
    }
    let [path, selected, output] = args.as_slice() else {
        return Err(
            "usage: lsr_promise_provenance [--explain-dependencies] INPUT FUNCTION OUTPUT.ll"
                .into(),
        );
    };
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(path)?)?;
    let function = module
        .functions()
        .find(|(_, f)| module.name_str(f.value).ok().flatten() == Some(selected))
        .map(|(id, _)| id)
        .ok_or("unknown function")?;
    let snapshot = Snapshot::capture(&module, function)?;
    let layout = llparse::llvm_ir::DataLayout::for_module_with_default(
        &module,
        llvm_transform::x86_default_data_layout(),
    );
    // This is the driver's first transformation for functions with loops.
    // Keep the original snapshot too: a typed GEP's byte lowering is not an
    // unchanged dependency graph, but it is a separately checked preparation
    // step. Never report this second baseline as original-input preservation.
    if !module.loop_info(function)?.loops().is_empty() {
        llvm_transform::lower_scalar_geps(&mut module, function, &layout)?;
    }
    let after_gep_lowering = Snapshot::capture(&module, function)?;
    llvm_transform::x86_strength_reduce_with_layout(&mut module, function, &layout)?;
    module.verify()?;
    std::fs::write(output, llvm_print::print_module(&module)?)?;
    println!("{{\"instructions\":[");
    let mut separator = "";
    for (block_index, &block) in module.function(function)?.blocks().iter().enumerate() {
        for (position, &id) in module.block(block)?.instructions().iter().enumerate() {
            let inst = module.instruction(id)?;
            if !inst.has_poison_generating_flags() {
                continue;
            }
            let source = snapshot.instructions.get(&id);
            let uses_unchanged = if let (Some(source), Some(value)) = (source, inst.result) {
                source.uses == module.value(value)?.uses().iter().copied().collect()
            } else {
                false
            };
            if explain && let Some(value) = inst.result {
                for (label, baseline) in
                    [("original", &snapshot), ("after GEP", &after_gep_lowering)]
                {
                    if let Some(reason) = baseline.dependency_difference(&module, value)? {
                        eprintln!("{block_index}:{position} {label} dependency: {reason}");
                    }
                }
                if !snapshot.uses_equivalent(&module, id)? {
                    let mut before: Vec<_> = source
                        .into_iter()
                        .flat_map(|s| &s.use_sites)
                        .map(|&(owner, index)| {
                            if let OperandOwner::Instruction(user) = owner
                                && let Some(s) = snapshot.instructions.get(&user)
                            {
                                format!(
                                    "{:?} at {}:{} operand {index}",
                                    s.opcode, s.block_index, s.position
                                )
                            } else {
                                format!("{owner:?} operand {index}")
                            }
                        })
                        .collect();
                    let mut after = Vec::new();
                    for &slot in module.value(value)?.uses() {
                        let operand = module.operand(slot)?;
                        if let OperandOwner::Instruction(user) = operand.owner {
                            let instruction = module.instruction(user)?;
                            let b = module
                                .function(function)?
                                .blocks()
                                .iter()
                                .position(|&b| b == instruction.parent)
                                .ok_or(IrError::BrokenLink)?;
                            let p = module
                                .block(instruction.parent)?
                                .instructions()
                                .iter()
                                .position(|&i| i == user)
                                .ok_or(IrError::BrokenLink)?;
                            after.push(format!(
                                "{:?} at {b}:{p} operand {}",
                                instruction.opcode, operand.index
                            ));
                        } else {
                            after.push(format!("{:?} operand {}", operand.owner, operand.index));
                        }
                    }
                    before.sort();
                    after.sort();
                    eprintln!(
                        "{block_index}:{position} original uses: {before:?}\n{block_index}:{position} current uses: {after:?}"
                    );
                }
            }
            println!(
                "{separator}{{\"block\":{block_index},\"position\":{position},\"original_instruction\":{},\"properties_unchanged\":{},\"inputs_unchanged\":{},\"uses_unchanged\":{},\"uses_equivalent\":{},\"dependencies_unchanged\":{},\"dependencies_after_gep_lowering_unchanged\":{},\"uses_equivalent_through_phi_transport\":{},\"dependencies_after_gep_and_phi_transport_equivalent\":{},\"same_block\":{},\"same_position\":{},\"uses_subset\":{},\"constant_inputs_equivalent\":{}}}",
                source.is_some(),
                snapshot.same_properties(&module, id)?,
                source.is_some_and(|s| inputs(&module, id).is_ok_and(|now| s.inputs == now)),
                uses_unchanged,
                snapshot.uses_equivalent(&module, id)?,
                inst.result
                    .map(|value| snapshot.dependencies_unchanged(&module, value))
                    .transpose()?
                    .unwrap_or(false),
                inst.result
                    .map(|value| after_gep_lowering.dependencies_unchanged(&module, value))
                    .transpose()?
                    .unwrap_or(false),
                snapshot.uses_equivalent_through_phi_transport(&module, id)?,
                inst.result
                    .map(|value| after_gep_lowering
                        .dependency_difference_with_transport(&module, value, true))
                    .transpose()?
                    .is_some_and(|difference| difference.is_none()),
                source.is_some_and(|s| s.parent == block),
                source.is_some_and(|s| s.parent == block && s.position == position),
                snapshot.uses_subset(&module, id)?,
                snapshot.constant_inputs_equivalent(&module, id)?
            );
            separator = ",";
        }
    }
    println!("]}}");
    Ok(())
}
fn main() {
    if let Err(error) = run() {
        eprintln!("{error}");
        std::process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use llparse::llvm_ir::IntegerFlags;
    const INPUT: &str = "define i32 @f(i32 %start, i32 %end) {
entry: br label %loop
loop:
 %i = phi i32 [%start, %entry], [%next, %loop]
 %next = add nsw i32 %i, 1
 %done = icmp eq i32 %next, %end
 br i1 %done, label %exit, label %loop
exit: ret i32 %next
}";
    fn setup(source: &str) -> (Module, Snapshot, FunctionId) {
        let module = llvm_parse::parse_module(source).unwrap();
        let function = module.functions().next().unwrap().0;
        let snapshot = Snapshot::capture(&module, function).unwrap();
        (module, snapshot, function)
    }
    fn named(module: &Module, function: FunctionId, name: &str) -> InstructionId {
        module
            .function(function)
            .unwrap()
            .blocks()
            .iter()
            .flat_map(|&block| module.block(block).unwrap().instructions().iter().copied())
            .find(|&id| {
                module
                    .instruction(id)
                    .unwrap()
                    .result
                    .is_some_and(|value| module.name(value).unwrap() == Some(name))
            })
            .unwrap()
    }
    #[test]
    fn unchanged_cycles_and_source_uses_are_recognized() {
        let (module, snapshot, function) = setup(INPUT);
        let root = named(&module, function, "next");
        assert!(snapshot.same_properties(&module, root).unwrap());
        assert!(
            snapshot
                .dependencies_unchanged(&module, module.instruction(root).unwrap().result.unwrap())
                .unwrap()
        );
        assert!(snapshot.uses_equivalent(&module, root).unwrap());
    }
    #[test]
    fn strengthened_or_removed_promises_are_not_preservation() {
        for flags in [
            IntegerFlags::default(),
            IntegerFlags {
                nsw: true,
                nuw: true,
                ..Default::default()
            },
        ] {
            let (mut module, snapshot, function) = setup(INPUT);
            let root = named(&module, function, "next");
            module.set_integer_flags(root, flags).unwrap();
            assert!(!snapshot.same_properties(&module, root).unwrap());
        }
    }
    #[test]
    fn changed_phi_inputs_are_not_hidden_by_retained_root_identity() {
        let (mut module, snapshot, function) = setup(INPUT);
        let root = named(&module, function, "next");
        let phi = named(&module, function, "i");
        let slot = module.instruction(phi).unwrap().operands()[0];
        let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
        module.set_operand(slot, zero).unwrap();
        module.verify().unwrap();
        assert!(snapshot.same_properties(&module, root).unwrap());
        assert!(
            !snapshot
                .dependencies_unchanged(&module, module.instruction(root).unwrap().result.unwrap())
                .unwrap()
        );
    }
    #[test]
    fn new_users_are_not_hidden_by_retained_root_identity() {
        let (mut module, snapshot, function) = setup(INPUT);
        let root = named(&module, function, "next");
        let exit = *module.function(function).unwrap().blocks().last().unwrap();
        let ret = module.block(exit).unwrap().instructions()[0];
        let user = module
            .insert_instruction_before(ret, Opcode::Freeze, Some((Type::Integer(32), None)), 1)
            .unwrap();
        module
            .set_operand(
                module.instruction(user).unwrap().operands()[0],
                module.instruction(root).unwrap().result.unwrap(),
            )
            .unwrap();
        module.verify().unwrap();
        assert!(!snapshot.uses_equivalent(&module, root).unwrap());
    }
    #[test]
    fn only_symmetric_compare_operand_swaps_preserve_use_sites() {
        for predicate in ["eq", "ne", "ult"] {
            let (mut module, snapshot, function) =
                setup(&INPUT.replace("icmp eq", &format!("icmp {predicate}")));
            let root = named(&module, function, "next");
            let compare = named(&module, function, "done");
            let slots = module.instruction(compare).unwrap().operands().to_vec();
            let a = module.operand(slots[0]).unwrap().value.unwrap();
            let b = module.operand(slots[1]).unwrap().value.unwrap();
            module
                .set_operands(&[(slots[0], b), (slots[1], a)])
                .unwrap();
            module.verify().unwrap();
            assert_eq!(
                snapshot.uses_equivalent(&module, root).unwrap(),
                predicate != "ult"
            );
        }
    }
    #[test]
    fn changed_direct_inputs_are_not_preservation() {
        let (mut module, snapshot, function) = setup(INPUT);
        let root = named(&module, function, "next");
        let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
        module
            .set_operand(module.instruction(root).unwrap().operands()[1], two)
            .unwrap();
        module.verify().unwrap();
        assert!(
            !snapshot
                .dependencies_unchanged(&module, module.instruction(root).unwrap().result.unwrap())
                .unwrap()
        );
    }

    const FACTORED_EXIT: &str = "define i8 @f(i8 %start, i8 %end, i1 %enter) {
entry: br i1 %enter, label %head, label %exit
head:
 %i = phi i8 [%start, %entry], [%next, %latch]
 %done = icmp eq i8 %i, %end
 br i1 %done, label %exit, label %latch
latch:
 %next = add nsw i8 %i, 1
 %last = icmp eq i8 %next, %end
 br i1 %last, label %exit, label %head
exit:
 %result = phi i8 [%start, %entry], [%i, %head], [%next, %latch]
 %observed = add nsw i8 %result, 1
 ret i8 %observed
}";

    fn factor_exit() -> (Module, Snapshot, FunctionId, BlockId) {
        let (mut module, snapshot, function) = setup(FACTORED_EXIT);
        let header = module
            .instruction(named(&module, function, "i"))
            .unwrap()
            .parent;
        let added = llvm_transform::simplify_loop(&mut module, header)
            .unwrap()
            .unwrap();
        assert_eq!(added.len(), 2); // A preheader and the shared exit collector.
        let carrier = *added
            .iter()
            .find(|&&block| {
                module
                    .instruction(module.block(block).unwrap().instructions()[0])
                    .unwrap()
                    .opcode
                    == Opcode::Phi
            })
            .unwrap();
        module.verify().unwrap();
        (module, snapshot, function, carrier)
    }

    #[test]
    fn exit_phi_transport_is_separate_from_strict_preservation() {
        let (module, snapshot, function, _) = factor_exit();
        let next = named(&module, function, "next");
        assert!(!snapshot.uses_equivalent(&module, next).unwrap());
        assert!(
            snapshot
                .uses_equivalent_through_phi_transport(&module, next)
                .unwrap()
        );
        let observed = module
            .instruction(named(&module, function, "observed"))
            .unwrap()
            .result
            .unwrap();
        assert!(!snapshot.dependencies_unchanged(&module, observed).unwrap());
        assert!(
            snapshot
                .dependency_difference_with_transport(&module, observed, true)
                .unwrap()
                .is_none()
        );
    }

    #[test]
    fn exit_phi_transport_rejects_changed_values_extra_consumers_and_operations() {
        for mutation in 0..3 {
            let (mut module, snapshot, function, carrier_block) = factor_exit();
            let instructions = module.block(carrier_block).unwrap().instructions().to_vec();
            let carrier = instructions[0];
            let branch = *instructions.last().unwrap();
            let zero = module.add_integer_constant(Type::Integer(8), 0).unwrap();
            if mutation == 0 {
                let slot = module.instruction(carrier).unwrap().operands()[0];
                module.set_operand(slot, zero).unwrap();
            } else {
                let value = if mutation == 1 {
                    module.instruction(carrier).unwrap().result.unwrap()
                } else {
                    zero
                };
                let extra = module
                    .insert_instruction_before(
                        branch,
                        Opcode::Freeze,
                        Some((Type::Integer(8), None)),
                        1,
                    )
                    .unwrap();
                module
                    .set_operand(module.instruction(extra).unwrap().operands()[0], value)
                    .unwrap();
            }
            module.verify().unwrap();
            let next = named(&module, function, "next");
            assert!(
                !snapshot
                    .uses_equivalent_through_phi_transport(&module, next)
                    .unwrap(),
                "mutation {mutation}"
            );
            let observed = module
                .instruction(named(&module, function, "observed"))
                .unwrap()
                .result
                .unwrap();
            assert!(
                snapshot
                    .dependency_difference_with_transport(&module, observed, true)
                    .unwrap()
                    .is_some(),
                "mutation {mutation}"
            );
        }
    }

    #[test]
    fn gep_preparation_baseline_does_not_hide_later_dependency_changes() {
        let source = "define i32 @f(ptr %p, ptr %q) {
entry:
 %address = getelementptr inbounds i32, ptr %p, i64 2
 %loaded = load i32, ptr %address
 br label %loop
loop:
 %i = phi i32 [%loaded, %entry], [%next, %loop]
 %next = add nsw i32 %i, -1
 %done = icmp eq i32 %i, 0
 br i1 %done, label %exit, label %loop
exit: ret i32 %next
}";
        let (mut module, original, function) = setup(source);
        let root = named(&module, function, "next");
        let value = module.instruction(root).unwrap().result.unwrap();
        llvm_transform::lower_scalar_geps(
            &mut module,
            function,
            llvm_transform::x86_default_data_layout(),
        )
        .unwrap();
        let prepared = Snapshot::capture(&module, function).unwrap();
        assert!(!original.dependencies_unchanged(&module, value).unwrap());
        assert!(prepared.dependencies_unchanged(&module, value).unwrap());
        assert!(original.same_properties(&module, root).unwrap());
        assert_eq!(
            original.instructions[&root].inputs,
            inputs(&module, root).unwrap()
        );
        assert!(original.uses_equivalent(&module, root).unwrap());

        let load = named(&module, function, "loaded");
        let slot = module.instruction(load).unwrap().operands()[0];
        let address = module.operand(slot).unwrap().value.unwrap();
        let other = module.function(function).unwrap().arguments()[1];
        module.set_operand(slot, other).unwrap();
        module.verify().unwrap();
        assert!(!prepared.dependencies_unchanged(&module, value).unwrap());
        module.set_operand(slot, address).unwrap();
        assert!(prepared.dependencies_unchanged(&module, value).unwrap());

        let phi = named(&module, function, "i");
        let slot = module.instruction(phi).unwrap().operands()[0];
        let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
        module.set_operand(slot, zero).unwrap();
        module.verify().unwrap();
        assert!(!prepared.dependencies_unchanged(&module, value).unwrap());
    }
    #[test]
    fn only_new_empty_forwarding_blocks_are_accepted_for_phi_origins() {
        let (mut module, snapshot, function) = setup(INPUT);
        let root = named(&module, function, "next");
        let entry = module.function(function).unwrap().blocks()[0];
        let edge = module.split_edge(entry, 0, Some("edge".into())).unwrap();
        module.verify().unwrap();
        let value = module.instruction(root).unwrap().result.unwrap();
        assert!(snapshot.dependencies_unchanged(&module, value).unwrap());
        let terminator = module.block(edge).unwrap().instructions()[0];
        let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
        let extra = module
            .insert_instruction_before(
                terminator,
                Opcode::Freeze,
                Some((Type::Integer(32), None)),
                1,
            )
            .unwrap();
        module
            .set_operand(module.instruction(extra).unwrap().operands()[0], zero)
            .unwrap();
        module.verify().unwrap();
        assert!(!snapshot.dependencies_unchanged(&module, value).unwrap());
    }

    const CONSTANT_PHASE: &str = "define i8 @f(i1 %exit) {
entry: br label %loop
loop:
 %a = phi i8 [1, %entry], [%an, %loop]
 %b = phi i8 [9, %entry], [%bn, %loop]
 %view = add i8 %a, 8
 %observed = add nuw nsw i8 %b, 4
 %an = add i8 %a, 8
 %bn = add nsw i8 %b, 8
 br i1 %exit, label %done, label %loop
done: ret i8 %observed
}";

    #[test]
    fn constant_phase_inputs_preserve_values_without_retaining_phi_handles() {
        for source in [
            CONSTANT_PHASE.to_owned(),
            CONSTANT_PHASE
                .replace("[1,", "[121,")
                .replace("[9,", "[-127,"),
        ] {
            let (mut module, snapshot, function) = setup(&source);
            let root = named(&module, function, "observed");
            let view = module
                .instruction(named(&module, function, "view"))
                .unwrap()
                .result
                .unwrap();
            module
                .set_operand(module.instruction(root).unwrap().operands()[0], view)
                .unwrap();
            module.verify().unwrap();
            assert!(
                !snapshot
                    .dependencies_unchanged(
                        &module,
                        module.instruction(root).unwrap().result.unwrap()
                    )
                    .unwrap()
            );
            assert!(snapshot.constant_inputs_equivalent(&module, root).unwrap());
            assert!(snapshot.uses_subset(&module, root).unwrap());
            let entry = module.function(function).unwrap().blocks()[0];
            let edge = module.split_edge(entry, 0, Some("edge".into())).unwrap();
            module.verify().unwrap();
            assert!(snapshot.constant_inputs_equivalent(&module, root).unwrap());
            let branch = module.block(edge).unwrap().instructions()[0];
            let freeze = module
                .insert_instruction_before(
                    branch,
                    Opcode::Freeze,
                    Some((Type::Integer(8), None)),
                    1,
                )
                .unwrap();
            let zero = module.add_integer_constant(Type::Integer(8), 0).unwrap();
            module
                .set_operand(module.instruction(freeze).unwrap().operands()[0], zero)
                .unwrap();
            module.verify().unwrap();
            assert!(!snapshot.constant_inputs_equivalent(&module, root).unwrap());
        }
    }

    #[test]
    fn constant_input_proofs_reject_poison_choices_changed_steps_and_phases() {
        for (needle, replacement) in [
            ("%view = add i8 %a, 8", "%view = add i8 %a, 7"),
            ("%view = add i8", "%view = add nuw i8"),
            ("%an = add i8", "%an = add nsw i8"),
            ("%an = add i8 %a, 8", "%an = add i8 %a, 16"),
            ("[1, %entry]", "[2, %entry]"),
            ("[1, %entry]", "[undef, %entry]"),
            ("[1, %entry]", "[poison, %entry]"),
            (
                "%view = add i8 %a, 8",
                "%view = add i8 %a, 8, !annotation !0",
            ),
        ] {
            let (mut module, snapshot, function) = setup(CONSTANT_PHASE);
            let root = named(&module, function, "observed");
            // Use a separately parsed module to keep the captured descriptor
            // intact. Compare fields below so block identity cannot hide a
            // changed value phase, step, width or poison dependency.
            let changed = CONSTANT_PHASE.replace(needle, replacement) + "\n!0 = !{!\"keep\"}\n";
            let (other, _, of) = setup(&changed);
            let view = other
                .instruction(named(&other, of, "view"))
                .unwrap()
                .result
                .unwrap();
            let original = snapshot.instructions[&root].constant_inputs[0].as_ref();
            let proposed = constant_integer(&other, view, true, 0).unwrap();
            let matches = match (original, proposed) {
                (
                    Some(ConstantInteger::Counter {
                        bits, start, step, ..
                    }),
                    Some(ConstantInteger::Counter {
                        bits: b,
                        start: s,
                        step: t,
                        ..
                    }),
                ) => *bits == b && *start == s && *step == t,
                _ => false,
            };
            assert!(!matches, "{needle} -> {replacement}");
            let exit = *module.function(function).unwrap().blocks().last().unwrap();
            let ret = *module.block(exit).unwrap().instructions().last().unwrap();
            let extra = module
                .insert_instruction_before(ret, Opcode::Freeze, Some((Type::Integer(8), None)), 1)
                .unwrap();
            module
                .set_operand(
                    module.instruction(extra).unwrap().operands()[0],
                    module.instruction(root).unwrap().result.unwrap(),
                )
                .unwrap();
            assert!(!snapshot.uses_subset(&module, root).unwrap());
        }
    }
}
