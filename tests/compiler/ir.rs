use llparse::hash::HashSet;
use llparse::ir::ssa_construction::SSAConstruct;
use llparse::ir::{
    BlockId, Context, EdgeId, OperandOwner, OperationName, RegionId, Trait, ValueId, ValueProducer,
    VerifyOptions,
};
use std::sync::{
    Arc,
    atomic::{AtomicUsize, Ordering},
};

fn terminator() -> OperationName {
    OperationName::new("jump").with_trait(Trait::Terminator)
}
#[test]
fn operand_mutations_keep_use_lists_and_numbers() {
    let mut c = Context::<&str>::new();
    let r = c.create_region(None);
    let b = c.add_block(r, "entry", ());
    let x = c.add_argument(b, "i32");
    let y = c.add_argument(b, "i32");
    let o = c.add_operation(b, terminator(), ());
    let a = c.add_operand(OperandOwner::Operation(o), Some(x));
    let b = c.add_operand(OperandOwner::Operation(o), Some(x));
    let d = c.insert_operand(OperandOwner::Operation(o), 1, Some(y));
    assert_eq!(c.value(x).uses(), [a, b]);
    assert_eq!(c.operand(b).number(), 2);
    c.set_operand(a, Some(y));
    c.replace_uses_with(x, Some(y));
    assert!(c.value(x).uses().is_empty());
    assert_eq!(c.value(y).uses().len(), 3);
    let mapping = c.remove_operands(OperandOwner::Operation(o), 0, 2);
    assert_eq!(mapping, [None, None, Some(0)]);
    assert_eq!(c.operand(b).number(), 0);
    assert_eq!(c.value(y).uses(), [b]);
    let _ = d;
    assert!(c.verify_region(r, VerifyOptions::default()).is_empty());
}
#[test]
fn removing_block_arguments_detaches_incoming_operands() {
    let mut c = Context::<&str>::new();
    let r = c.create_region(None);
    let a = c.add_block(r, "entry", ());
    let exit = c.add_block(r, "exit", ());
    let x = c.add_argument(a, "i32");
    let y = c.add_argument(a, "i32");
    let old = c.add_argument(exit, "i32");
    let kept = c.add_argument(exit, "i32");
    c.add_operation(a, terminator(), ());
    let e = c.add_successor(a, exit, &[x, y]);
    c.remove_block_argument(old);
    assert!(c.value(x).uses().is_empty());
    assert_eq!(c.value(kept).number(), 0);
    assert_eq!(c.edge(e).operands().len(), 1);
    assert_eq!(c.operand(c.edge(e).operands()[0]).number(), 0);
    assert!(c.verify_region(r, VerifyOptions::default()).is_empty());
    c.remove_edge(e);
    assert!(c.block(a).outgoing().is_empty());
    assert!(c.block(exit).incoming().is_empty());
    assert!(c.value(y).uses().is_empty());
}
#[test]
fn critical_edge_split_preserves_slots_and_original_edge_identity() {
    let mut c = Context::<&str>::new();
    let r = c.create_region(None);
    let a = c.add_block(r, "entry", ());
    let other = c.add_block(r, "other", ());
    let exit = c.add_block(r, "exit", ());
    let v = c.add_argument(a, "i32");
    c.add_argument(exit, "i32");
    c.add_operation(a, terminator(), ());
    c.add_operation(other, terminator(), ());
    let split = c.add_successor(a, exit, &[v]);
    let other_edge = c.add_successor(a, other, &[]);
    c.add_successor(other, exit, &[v]);
    assert_eq!(c.critical_edges(r), [split]);
    let old_operand = c.edge(split).operands()[0];
    let incoming = c.block(exit).incoming().to_vec();
    let bridge = c.split_edge(split, "bridge", ());
    c.add_operation(bridge, terminator(), ());
    assert_eq!(c.edge(split).source, bridge);
    assert_eq!(c.edge(split).operands(), [old_operand]);
    assert_eq!(c.block(exit).incoming(), incoming);
    assert_eq!(c.block(a).outgoing()[1], other_edge);
    assert_eq!(c.successors(a), [bridge, other]);
    assert_eq!(c.region(r).blocks(), [a, bridge, other, exit]);
    assert!(c.verify_region(r, VerifyOptions::default()).is_empty());
}
#[test]
fn shared_context_owns_nested_and_sibling_regions() {
    let mut c = Context::<&str>::new();
    let outer = c.create_region(None);
    let b = c.add_block(outer, "outer", ());
    let container = c.add_operation(b, terminator(), ());
    let nested = c.create_region(Some(container));
    let inner = c.add_block(nested, "inner", ());
    let sibling = c.create_region(None);
    let other = c.add_block(sibling, "other", ());
    assert_eq!(c.operation(container).block, Some(b));
    assert_eq!(c.block(b).parent, outer);
    assert_eq!(c.region(nested).container, Some(container));
    assert_ne!(inner, other);
    assert_eq!(c.region(nested).blocks(), [inner]);
    assert_eq!(c.region(outer).blocks(), [b]);
    assert!(c.verify_region(outer, VerifyOptions::default()).is_empty());
    assert!(c.verify_region(nested, VerifyOptions::default()).is_empty());
}
#[test]
fn operations_own_heterogeneous_property_objects() {
    struct Immediate(i64);
    struct Owned(Arc<AtomicUsize>);
    impl Drop for Owned {
        fn drop(&mut self) {
            self.0.fetch_add(1, Ordering::SeqCst);
        }
    }
    let drops = Arc::new(AtomicUsize::new(0));
    {
        let mut c = Context::<()>::new();
        let r = c.create_region(None);
        let b = c.add_block(r, "entry", ());
        let a = c.add_operation(b, OperationName::new("constant"), Immediate(42));
        let owned = c.add_operation(b, terminator(), Owned(drops.clone()));
        assert_eq!(c.properties::<Immediate>(a).unwrap().0, 42);
        assert!(c.properties::<Owned>(a).is_none());
        c.properties_mut::<Immediate>(a).unwrap().0 = -7;
        assert_eq!(c.properties::<Immediate>(a).unwrap().0, -7);
        c.invalidate_operation(owned);
        assert_eq!(drops.load(Ordering::SeqCst), 1);
        c.add_operation(b, terminator(), Owned(drops.clone()));
    }
    assert_eq!(drops.load(Ordering::SeqCst), 2);
}
#[test]
fn verifier_rejects_non_dominating_and_scheduled_forward_uses() {
    let mut c = Context::<&str>::new();
    let r = c.create_region(None);
    let entry = c.add_block(r, "entry", ());
    let left = c.add_block(r, "left", ());
    let right = c.add_block(r, "right", ());
    c.add_operation(entry, terminator(), ());
    c.add_successor(entry, left, &[]);
    c.add_successor(entry, right, &[]);
    let def = c.add_operation(left, OperationName::new("constant"), ());
    let v = c.add_result(def, "i32");
    c.add_operation(left, terminator(), ());
    let user = c.add_operation(right, OperationName::new("use"), ());
    c.add_operand(OperandOwner::Operation(user), Some(v));
    c.add_operation(right, terminator(), ());
    assert!(
        c.verify_region(r, VerifyOptions::default())
            .iter()
            .any(|e| e.message.contains("does not dominate"))
    );
    c.move_operation(def, entry, 0);
    assert!(c.verify_region(r, VerifyOptions::default()).is_empty());
    c.move_operation(def, right, 1);
    assert!(
        c.verify_region(
            r,
            VerifyOptions {
                scheduled: true,
                ..Default::default()
            }
        )
        .iter()
        .any(|e| e.message.contains("precedes definition"))
    );
}
#[test]
fn lazy_ssa_sealing_eliminates_trivial_loop_arguments_and_rewrites_users() {
    let mut c = Context::<&str>::new();
    let r = c.create_region(None);
    let entry = c.add_block(r, "entry", ());
    let header = c.add_block(r, "loop", ());
    let exit = c.add_block(r, "exit", ());
    let initial = c.add_argument(entry, "i32");
    let e = c.add_successor(entry, header, &[]);
    let back = c.add_successor(header, header, &[]);
    c.add_operation(entry, terminator(), ());
    let user = c.add_operation(header, terminator(), ());
    let mut ssa = SSAConstruct::new();
    ssa.write(entry, 0, initial);
    ssa.seal_predecessors(&mut c, entry);
    let provisional = ssa.read(&mut c, header, 0, "i32");
    assert_eq!(c.value(provisional).owner, ValueProducer::Block(header));
    let operand = c.add_operand(OperandOwner::Operation(user), Some(provisional));
    assert_eq!(c.edge(e).operands().len(), 1);
    assert_eq!(c.edge(back).operands().len(), 1);
    ssa.seal_predecessors(&mut c, header);
    ssa.seal_predecessors(&mut c, header);
    assert!(c.block(header).arguments().is_empty());
    assert!(c.edge(back).operands().is_empty());
    assert_eq!(c.operand(operand).value, Some(initial));
    assert_eq!(ssa.read(&mut c, header, 0, "i32"), initial);
    assert!(c.value(provisional).uses().is_empty());
    let _ = exit;
    assert!(c.verify_region(r, VerifyOptions::default()).is_empty());
}
#[test]
fn lazy_ssa_retains_a_real_merge() {
    let mut c = Context::<&str>::new();
    let r = c.create_region(None);
    let entry = c.add_block(r, "entry", ());
    let left = c.add_block(r, "left", ());
    let right = c.add_block(r, "right", ());
    let join = c.add_block(r, "join", ());
    let x = c.add_argument(entry, "i32");
    let y = c.add_argument(entry, "i32");
    c.add_operation(entry, terminator(), ());
    c.add_operation(left, terminator(), ());
    c.add_operation(right, terminator(), ());
    c.add_successor(entry, left, &[]);
    c.add_successor(entry, right, &[]);
    let a = c.add_successor(left, join, &[]);
    let b = c.add_successor(right, join, &[]);
    let mut ssa = SSAConstruct::new();
    ssa.write(left, 0, x);
    ssa.write(right, 0, y);
    ssa.seal_predecessors(&mut c, join);
    let phi = ssa.read(&mut c, join, 0, "i32");
    assert_eq!(c.block(join).arguments(), [phi]);
    assert_eq!(c.operand(c.edge(a).operands()[0]).value, Some(x));
    assert_eq!(c.operand(c.edge(b).operands()[0]).value, Some(y));
    assert!(c.verify_region(r, VerifyOptions::default()).is_empty());
}
/// `N` blocks without operations, and the edges between them in the given order.
fn small_graph<const N: usize>(
    edges: &[(usize, usize)],
) -> (Context<&'static str>, RegionId, [BlockId; N], Vec<EdgeId>) {
    let mut c = Context::new();
    let r = c.create_region(None);
    let blocks = std::array::from_fn(|i| c.add_block(r, format!("b{i}"), ()));
    let edges = edges
        .iter()
        .map(|&(source, dest)| c.add_successor(blocks[source], blocks[dest], &[]))
        .collect();
    (c, r, blocks, edges)
}
/// A value defined in `block`.
fn define(c: &mut Context<&'static str>, block: BlockId) -> ValueId {
    let operation = c.add_operation(block, OperationName::new("define"), ());
    c.add_result(operation, "i32")
}
/// End each block with a terminator and verify the region.
fn end_and_verify(c: &mut Context<&'static str>, region: RegionId) {
    for block in c.region(region).blocks().to_vec() {
        c.add_operation(block, terminator(), ());
    }
    assert!(c.verify_region(region, VerifyOptions::default()).is_empty());
}
/// The values that `edge` passes.
fn passed(c: &Context<&'static str>, edge: EdgeId) -> Vec<ValueId> {
    let operands = c.edge(edge).operands();
    operands
        .iter()
        .map(|&operand| c.operand(operand).value.unwrap())
        .collect()
}
#[test]
fn sealed_construction_leaves_other_blocks_alone() {
    let (mut c, r, [entry, left, right, join, after], edges) =
        small_graph(&[(0, 1), (0, 2), (1, 3), (2, 3), (3, 4)]);
    let (one, two) = (define(&mut c, entry), define(&mut c, right));
    let mut ssa = SSAConstruct::new_sealed();
    ssa.write(entry, 0, one);
    ssa.write(right, 0, two);

    let merged = ssa.read(&mut c, join, 0, "i32");

    assert_eq!(c.value(merged).owner, ValueProducer::Block(join));
    assert_eq!(passed(&c, edges[2]), [one]);
    assert_eq!(passed(&c, edges[3]), [two]);
    assert_eq!(ssa.arguments(), [merged]);
    assert!(ssa.has_seen(left) && !ssa.has_seen(after));
    end_and_verify(&mut c, r);
}
#[test]
fn seal_all_after_reads_of_entry_versions() {
    let (mut c, r, [entry, header, after], edges) = small_graph(&[(0, 1), (1, 1), (1, 2)]);
    let (first, second) = (define(&mut c, entry), define(&mut c, header));
    let mut ssa = SSAConstruct::new();
    // The read comes before the write that the next iteration sees.
    let argument = ssa.read(&mut c, header, 0, "i32");
    ssa.write(entry, 0, first);
    ssa.write(header, 0, second);

    ssa.seal_all(&mut c);

    assert_eq!(ssa.arguments(), [argument]);
    assert_eq!(passed(&c, edges[0]), [first]);
    assert_eq!(passed(&c, edges[1]), [second]);
    assert!(!ssa.has_seen(after));
    assert_eq!(ssa.read(&mut c, after, 0, "i32"), second);
    end_and_verify(&mut c, r);
}
/// Two definitions of each of two variables meet in front of a loop with a diamond in it; no
/// block behind gets an argument.
#[test]
fn shared_definitions_need_arguments_only_where_they_meet() {
    let (mut c, r, [entry, left, right, join, header, arm, latch, after], edges) = small_graph(&[
        (0, 1),
        (0, 2),
        (1, 3),
        (2, 3),
        (3, 4),
        (4, 5),
        (4, 6),
        (5, 6),
        (6, 4),
        (6, 7),
    ]);
    let written = [left, right].map(|block| [define(&mut c, block), define(&mut c, block)]);
    let mut ssa = SSAConstruct::new_sealed();
    for (block, values) in [left, right].into_iter().zip(written) {
        for (index, value) in values.into_iter().enumerate() {
            ssa.write(block, index, value);
        }
    }
    ssa.share_definitions(&c, &HashSet::from_iter([left, right]), &[arm, after]);

    let mut merged = Vec::new();
    for reader in [arm, after] {
        for index in 0..2 {
            merged.push(ssa.read(&mut c, reader, index, "i32"));
        }
    }

    assert_eq!(merged[..2], merged[2..]);
    assert_eq!(merged[..2], *c.block(join).arguments());
    assert_eq!(passed(&c, edges[2]), written[0]);
    assert_eq!(passed(&c, edges[3]), written[1]);
    for block in [left, right, join, arm, after] {
        assert!(ssa.has_seen(block));
    }
    for block in [entry, header, latch] {
        assert!(!ssa.has_seen(block));
    }
    end_and_verify(&mut c, r);
}
/// A definition in a loop and one in front of it meet at the header, and the header's argument
/// serves the rest of the loop.
#[test]
fn shared_definitions_around_a_loop() {
    let (mut c, r, [entry, header, middle, latch], edges) =
        small_graph(&[(0, 1), (1, 2), (2, 3), (3, 1)]);
    let (first, second) = (define(&mut c, entry), define(&mut c, latch));
    let mut ssa = SSAConstruct::new_sealed();
    ssa.write(entry, 0, first);
    ssa.write(latch, 0, second);
    ssa.share_definitions(&c, &HashSet::from_iter([entry, latch]), &[middle, latch]);

    let argument = ssa.read(&mut c, middle, 0, "i32");

    assert_eq!(c.value(argument).owner, ValueProducer::Block(header));
    assert_eq!(passed(&c, edges[0]), [first]);
    assert_eq!(passed(&c, edges[3]), [second]);
    assert!(c.block(middle).arguments().is_empty());
    assert!(c.block(latch).arguments().is_empty());
    end_and_verify(&mut c, r);
}

