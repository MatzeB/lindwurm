//! Loads that read a store of the previous iteration, for cmov profitability only.
//! Different address terms are assumed disjoint here. This estimate must never
//! be used to justify reordering memory accesses.
use crate::graph::dominance::DominatorTree;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperationId, ValueId, ValueProducer};
use crate::mir::{Context, GenericOp, Type};
use crate::x86::access::{block_of, operand_value, owner_of, value_block, value_of_operand};
use crate::x86::extension_analysis::{immediate_number, opcode_of};
use crate::x86::instructions::{ADD64ri32, AddressKind, OperandSpec, SUB64ri32, traits};
use crate::x86::operands::{AddressTarget, Relocation};
use crate::x86::schedule::adjacency::{lea_step, single_address};
use num_bigint::BigInt;

/// A frame slot's unique name identifies the object within this function.
#[derive(Clone, PartialEq, Eq, Hash)]
struct Terms {
    base: Option<ValueId>,
    index: Option<ValueId>,
    scale: u8,
    target: AddressTarget,
    relocation: Relocation,
}

#[derive(Clone)]
struct Access {
    operation: OperationId,
    terms: Terms,
    offset: i128,
    size: i128,
}

fn access(cx: &Context, operation: OperationId) -> Option<Access> {
    let (field, address) = single_address(cx, operation)?;
    if address.kind != AddressKind::Plain || address.segment.is_some() {
        return None;
    }
    let info = opcode_of(cx, operation)?.info();
    let name = info.properties()[field].name;
    let bits = info.operands().iter().find_map(|spec| match spec {
        OperandSpec::Address { name: n, bits, .. } if *n == name => Some(*bits),
        _ => None,
    })?;
    if bits % 8 != 0 {
        return None;
    }
    let register = |n: i32| (n >= 0).then(|| operand_value(cx, operation, n as usize));
    let (target, relocation, offset) = match address.address {
        Some(a) => (a.target, a.relocation, i128::from(a.offset)),
        None => (AddressTarget::None, Relocation::Absolute, 0),
    };
    let terms = Terms {
        base: register(address.base),
        index: register(address.index),
        scale: if address.index >= 0 { address.scale } else { 0 },
        target,
        relocation,
    };
    Some(Access {
        operation,
        terms,
        offset,
        size: i128::from(bits / 8),
    })
}

fn back_edge_step(cx: &Context, value: ValueId, argument: ValueId) -> Option<BigInt> {
    let owner = owner_of(cx, value)?;
    if let Some((step, base)) = lea_step(cx, owner) {
        return (base == argument).then(|| step.into());
    }
    // Constants and undef may have no operands.
    let opcode = opcode_of(cx, owner)?;
    if !matches!(opcode, ADD64ri32 | SUB64ri32) || operand_value(cx, owner, 0) != argument {
        return None;
    }
    let step = BigInt::from(immediate_number(cx, owner, "src2")?);
    Some(if opcode == ADD64ri32 { step } else { -step })
}

struct Loop<'a> {
    cx: &'a Context,
    header: BlockId,
    blocks: HashSet<BlockId>,
    steps: HashMap<ValueId, Option<BigInt>>,
    ancestors: HashMap<OperationId, HashSet<OperationId>>,
}

impl Loop<'_> {
    fn step(&mut self, value: Option<ValueId>) -> Option<BigInt> {
        let Some(value) = value else {
            return Some(0.into());
        };
        let cx = self.cx;
        if !self.blocks.contains(&value_block(cx, value)) {
            return Some(0.into());
        }
        self.steps
            .entry(value)
            .or_insert_with(|| {
                if cx.value(value).owner != ValueProducer::Block(self.header) {
                    return None;
                }
                let mut steps = cx
                    .block(self.header)
                    .incoming()
                    .iter()
                    .map(|&e| cx.edge(e))
                    .filter(|edge| self.blocks.contains(&edge.source))
                    .map(|edge| {
                        back_edge_step(
                            cx,
                            value_of_operand(cx, edge.operands()[cx.value(value).number()]),
                            value,
                        )
                    });
                let first = steps.next()??;
                steps.all(|s| s.as_ref() == Some(&first)).then_some(first)
            })
            .clone()
    }

    fn address_step(&mut self, terms: &Terms) -> Option<i128> {
        // Combine before narrowing: even very large opposing steps can cancel.
        // A difference between two i64 displacements always fits in i128.
        let step = self.step(terms.base)? + (self.step(terms.index)? << terms.scale);
        step.try_into().ok()
    }

    fn state_ancestors(&mut self, operation: OperationId) -> &HashSet<OperationId> {
        let cx = self.cx;
        self.ancestors.entry(operation).or_insert_with(|| {
            let block = block_of(cx, operation);
            let mut seen = HashSet::default();
            let mut pending = vec![operation];
            while let Some(op) = pending.pop() {
                for &operand in cx.operation(op).operands() {
                    let v = value_of_operand(cx, operand);
                    if cx.value(v).ty == Type::State
                        && let Some(producer) = owner_of(cx, v)
                        && block_of(cx, producer) == block
                        && seen.insert(producer)
                    {
                        pending.push(producer);
                    }
                }
            }
            seen
        })
    }
}

