//! Conditional tail jumps (Python x86/conditional_tails.py). A branch can
//! name a callee directly when its destination contains only a direct tail
//! jump. MIR keeps the block, while emission can omit it if no other path
//! needs its address.
use super::extension_analysis::opcode_of;
use super::instructions::{ControlFlow, TAILJMPd64};
use super::policy::ObjectFormat;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, EdgeId, OperationId};
use crate::mir::emitted_blocks::{emits_nothing, emitted_blocks};
use crate::mir::{Context, MIFunction};

pub struct ConditionalTails {
    pub layout: Vec<BlockId>,
    /// Number of surviving members in each original line run.
    pub line_runs: HashMap<BlockId, usize>,
    /// Destinations for which a branch can use the tail jump's call target.
    pub jumps: HashMap<BlockId, OperationId>,
}

fn tail_jump(cx: &Context, block: BlockId) -> Option<OperationId> {
    let (&jump, body) = cx.block(block).operations().split_last()?;
    (opcode_of(cx, jump) == Some(TAILJMPd64)
        && !cx.block(block).properties.landing_pad
        && body.iter().all(|&op| emits_nothing(cx, op)))
    .then_some(jump)
}

/// Fixed conditionals, invokes, indirect jumps and inline assembly still need labels.
pub fn names_callee(shape: ControlFlow) -> bool {
    matches!(shape, ControlFlow::Conditional | ControlFlow::Jump)
}

/// Edges carrying x87 pops need both endpoints in the layout.
pub fn conditional_tails(
    cx: &Context,
    function: &MIFunction,
    kept_edges: impl IntoIterator<Item = EdgeId>,
) -> ConditionalTails {
    let mut layout = emitted_blocks(cx, function);
    let mut jumps = HashMap::default();
    let mut dropped = HashSet::default();
    // Imported assembly has no policy. Windows unwinding recognizes epilogues
    // by their instructions, so COFF keeps the original jumps too.
    if let Some(policy) = &function.policy
        && policy.object_format != ObjectFormat::Coff
    {
        let emitted: HashSet<_> = layout.iter().copied().collect();
        let kept: HashSet<_> = kept_edges
            .into_iter()
            .flat_map(|edge| [cx.edge(edge).source, cx.edge(edge).dest])
            .collect();
        let entry = function.entry(cx);
        for &block in &layout {
            let Some(jump) = tail_jump(cx, block) else {
                continue;
            };
            if Some(block) == entry || kept.contains(&block) {
                continue;
            }
            let mut naming = 0;
            let mut removable = cx.block(block).properties.block_address.is_none();
            for &edge in cx.block(block).incoming() {
                let source = cx.edge(edge).source;
                if !emitted.contains(&source) {
                    continue;
                }
                if cx
                    .block(source)
                    .operations()
                    .last()
                    .and_then(|&op| opcode_of(cx, op))
                    .is_some_and(|op| names_callee(op.info().control_flow))
                {
                    naming += 1;
                } else {
                    removable = false;
                }
            }
            // Several long conditional displacements can cost more bytes than
            // short local branches to one jump.
            if naming == 0 || !(policy.shared_conditional_tails || removable && naming == 1) {
                continue;
            }
            jumps.insert(block, jump);
            if removable {
                dropped.insert(block);
            }
        }
    }
    // Count before filtering. If the first block disappears the run has no
    // entry in the new layout and its alignment does not move to its neighbor.
    let mut line_runs = HashMap::default();
    for (index, &block) in layout.iter().enumerate() {
        let count = cx.block(block).properties.line_run as usize;
        if count != 0 {
            let kept = layout[index..]
                .iter()
                .take(count)
                .filter(|b| !dropped.contains(b))
                .count();
            line_runs.insert(block, kept);
        }
    }
    layout.retain(|b| !dropped.contains(b));
    ConditionalTails {
        layout,
        line_runs,
        jumps,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::x86::policy::X86Policy;

    fn example() -> crate::mir::Module {
        crate::mir_parse::parse_file(r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
x = import x86
func @f {
  ^entry(%s:state, %a:x.rdi):
    %flags:x.eflags = x.TEST64rr %a:x.gr64, %a:x.gr64
    x.JCC_1 [$x.equal] %flags:x.eflags
    > ^tail %s
    > ^other %s
  ^tail(%t:state):
    %r:state = x.TAILJMPd64 [@callee@PLT] %t:state
    > ^exit %r
  ^other(%o:state):
    x.RET64
    > ^exit %o
  ^exit(%e:state):
}
"#).unwrap()
    }

    #[test]
    fn policy_and_edge_code_can_keep_the_jump() {
        let mut module = example();
        let cx = &module.contexts[0];
        let function = &mut module.functions[0];
        let entry = function.entry(cx).unwrap();
        let edge = cx.block(entry).outgoing()[0];
        assert!(function.policy.is_none());
        assert!(conditional_tails(cx, function, []).jumps.is_empty());
        let mut policy = X86Policy::from_attributes(None).unwrap();
        policy.object_format = ObjectFormat::Coff;
        function.policy = Some(policy);
        assert!(conditional_tails(cx, function, []).jumps.is_empty());
        function.policy = Some(X86Policy::from_attributes(None).unwrap());
        assert!(conditional_tails(cx, function, [edge]).jumps.is_empty());
        assert_eq!(conditional_tails(cx, function, []).jumps.len(), 1);
    }

    #[test]
    fn line_runs_count_only_blocks_with_code() {
        let mut module = example();
        let cx = &mut module.contexts[0];
        let function = &mut module.functions[0];
        function.policy = Some(X86Policy::from_attributes(None).unwrap());
        let &[entry, tail, other, _] = function.blocks(cx) else {
            panic!()
        };
        cx.block_properties_mut(entry).line_run = 2;
        let tails = conditional_tails(cx, function, []);
        assert_eq!(tails.layout, [entry, other]);
        assert_eq!(tails.line_runs[&entry], 1);
        cx.block_properties_mut(entry).line_run = 0;
        cx.block_properties_mut(tail).line_run = 2;
        let tails = conditional_tails(cx, function, []);
        assert!(!tails.line_runs.contains_key(&other));
        cx.block_properties_mut(tail).block_address = Some("tail".into());
        let tails = conditional_tails(cx, function, []);
        assert_eq!(tails.layout, [entry, tail, other]);
        assert_eq!(tails.line_runs[&tail], 2);
        assert!(tails.jumps.contains_key(&tail));
    }
}