#[test]
fn opcodes_are_registered_once_with_a_trait_mask() {
    let mut c = Context::<(), ()>::new();
    let jump = c.register(terminator());
    let custom =
        c.register(OperationName::new("special").with_trait(Trait::Custom("MI_CLOBBERS".into())));
    assert_eq!(c.register(terminator()), jump);
    assert_ne!(jump, custom);
    assert_eq!(c.registered_ops(), 2);
    assert_eq!(c.lookup_op(None, "jump"), Some(jump));
    assert_eq!(c.lookup_op(Some("x"), "jump"), None);
    assert_eq!(c.op_name(custom).name, "special");
    assert!(c.op_has_trait(jump, &Trait::Terminator));
    assert!(!c.op_has_trait(jump, &Trait::Keep));
    assert!(c.op_has_trait(custom, &Trait::Custom("MI_CLOBBERS".into())));
    assert!(!c.op_has_trait(jump, &Trait::Custom("MI_CLOBBERS".into())));
    assert!(!c.op_has_trait(custom, &Trait::Custom("unknown".into())));
}
#[test]
fn operation_positions_survive_stale_hints() {
    let mut c = Context::<()>::new();
    let r = c.create_region(None);
    let b = c.add_block(r, "entry", ());
    let other = c.add_block(r, "other", ());
    let ops: Vec<_> = (0..100)
        .map(|_| c.add_operation(b, OperationName::new("op"), ()))
        .collect();
    // The block's cursor at 90; then 80 operations leave the block in bulk, which updates no
    // hint: ops[95] is now at 15, far from its own hint (95) and from the cursor, which lies
    // beyond the end of the block.
    assert_eq!(c.operation_index(ops[90]), 90);
    let leaving: std::collections::HashSet<_> = ops[..80].iter().copied().collect();
    c.move_operations_where(b, other, |op| leaving.contains(&op));
    assert_eq!(c.block(b).operations().len(), 20);
    assert_eq!(c.operation_index(ops[95]), 15);
    assert_eq!(c.operation_index(ops[80]), 0);
    assert_eq!(c.operation_index(ops[79]), 79);
    // A move to the front shifts the others: positions follow.
    c.move_operation(ops[0], b, 0);
    assert_eq!(c.operation_index(ops[95]), 16);
    assert_eq!(c.operation_index(ops[0]), 0);
}