type Group = HashMap<i128, Vec<Access>>;
type Stores = HashMap<Terms, Group>;

fn overlapping(
    group: &Group,
    offset: i128,
    size: i128,
    widest: i128,
) -> impl Iterator<Item = &Access> {
    (offset - widest + 1..offset + size)
        .flat_map(|start| group.get(&start).into_iter().flatten())
        .filter(move |store| store.offset + store.size > offset)
}

fn carried_store(
    load: &Access,
    stores: &Stores,
    widest: i128,
    region: &mut Loop<'_>,
    every: &HashSet<BlockId>,
) -> Option<OperationId> {
    let group = stores.get(&load.terms)?;
    let step = region.address_step(&load.terms)?;
    if step == 0 {
        return None;
    }
    let offset = load.offset.checked_add(step)?;
    let mut candidates = group.get(&offset)?.iter().filter(|s| s.size == load.size);
    let mut last = candidates.next()?;
    for store in candidates {
        if region
            .state_ancestors(store.operation)
            .contains(&last.operation)
        {
            last = store;
        }
    }
    if !every.contains(&block_of(region.cx, last.operation))
        || overlapping(group, load.offset, load.size, widest)
            .next()
            .is_some()
    {
        return None;
    }
    for store in overlapping(group, offset, last.size, widest) {
        if store.operation != last.operation
            && !(store.offset == offset
                && store.size == last.size
                && region
                    .state_ancestors(last.operation)
                    .contains(&store.operation))
        {
            return None;
        }
    }
    Some(last.operation)
}

/// A store with no single plain address invalidates all pairs, including
/// stores with multiple addresses or a width other than a whole byte count.
fn writes_unseen(
    info: &crate::x86::instructions::InstructionInfo,
    access: Option<&Access>,
) -> bool {
    info.has_trait(
        traits::IS_CALL | traits::CLOBBERS | traits::HAS_SIDE_EFFECTS | traits::LOCK_PREFIX,
    ) || (info.has_trait(traits::MAY_STORE) && access.is_none())
}

