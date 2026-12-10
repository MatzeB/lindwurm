//! `cargo run --example graph [-- file.mi]`: print MIR on stdout, CFG analysis on stderr.
use llparse::graph::{dfs, dominance, loops};
use llparse::ir::{BlockId, ValueId};
use llparse::mir::generic::{BinOp, Branch, Compare, Flags, IConst, Plain, Predicate};
use llparse::mir::{
    self, BlockProperties, Context, GenericProps, MIFunction, MIRTarget, Module,
    OperationProperties, Type,
};
use std::error::Error;

fn iconst(value: i64) -> GenericProps {
    IConst {
        value: value.into(),
    }
    .into()
}
fn branch() -> GenericProps {
    Branch {
        unpredictable: false,
    }
    .into()
}
fn operation(
    c: &mut Context,
    b: BlockId,
    name: &str,
    inputs: &[ValueId],
    outputs: &[Type],
    props: GenericProps,
) -> Vec<ValueId> {
    let o = c.add_operation(
        b,
        mir::GenericOp::from_spelling(name).unwrap().id(),
        OperationProperties::new(props),
    );
    for &v in inputs {
        mir::add_mi_operand(c, o, Some(v), None);
    }
    outputs.iter().map(|t| c.add_result(o, t.clone())).collect()
}
fn argument(c: &mut Context, b: BlockId, name: &str, ty: Type) -> ValueId {
    let v = c.add_argument(b, ty);
    c.set_value_name(v, name);
    v
}
fn build_graph() -> Module {
    let mut module = Module::new(MIRTarget {
        triple: "x86_64-unknown-linux-gnu".into(),
        data_layout: "e-m:e-p:64:64-i64:64-n8:16:32:64-S128".into(),
    });
    let mut context = llparse::mir::new_context();
    let c = &mut context;
    let f = MIFunction::new(c, "count");
    let entry = c.add_block(f.body, "entry", BlockProperties::default());
    let header = c.add_block(f.body, "loop", BlockProperties::default());
    let body = c.add_block(f.body, "body", BlockProperties::default());
    let done = c.add_block(f.body, "done", BlockProperties::default());
    let exit = c.add_block(f.body, "exit", BlockProperties::default());
    let state = argument(c, entry, "state", Type::State);
    let n = argument(c, entry, "n", Type::int(32));
    let loop_state = argument(c, header, "loop_state", Type::State);
    let i = argument(c, header, "i", Type::int(32));
    let done_state = argument(c, done, "done_state", Type::State);
    let result = argument(c, done, "result", Type::int(32));
    argument(c, exit, "exit_state", Type::State);
    argument(c, exit, "return_value", Type::int(32));
    let zero = operation(c, entry, "iconst", &[], &[Type::int(32)], iconst(0))[0];
    c.set_value_name(zero, "zero");
    let one = operation(c, entry, "iconst", &[], &[Type::int(32)], iconst(1))[0];
    c.set_value_name(one, "one");
    operation(c, entry, "br", &[], &[], branch());
    c.add_successor(entry, header, &[state, zero]);
    let test = operation(
        c,
        header,
        "icmp",
        &[i, n],
        &[Type::int(1)],
        Compare {
            pred: Predicate::Slt,
            flags: Flags(0),
            operation_bits: None,
            nonnull: false,
            range: None,
            unpredictable: false,
        }
        .into(),
    )[0];
    c.set_value_name(test, "test");
    operation(c, header, "br", &[test], &[], branch());
    c.add_successor(header, body, &[]);
    c.add_successor(header, done, &[loop_state, i]);
    let next = operation(
        c,
        body,
        "add",
        &[i, one],
        &[Type::int(32)],
        BinOp {
            flags: Flags(0),
            operation_bits: None,
            nonnull: false,
            range: None,
            unpredictable: false,
        }
        .into(),
    )[0];
    c.set_value_name(next, "next");
    operation(c, body, "br", &[], &[], branch());
    c.add_successor(body, header, &[loop_state, next]);
    operation(c, done, "return", &[], &[], GenericProps::Plain(Plain));
    c.add_successor(done, exit, &[done_state, result]);
    module.push_function(context, f);
    module
}
fn main() -> Result<(), Box<dyn Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    if args.len() > 1 {
        return Err("usage: cargo run --example graph -- [file.mi]".into());
    }
    let module = if let Some(path) = args.first() {
        llparse::mir_parse::parse_file(&std::fs::read_to_string(path)?)?
    } else {
        build_graph()
    };
    let errors = module.verify();
    if !errors.is_empty() {
        return Err(errors
            .iter()
            .map(ToString::to_string)
            .collect::<Vec<_>>()
            .join("\n")
            .into());
    }
    let text = llparse::mir_print::print_file(&module).into_utf8().unwrap();
    let parsed = llparse::mir_parse::parse_file(&text)?;
    assert!(parsed.verify().is_empty());
    assert_eq!(
        llparse::mir_print::print_file(&parsed).into_utf8().unwrap(),
        text
    );
    print!("{text}");
    eprintln!("Print → parse → verify → print: identical");
    for (f, c) in parsed.functions.iter().zip(&parsed.contexts) {
        let Some(entry) = f.entry(c) else {
            continue;
        };
        let (pre, _) = dfs::pre_and_postorder([entry], |b| c.successors(b));
        let dom =
            dominance::compute_dominator_tree(entry, |b| c.predecessors(b), |b| c.successors(b));
        eprintln!("@{}: {} reachable blocks", f.name.escaped(), pre.len());
        let loops = if c.predecessors(entry).is_empty() {
            Some(loops::compute_loopinfo(
                entry,
                |b| c.predecessors(b),
                |b| c.successors(b),
            ))
        } else {
            None
        };
        for b in pre {
            let idom = dom
                .immediate_dominator(b)
                .map(|p| c.block(p).label.escaped().to_string())
                .unwrap_or_else(|| "(entry)".to_string());
            let depth = loops
                .as_ref()
                .map(|l| l.loops[l.node_to_loop[&b].0].depth)
                .unwrap_or(0);
            eprintln!(
                "  ^{}: idom={idom}, loop depth={depth}",
                c.block(b).label.escaped()
            );
        }
    }
    Ok(())
}