/// A small deterministic generator for the argument webs.
struct Lcg(u64);
impl Lcg {
    fn below(&mut self, n: usize) -> usize {
        self.0 = self
            .0
            .wrapping_mul(6364136223846793005)
            .wrapping_add(1442695040888963407);
        ((self.0 >> 33) as usize) % n
    }
}

/// Blocks with arguments fed by each other, an outside value and themselves, and replacement
/// steps for a chosen order of arguments (Python `ir/tests/test_mutate.py`'s `_argument_web`).
/// A web: its context, region, values (the outside one first) and steps by value index.
type ArgumentWeb = (
    Context<&'static str>,
    llparse::ir::RegionId,
    Vec<llparse::ir::ValueId>,
    Vec<(usize, usize)>,
);

fn argument_web(seed: u64) -> ArgumentWeb {
    let mut rng = Lcg(seed);
    let mut c = Context::<&str>::new();
    let r = c.create_region(None);
    let blocks: Vec<_> = (0..5)
        .map(|i| c.add_block(r, format!("b{i}"), ()))
        .collect();
    let terminators: Vec<_> = blocks
        .iter()
        .map(|&b| c.add_operation(b, terminator(), ()))
        .collect();
    let outside = c.add_result(terminators[0], "t");
    let mut values = vec![outside];
    for &block in &blocks[1..] {
        for _ in 0..3 {
            values.push(c.add_argument(block, "t"));
        }
    }
    let arguments = values.len() - 1;
    for _ in 0..12 {
        let source = blocks[rng.below(blocks.len())];
        let dest = blocks[1 + rng.below(blocks.len() - 1)];
        let count = c.block(dest).arguments().len();
        let fed: Vec<_> = (0..count)
            .map(|_| values[rng.below(values.len())])
            .collect();
        c.add_successor(source, dest, &fed);
    }
    for &operation in &terminators {
        for _ in 0..2 {
            let value = values[rng.below(values.len())];
            c.add_operand(OperandOwner::Operation(operation), Some(value));
        }
    }
    let mut candidates: Vec<usize> = (1..values.len()).collect();
    let mut order = Vec::new();
    for _ in 0..1 + rng.below(arguments) {
        order.push(candidates.remove(rng.below(candidates.len())));
    }
    let mut steps = Vec::new();
    for (position, &index) in order.iter().enumerate() {
        let later: Vec<usize> = (0..values.len())
            .filter(|i| !order[..=position].contains(i))
            .collect();
        steps.push((index, later[rng.below(later.len())]));
    }
    (c, r, values, steps)
}