pub(super) fn memory_carries(
    cx: &Context,
    order: &[BlockId],
    dominators: &DominatorTree<BlockId>,
) -> HashMap<OperationId, OperationId> {
    let mut region = Loop {
        cx,
        header: order[0],
        blocks: order.iter().copied().collect(),
        steps: HashMap::default(),
        ancestors: HashMap::default(),
    };
    let mut loads = Vec::new();
    let mut stores = Stores::default();
    let mut widest = 0;
    for &block in order {
        for &operation in cx.block(block).operations() {
            if cx.opcode(operation) == GenericOp::StateJoin.id() {
                continue;
            }
            let Some(opcode) = opcode_of(cx, operation) else {
                continue;
            };
            let info = opcode.info();
            let access = if info.has_trait(traits::MAY_LOAD | traits::MAY_STORE) {
                access(cx, operation)
            } else {
                None
            };
            if writes_unseen(info, access.as_ref()) {
                return HashMap::default();
            }
            let Some(access) = access else { continue };
            if info.has_trait(traits::MAY_STORE) {
                widest = widest.max(access.size);
                stores
                    .entry(access.terms.clone())
                    .or_default()
                    .entry(access.offset)
                    .or_default()
                    .push(access.clone());
            }
            if info.has_trait(traits::MAY_LOAD) {
                loads.push(access);
            }
        }
    }
    if loads.is_empty() || stores.is_empty() {
        return HashMap::default();
    }
    let latches: Vec<_> = cx
        .block(region.header)
        .incoming()
        .iter()
        .map(|&e| cx.edge(e).source)
        .filter(|b| region.blocks.contains(b))
        .collect();
    let every = order
        .iter()
        .copied()
        .filter(|&b| latches.iter().all(|&l| dominators.dominates(b, l)))
        .collect();
    let mut carries = HashMap::default();
    for load in loads {
        if let Some(store) = carried_store(&load, &stores, widest, &mut region, &every) {
            carries.insert(load.operation, store);
        }
    }
    carries
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ir::OperandOwner;
    use crate::mir::{MIFunction, OperationProperties, new_context};
    use crate::x86::instructions::{INLINEASM, MOV32mr, MOV32rm, Opcode};
    use crate::x86::operands::{AddressProps, ConstantAddress, PropValue};

    fn update(
        cx: &mut Context,
        block: BlockId,
        argument: ValueId,
        opcode: Opcode,
        step: i128,
    ) -> ValueId {
        let mut props = OperationProperties::machine(opcode);
        props.fields_mut()[0] = PropValue::Int(step);
        let op = cx.add_operation(block, opcode.op_id(), props);
        cx.add_operand(OperandOwner::Operation(op), Some(argument));
        cx.add_result(op, Type::int(64))
    }

    #[test]
    fn combine_steps_before_narrowing_and_require_agreement_on_every_edge() {
        let mut cx = new_context();
        let f = MIFunction::new(&mut cx, "steps");
        let header = cx.add_block(f.body, "header", Default::default());
        let base = cx.add_argument(header, Type::int(64));
        let index = cx.add_argument(header, Type::int(64));
        let next_base = update(&mut cx, header, base, SUB64ri32, i128::MIN);
        let next_index = update(&mut cx, header, index, ADD64ri32, -(1_i128 << 124) + 1);
        cx.add_successor(header, header, &[next_base, next_index]);
        let mut terms = Terms {
            base: Some(base),
            index: Some(index),
            scale: 3,
            target: AddressTarget::None,
            relocation: Relocation::Absolute,
        };
        fn region(cx: &Context, header: BlockId) -> Loop<'_> {
            Loop {
                cx,
                header,
                blocks: [header].into_iter().collect(),
                steps: HashMap::default(),
                ancestors: HashMap::default(),
            }
        }
        assert_eq!(region(&cx, header).address_step(&terms), Some(8));
        terms.index = None;
        assert_eq!(region(&cx, header).address_step(&terms), None);
        let different = update(&mut cx, header, base, ADD64ri32, 4);
        cx.add_successor(header, header, &[different, next_index]);
        assert_eq!(region(&cx, header).step(Some(base)), None);
        assert_eq!(back_edge_step(&cx, base, base), None);
    }

    #[test]
    fn displacements_do_not_wrap_and_inline_assembly_blocks_the_pair() {
        let mut cx = new_context();
        let f = MIFunction::new(&mut cx, "limits");
        let block = cx.add_block(f.body, "loop", Default::default());
        let base = cx.add_argument(block, Type::int(64));
        let next = update(&mut cx, block, base, ADD64ri32, 4);
        cx.add_successor(block, block, &[next]);
        let mut memory = |opcode: Opcode, offset| {
            let mut props = OperationProperties::machine(opcode);
            let mut addr = AddressProps::new(AddressKind::Plain);
            addr.base = 0;
            addr.address = Some(ConstantAddress::offset(offset));
            props.fields_mut()[0] = PropValue::Mem(addr);
            let op = cx.add_operation(block, opcode.op_id(), props);
            cx.add_operand(OperandOwner::Operation(op), Some(base));
            op
        };
        let load = memory(MOV32rm, i64::MAX - 3);
        let store = memory(MOV32mr, i64::MIN);
        let other = memory(MOV32rm, i64::MIN + 4);
        let following = memory(MOV32mr, i64::MIN + 8);
        let tree = crate::graph::dominance::compute_dominator_tree(block, |_| [block], |_| [block]);
        let pairs = memory_carries(&cx, &[block], &tree);
        assert!(!pairs.contains_key(&load));
        assert_eq!(pairs.get(&other), Some(&following));
        assert!(!pairs.values().any(|&op| op == store));
        cx.add_operation(
            block,
            INLINEASM.op_id(),
            OperationProperties::machine(INLINEASM),
        );
        assert!(memory_carries(&cx, &[block], &tree).is_empty());
    }
}
