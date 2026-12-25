//! Read-only MIR analyses and comparison of independently built results.
use super::{BlockId, Context, MIFunction};
use crate::graph::dominance::{DominatorTree, compute_dominator_tree};
use crate::passes::analysis::{Analysis, AnalysisManager};

pub type Manager<'a> = AnalysisManager<'a, MIFunction>;
type View<'a> = (&'a Context, &'a MIFunction);

fn label(c: &Context, block: Option<BlockId>) -> String {
    block.map_or_else(
        || "none".into(),
        |b| format!("^{}", c.block(b).label.to_text()),
    )
}

fn blocks(c: &Context, field: &str, old: &[BlockId], new: &[BlockId]) -> Option<String> {
    if old.len() != new.len() {
        return Some(format!("{field} length {} != {}", old.len(), new.len()));
    }
    old.iter().zip(new).enumerate().find_map(|(i, (&a, &b))| {
        (a != b).then(|| {
            format!(
                "{field}[{i}] {} != {}",
                label(c, Some(a)),
                label(c, Some(b))
            )
        })
    })
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub struct Dominators;
pub const dominators: Dominators = Dominators;

impl Analysis<MIFunction> for Dominators {
    const NAME: &'static str = "dominators";
    const CFG: bool = true;
    type Result = DominatorTree<BlockId>;

    fn build(self, (c, f): View<'_>, _: &mut Manager<'_>) -> Self::Result {
        compute_dominator_tree(
            f.entry(c).expect("an entry block"),
            |b| c.predecessors_iter(b),
            |b| c.successors_iter(b),
        )
    }

    fn compare((c, _): View<'_>, old: &Self::Result, new: &Self::Result) -> Option<String> {
        if old.root != new.root {
            return Some(format!(
                "root {} != {}",
                label(c, Some(old.root)),
                label(c, Some(new.root))
            ));
        }
        if let Some(diff) = blocks(c, "preorder", &old.preorder, &new.preorder) {
            return Some(diff);
        }
        if old.len() != new.len() {
            return Some(format!("reachable length {} != {}", old.len(), new.len()));
        }
        for &b in &new.preorder {
            let name = || label(c, Some(b));
            if !old.is_reachable(b) {
                return Some(format!("missing reachable block {}", name()));
            }
            let (x, y) = (old.node(b), new.node(b));
            if x.node != y.node {
                return Some(format!(
                    "node {} != {}",
                    label(c, Some(x.node)),
                    label(c, Some(y.node))
                ));
            }
            if x.idom != y.idom {
                return Some(format!(
                    "{} idom {} != {}",
                    name(),
                    label(c, x.idom),
                    label(c, y.idom)
                ));
            }
            let left = (x.depth, x.pre, x.last);
            let right = (y.depth, y.pre, y.last);
            if left != right {
                return Some(format!(
                    "{} (depth, pre, last) {left:?} != {right:?}",
                    name()
                ));
            }
            if let Some(diff) = blocks(c, "children", &x.children, &y.children) {
                return Some(format!("{} {diff}", name()));
            }
        }
        None
    }
}

use crate::graph::block_frequency::{
    BlockFrequencyInfo, BranchProbabilityInfo, compute_block_frequencies,
};
use crate::graph::loops::{LoopInfo, Member, compute_loopinfo};

#[derive(Clone, Copy, PartialEq, Eq)]
pub struct Loops;
pub const loops: Loops = Loops;

impl Analysis<MIFunction> for Loops {
    type Result = LoopInfo<BlockId>;
    const NAME: &'static str = "loops";
    const CFG: bool = true;
    fn build(self, (c, f): View<'_>, _: &mut Manager<'_>) -> Self::Result {
        compute_loopinfo(
            f.entry(c).expect("an entry block"),
            |b| c.predecessors_iter(b),
            |b| c.successors_iter(b),
        )
    }
    fn compare((c, _): View<'_>, old: &Self::Result, new: &Self::Result) -> Option<String> {
        if old.loops[old.root.0].parent.is_some() {
            return Some("loop root has a parent".into());
        }
        if let Some(diff) = blocks(c, "loop blocks", &old.order, &new.order) {
            return Some(diff);
        }
        let mut pending = vec![(old.root, new.root)];
        while let Some((a, b)) = pending.pop() {
            let (x, y) = (&old.loops[a.0], &new.loops[b.0]);
            if x.depth != y.depth {
                return Some(format!("loop depth {} != {}", x.depth, y.depth));
            }
            if x.members.len() != y.members.len() {
                return Some(format!(
                    "loop size {} != {}",
                    x.members.len(),
                    y.members.len()
                ));
            }
            for (&l, &r) in x.members.iter().zip(&y.members) {
                match (l, r) {
                    (Member::Loop(i), Member::Loop(j)) => {
                        if old.loops[i.0].parent != Some(a) || new.loops[j.0].parent != Some(b) {
                            return Some("inconsistent loop parent".into());
                        }
                        pending.push((i, j));
                    }
                    (Member::Node(i), Member::Node(j)) => {
                        if i != j {
                            return Some(format!(
                                "loop member {} != {}",
                                label(c, Some(i)),
                                label(c, Some(j))
                            ));
                        }
                        if old.node_to_loop.get(&i) != Some(&a)
                            || new.node_to_loop.get(&j) != Some(&b)
                        {
                            return Some(format!(
                                "{} has a different loop owner",
                                label(c, Some(i))
                            ));
                        }
                    }
                    _ => return Some("loop nesting differs".into()),
                }
            }
        }
        None
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub struct BranchProbabilities;
pub const branch_probabilities: BranchProbabilities = BranchProbabilities;

impl Analysis<MIFunction> for BranchProbabilities {
    type Result = BranchProbabilityInfo<BlockId>;
    const NAME: &'static str = "branch_probabilities";
    fn build(self, view: View<'_>, am: &mut Manager<'_>) -> Self::Result {
        super::branch_probability::mir_branch_probabilities(
            view.0,
            view.1,
            &am.get_analysis(view, loops),
        )
    }
    fn compare((c, _): View<'_>, old: &Self::Result, new: &Self::Result) -> Option<String> {
        if let Some(diff) = blocks(c, "successors", &old.order, &new.order) {
            return Some(diff);
        }
        for &b in &new.order {
            let name = || label(c, Some(b));
            if let Some(diff) = blocks(c, "successors", &old.successors[&b], &new.successors[&b]) {
                return Some(format!("{} {diff}", name()));
            }
            let (x, y) = (&old.probabilities[&b], &new.probabilities[&b]);
            if x.len() != y.len() {
                return Some(format!(
                    "{} probability count {} != {}",
                    name(),
                    x.len(),
                    y.len()
                ));
            }
            for (i, (p, q)) in x.iter().zip(y).enumerate() {
                if p.to_bits() != q.to_bits() {
                    return Some(format!("{} probability[{i}] {p} != {q}", name()));
                }
            }
            let (x, y) = (old.header_weights.get(&b), new.header_weights.get(&b));
            if x != y {
                return Some(format!("{} header weight {x:?} != {y:?}", name()));
            }
        }
        None
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub struct Frequencies;
pub const frequencies: Frequencies = Frequencies;

impl Analysis<MIFunction> for Frequencies {
    type Result = BlockFrequencyInfo<BlockId>;
    const NAME: &'static str = "frequencies";
    fn build(self, view: View<'_>, am: &mut Manager<'_>) -> Self::Result {
        compute_block_frequencies(
            &am.get_analysis(view, loops),
            &am.get_analysis(view, branch_probabilities),
        )
    }
    fn compare((c, f): View<'_>, old: &Self::Result, new: &Self::Result) -> Option<String> {
        // Rust stores branch information separately. Its dependency has
        // already been compared. Walk block order for stable diagnostics.
        if old.frequencies.len() != new.frequencies.len() {
            return Some(format!(
                "frequencies length {} != {}",
                old.frequencies.len(),
                new.frequencies.len()
            ));
        }
        for &b in f.blocks(c) {
            let (x, y) = (old.frequencies.get(&b), new.frequencies.get(&b));
            if x.map(|v| v.to_bits()) != y.map(|v| v.to_bits()) {
                return Some(format!("{} frequency {x:?} != {y:?}", label(c, Some(b))));
            }
        }
        if old.largest.to_bits() != new.largest.to_bits() {
            return Some(format!(
                "largest frequency {} != {}",
                old.largest, new.largest
            ));
        }
        None
    }
}

pub fn preserve_flow(am: &mut Manager<'_>) {
    am.mark_cfg_analyses_preserved();
    am.mark_analyses_preserved(branch_probabilities);
    am.mark_analyses_preserved(frequencies);
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::passes::run::PassRunContext;
    const HEADER: &str = "target triple = \"x86_64-unknown-linux-gnu\"\ntarget datalayout = \"e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128\"\nx = import x86\n";
    const DIAMOND: &str = r#"func @f {
  ^entry(%v:state, %v.0:x.rdi, %v.1:x.rsi):
    %v.2:x.eflags = x.TEST32rr %v.1:x.gr64<sub_32bit>, %v.1:x.gr64<sub_32bit>
    x.JCC_1 [$x.equal] %v.2:x.eflags
    > ^then %v
    > ^else %v
  ^then(%v.3:state):
    %v.4:x.gr64<sub_32bit> = x.LEA64_32r [1(#0)] %v.0:x.gr64
    x.JMP_1
    > ^join %v.3, %v.4
  ^else(%v.5:state):
    %v.6:x.gr64<sub_32bit> = x.LEA64_32r [2(#0)] VALUE
    x.JMP_1
    > ^join %v.5, %v.6
  ^join(%v.7:state, %v.8:x.gr64):
    x.RET64
    > ^exit %v.7, %v.8
  ^exit(%v.9:state, %v.10:x.rax):
}
"#;

    fn diamond(value: &str) -> crate::mir::Module {
        crate::mir_parse::parse_file(format!("{HEADER}{}", DIAMOND.replace("VALUE", value)))
            .unwrap()
    }

    #[test]
    fn false_preservation_after_split_or_reorder() {
        for split in [true, false] {
            let mut m = diamond("%v.0:x.gr64");
            let (c, f) = (&mut m.contexts[0], &m.functions[0]);
            let mut run: PassRunContext = Default::default();
            run.managed_pass(|am| {
                am.get_analysis((c, f), dominators);
                let entry = f.entry(c).unwrap();
                let mut edges = c.block(entry).outgoing().to_vec();
                if split {
                    let block = crate::x86::passes::split_edge(c, f, edges[0]);
                    crate::x86::builder::MachineBuilder::new(
                        crate::x86::instructions::JMP_1,
                        block,
                    )
                    .build(c)
                    .unwrap();
                } else {
                    edges.reverse();
                    c.set_outgoing_order(entry, edges);
                }
                am.mark_cfg_analyses_preserved();
                Ok::<_, ()>(())
            })
            .unwrap();
            assert_eq!(f.verify_light(c), vec![]);
            assert_eq!(f.verify(c), vec![]);
            let errors = f.verify_full(
                c,
                None,
                None,
                &[],
                &crate::x86::registers::RegisterUnits::EMPTY,
                false,
                true,
                &mut run.analyses(),
            );
            assert!(
                errors[0]
                    .message
                    .contains("Stale analysis dominators(): preorder"),
                "{errors:?}"
            );
        }
    }

    #[test]
    fn light_checks_edges_but_leaves_uses_to_full() {
        let mut m = diamond("%v.4:x.gr64");
        let (c, f) = (&mut m.contexts[0], &m.functions[0]);
        assert_eq!(f.verify_light(c), vec![]);
        assert!(
            f.verify(c)
                .iter()
                .any(|e| e.message.contains("does not dominate"))
        );
        let edge = c.block(f.entry(c).unwrap()).outgoing()[0];
        c.set_edge_destination(edge, c.edge(edge).dest, Some(&[]));
        assert!(
            f.verify_light(c)
                .iter()
                .any(|e| e.message.contains("arity"))
        );
    }

    fn graph(edges: &[&[usize]]) -> (Context, MIFunction) {
        let mut c = Context::default();
        let f = MIFunction::new(&mut c, "f");
        let ids: Vec<_> = (0..edges.len())
            .map(|i| c.add_block(f.body, i.to_string(), Default::default()))
            .collect();
        for (&b, targets) in ids.iter().zip(edges) {
            for &i in *targets {
                c.add_successor(b, ids[i], &[]);
            }
        }
        (c, f)
    }

    #[test]
    fn audit_graphs() {
        for edges in [
            &[&[1, 1][..], &[2], &[]][..],
            &[&[1, 2], &[2, 3], &[1, 3], &[]],
            &[&[1], &[1], &[]],
        ] {
            let (mut c, f) = graph(edges);
            let mut run: PassRunContext = Default::default();
            let mut am = run.analyses();
            let result = am.get_analysis((&c, &f), frequencies);
            preserve_flow(&mut am);
            am.finish();
            let mut am = run.analyses();
            assert!(std::rc::Rc::ptr_eq(
                &am.get_cached_analysis(frequencies).unwrap(),
                &result
            ));
            assert_eq!(
                am.audit((&c, &f), &mut Manager::new(&mut Default::default())),
                None
            );
            let first = c.block(f.entry(&c).unwrap()).outgoing()[0];
            c.split_edge(first, "split", Default::default());
            assert!(
                am.audit((&c, &f), &mut Manager::new(&mut Default::default()))
                    .unwrap()
                    .contains("loops")
            );
        }
    }

    #[test]
    fn profile_edit_keeps_only_cfg() {
        let (mut c, f) = graph(&[&[1, 2], &[2], &[]]);
        let mut run: PassRunContext = Default::default();
        let mut am = run.analyses();
        am.get_analysis((&c, &f), frequencies);
        let entry = f.entry(&c).unwrap();
        crate::mir::set_successor_probabilities(
            &mut c,
            entry,
            Some(vec![0x60000000, 0x20000000]),
            false,
        );
        assert!(
            am.audit((&c, &f), &mut Manager::new(&mut Default::default()))
                .unwrap()
                .contains("probability[0]")
        );
        am.mark_cfg_analyses_preserved();
        am.mark_analyses_preserved(frequencies);
        am.finish();
        let mut am = run.analyses();
        assert!(am.get_cached_analysis(loops).is_some());
        assert!(am.get_cached_analysis(branch_probabilities).is_none());
        assert!(am.get_cached_analysis(frequencies).is_none());
        assert_eq!(
            am.get_analysis((&c, &f), frequencies)
                .frequency(f.blocks(&c)[1]),
            0.75
        );
    }

    #[test]
    fn raw_float_and_domain() {
        let (c, f) = graph(&[&[1], &[], &[]]);
        let view = (&c, &f);
        let mut run: PassRunContext = Default::default();
        let fresh = run.analyses().get_analysis(view, frequencies);
        let mut old = (*fresh).clone();
        let entry = f.entry(&c).unwrap();
        old.frequencies.insert(entry, 1.0000000000000002);
        assert!(
            Frequencies::compare(view, &old, &fresh)
                .unwrap()
                .contains("frequency")
        );
        old.frequencies.insert(entry, 1.);
        old.frequencies.insert(f.exit(&c).unwrap(), 0.);
        assert!(
            Frequencies::compare(view, &old, &fresh)
                .unwrap()
                .contains("length")
        );
        old.frequencies.insert(entry, -0.0);
        let mut other = old.clone();
        other.frequencies.insert(entry, 0.0);
        assert!(Frequencies::compare(view, &old, &other).is_some());
    }
}