/// Each value's uses, by their owners: (block, edge slot or none, operand number).
fn use_lists(
    c: &Context<&'static str>,
    r: llparse::ir::RegionId,
    values: &[llparse::ir::ValueId],
) -> Vec<Vec<(usize, Option<usize>, usize)>> {
    let number = |block| {
        c.region(r)
            .blocks()
            .iter()
            .position(|&b| b == block)
            .unwrap()
    };
    values
        .iter()
        .map(|&value| {
            c.value(value)
                .uses()
                .iter()
                .map(|&use_| {
                    let operand = c.operand(use_);
                    assert_eq!(operand.value, Some(value));
                    match operand.owner {
                        OperandOwner::Edge(edge) => {
                            let source = c.edge(edge).source;
                            let out = c.block(source).outgoing().iter().position(|&e| e == edge);
                            (number(source), out, operand.number())
                        }
                        OperandOwner::Operation(operation) => (
                            number(c.operation(operation).block.unwrap()),
                            None,
                            operand.number(),
                        ),
                    }
                })
                .collect()
        })
        .collect()
}

#[test]
fn replace_block_arguments_as_one_by_one() {
    for seed in 0..40 {
        let (mut c, r, values, steps) = argument_web(seed);
        for &(argument, value) in &steps {
            c.replace_uses_with(values[argument], Some(values[value]));
            c.remove_block_argument(values[argument]);
        }
        let expected = use_lists(&c, r, &values);
        let expected_numbers: Vec<usize> = values.iter().map(|&v| c.value(v).number()).collect();
        let (mut c, r2, values, steps) = argument_web(seed);
        let pairs: Vec<_> = steps.iter().map(|&(a, v)| (values[a], values[v])).collect();
        llparse::ir::deferred_uses::replace_block_arguments(&mut c, &pairs);
        assert_eq!(use_lists(&c, r2, &values), expected, "seed {seed}");
        let numbers: Vec<usize> = values.iter().map(|&v| c.value(v).number()).collect();
        assert_eq!(numbers, expected_numbers, "seed {seed}");
        // The web is random: its definitions need not dominate their uses.
        let options = VerifyOptions {
            check_dominance: false,
            ..VerifyOptions::default()
        };
        let errors = c.verify_region(r2, options);
        assert!(errors.is_empty(), "seed {seed}: {errors:?}");
    }
}

