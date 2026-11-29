use llparse::ir::ssa_construction::SSAConstruct;
use llparse::ir::{Context, OperandOwner, OperationName, Trait, ValueProducer, VerifyOptions};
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
    assert_eq!(c.operand(b).number, 2);
    c.set_operand(a, Some(y));
    c.replace_uses_with(x, Some(y));
    assert!(c.value(x).uses().is_empty());
    assert_eq!(c.value(y).uses().len(), 3);
    let mapping = c.remove_operands(OperandOwner::Operation(o), 0, 2);
    assert_eq!(mapping, [None, None, Some(0)]);
    assert_eq!(c.operand(b).number, 0);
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
    assert_eq!(c.value(kept).number, 0);
    assert_eq!(c.edge(e).operands().len(), 1);
    assert_eq!(c.operand(c.edge(e).operands()[0]).number, 0);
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
        assert_eq!(c.operation(a).properties::<Immediate>().unwrap().0, 42);
        assert!(c.operation(a).properties::<Owned>().is_none());
        c.properties_mut::<Immediate>(a).unwrap().0 = -7;
        assert_eq!(c.operation(a).properties::<Immediate>().unwrap().0, -7);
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
