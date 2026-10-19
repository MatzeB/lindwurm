//! Audit retained source instructions by native identity, not assembly names.
use llparse::llvm_ir::{
    BlockId, Constant, FunctionId, IcmpPredicate, InstructionData, InstructionId, IrError,
    MetadataAttachment, Module, Opcode, OperandId, OperandOwner, Type, ValueId, ValueKind,
};
use llparse::{llvm_parse, llvm_passes, llvm_print};
use std::collections::{HashMap, HashSet};

struct Source {
    opcode: Opcode,
    data: InstructionData,
    metadata: Vec<MetadataAttachment>,
    inputs: Vec<ValueId>,
    uses: HashSet<OperandId>,
    use_sites: HashSet<(OperandOwner, usize)>,
    result_type: Option<Type>,
    parent: BlockId,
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
        let mut instructions = HashMap::new();
        let mut leaves = HashMap::new();
        for &block in module.function(function)?.blocks() {
            for (position, &id) in module.block(block)?.instructions().iter().enumerate() {
                let inst = module.instruction(id)?;
                let operands = inputs(module, id)?;
                for &value in &operands {
                    let data = module.value(value)?;
                    if !matches!(data.kind, ValueKind::Instruction(_)) {
                        leaves.entry(value).or_insert_with(|| Leaf {
                            ty: data.ty.clone(),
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
                            .map(|value| module.value(value).map(|v| v.ty.clone()))
                            .transpose()?,
                        parent: block,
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
        let mut seen = HashSet::new();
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
                    .map(|value| module.value(value).map(|v| v.ty.clone()))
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
    fn dependencies_unchanged(&self, module: &Module, root: ValueId) -> Result<bool, IrError> {
        let mut pending = vec![root];
        let mut seen = HashSet::new();
        while let Some(value) = pending.pop() {
            if !seen.insert(value) {
                continue;
            }
            let current = module.value(value)?;
            let ValueKind::Instruction(id) = current.kind else {
                if !self.leaves.get(&value).is_some_and(|old| {
                    old.ty == current.ty
                        && old.kind == current.kind
                        && old.constant == current.constant
                }) {
                    return Ok(false);
                }
                continue;
            };
            if !self.same_properties(module, id)? {
                return Ok(false);
            }
            let old = &self.instructions[&id];
            let now = inputs(module, id)?;
            if old.opcode == Opcode::Phi {
                if old.inputs.len() != now.len() {
                    return Ok(false);
                }
                let mut original = HashMap::new();
                for pair in old.inputs.chunks_exact(2) {
                    let Some(leaf) = self.leaves.get(&pair[1]) else {
                        return Ok(false);
                    };
                    let ValueKind::Block(block) = leaf.kind else {
                        return Ok(false);
                    };
                    // Parallel incoming edges require a separate proof.
                    if original.insert(block, pair[0]).is_some() {
                        return Ok(false);
                    }
                }
                for pair in now.chunks_exact(2) {
                    let ValueKind::Block(block) = module.value(pair[1])?.kind else {
                        return Ok(false);
                    };
                    let Some(block) = self.original_predecessor(module, block)? else {
                        return Ok(false);
                    };
                    if original.remove(&block) != Some(pair[0]) {
                        return Ok(false);
                    }
                    pending.push(pair[0]);
                }
                if !original.is_empty() {
                    return Ok(false);
                }
            } else {
                if old.inputs != now {
                    return Ok(false);
                }
                pending.extend(now);
            }
        }
        Ok(true)
    }
}
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    let [path, selected, output] = args.as_slice() else {
        return Err("usage: lsr_promise_provenance INPUT FUNCTION OUTPUT.ll".into());
    };
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(path)?)?;
    let function = module
        .functions()
        .find(|(_, f)| module.name(f.value).ok().flatten() == Some(selected))
        .map(|(id, _)| id)
        .ok_or("unknown function")?;
    let snapshot = Snapshot::capture(&module, function)?;
    let layout = llparse::llvm_ir::DataLayout::for_module_with_default(
        &module,
        llvm_passes::x86_default_data_layout(),
    );
    llvm_passes::x86_strength_reduce_with_layout(&mut module, function, &layout)?;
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
            println!(
                "{separator}{{\"block\":{block_index},\"position\":{position},\"original_instruction\":{},\"properties_unchanged\":{},\"inputs_unchanged\":{},\"uses_unchanged\":{},\"uses_equivalent\":{},\"dependencies_unchanged\":{},\"same_block\":{},\"same_position\":{}}}",
                source.is_some(),
                snapshot.same_properties(&module, id)?,
                source.is_some_and(|s| inputs(&module, id).is_ok_and(|now| s.inputs == now)),
                uses_unchanged,
                snapshot.uses_equivalent(&module, id)?,
                inst.result
                    .map(|value| snapshot.dependencies_unchanged(&module, value))
                    .transpose()?
                    .unwrap_or(false),
                source.is_some_and(|s| s.parent == block),
                source.is_some_and(|s| s.parent == block && s.position == position)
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
}