#[test]
fn incoming_edges_take_the_order_of_their_sources() {
    let mut c = Context::<&str>::new();
    let r = c.create_region(None);
    let a = c.add_block(r, "entry", ());
    let b = c.add_block(r, "middle", ());
    let exit = c.add_block(r, "exit", ());
    c.add_operation(b, terminator(), ());
    c.add_operation(a, terminator(), ());
    let last = c.add_successor(b, exit, &[]);
    let first = c.add_successor(a, exit, &[]);
    let second = c.add_successor(a, exit, &[]);
    assert_eq!(c.block(exit).incoming(), [last, first, second]);
    c.sort_incoming_edges(&[a, b, exit]);
    assert_eq!(c.block(exit).incoming(), [first, second, last]);
    assert!(c.verify_region(r, VerifyOptions::default()).is_empty());
}

#[test]
fn operation_payloads_follow_their_rows() {
    use std::panic::{AssertUnwindSafe, catch_unwind};

    struct Payload(Arc<AtomicUsize>);
    impl Drop for Payload {
        fn drop(&mut self) {
            self.0.fetch_add(1, Ordering::SeqCst);
        }
    }
    struct Foreign {
        payload: Payload,
    }

    let drops = Arc::new(AtomicUsize::new(0));
    let payload = || Payload(drops.clone());
    let mut c = Context::<(), (), Payload>::new();
    let r = c.create_region(None);
    let entry = c.add_block(r, "entry", ());
    let op = c.add_operation(entry, terminator(), payload());
    assert!(c.properties::<Payload>(op).is_some());
    assert!(c.properties_mut::<Foreign>(op).is_none());
    c.set_properties(op, Foreign { payload: payload() });
    assert_eq!(drops.load(Ordering::SeqCst), 1);
    assert!(c.properties::<Payload>(op).is_none());
    assert!(Arc::ptr_eq(
        &c.properties_mut::<Foreign>(op).unwrap().payload.0,
        &drops
    ));
    c.set_properties(op, payload());
    assert_eq!(drops.load(Ordering::SeqCst), 2);
    c.invalidate_operation(op);
    assert_eq!(drops.load(Ordering::SeqCst), 3);
    assert!(catch_unwind(AssertUnwindSafe(|| c.properties::<Payload>(op))).is_err());
    assert!(catch_unwind(AssertUnwindSafe(|| c.set_properties(op, payload()))).is_err());
    assert_eq!(drops.load(Ordering::SeqCst), 4);

    // A rejected insertion must not leave either table ahead of the other.
    let mut other = Context::<()>::new();
    let outer = other.create_region(None);
    other.add_block(outer, "first", ());
    let missing = other.add_block(outer, "missing", ());
    let bound = c.operation_bound();
    assert!(
        catch_unwind(AssertUnwindSafe(|| c.add_operation(
            missing,
            terminator(),
            payload()
        )))
        .is_err()
    );
    assert_eq!(c.operation_bound(), bound);
    assert_eq!(drops.load(Ordering::SeqCst), 5);
    let next = c.add_operation(entry, terminator(), payload());
    assert_eq!(next.index(), bound);
    assert!(c.properties::<Payload>(next).is_some());
    drop(c);
    assert_eq!(drops.load(Ordering::SeqCst), 6);
}
