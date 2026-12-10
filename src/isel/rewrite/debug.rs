//! Watch the rewrite runners: statistics per rule, limits on how often a rule applies, and a
//! check of the rule contract (Python's `isel/rewrite_debug.py`).
//!
//! Nothing here runs unless [`rewrite_debugging`] makes a [`RewriteDebug`] the active one of the
//! thread; the runners then hand every walk of a chain to [`apply`] instead of walking it
//! themselves.
//!
//! - Statistics count the calls and the applications of each rule
//!   ([`print_rewrite_statistics`]).
//! - A limit lets a rule apply that many times and then skips it, zero switching it off: which
//!   rule a difference comes from, and then which of its applications. A rule that lowers what
//!   selection cannot take is limited at the price of a failing compilation.
//! - The check compares the function before and after every rule call: a rule that declines
//!   must leave it as it was, and one that accepts must have changed it. It costs a walk of the
//!   function per call, so it is for tests and for looking at one function.
//!
//! A rule goes by its [`RewriteRule::name`]: Python's `rule_name()`.

use super::{RewriteContext, RewriteRule};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OpId, OperationId, ValueId};
use crate::mir::{Context, MIFunction, OperationProperties, Type};
use std::cell::{Cell, RefCell};
use std::rc::Rc;

/// What one watched run counts, limits and checks.
#[derive(Debug, Default)]
pub struct RewriteDebug {
    /// Whether every rule call is checked against the rule contract.
    pub check: bool,
    /// Applications after which a rule, by name, is skipped, in the order they were given.
    pub limits: Vec<(String, usize)>,
    pub calls: HashMap<&'static str, usize>,
    pub applications: HashMap<&'static str, usize>,
    /// The last application of each limited rule: what it rewrote, where.
    pub last_limited: HashMap<&'static str, String>,
    /// The limited rules that some chain held.
    pub met: HashSet<&'static str>,
}

impl RewriteDebug {
    /// A watch with the contract check if `check`, and `limits`; a rule limited twice keeps the
    /// place of its first limit and the count of its last, as Python's `dict()` does.
    pub fn new(check: bool, limits: impl IntoIterator<Item = (String, usize)>) -> Self {
        let mut kept: Vec<(String, usize)> = Vec::new();
        for (name, count) in limits {
            match kept.iter_mut().find(|(n, _)| *n == name) {
                Some(entry) => entry.1 = count,
                None => kept.push((name, count)),
            }
        }
        Self {
            check,
            limits: kept,
            ..Self::default()
        }
    }

    fn limit(&self, name: &str) -> Option<usize> {
        self.limits
            .iter()
            .find(|(n, _)| n == name)
            .map(|&(_, count)| count)
    }

    fn applied(&self, name: &str) -> usize {
        self.applications.get(name).copied().unwrap_or(0)
    }
}

thread_local! {
    static WATCHING: Cell<bool> = const { Cell::new(false) };
    static DEBUG: RefCell<Option<RewriteDebug>> = const { RefCell::new(None) };
}

/// Whether a [`RewriteDebug`] watches the runners of this thread.
pub fn active() -> bool {
    WATCHING.with(Cell::get)
}

fn with<R>(f: impl FnOnce(&mut RewriteDebug) -> R) -> R {
    DEBUG.with(|debug| f(debug.borrow_mut().as_mut().expect("an active watch")))
}

/// Run `body` with the runners watched by `debug`, and hand `debug` back after it; `None`
/// watches nothing. The watch before is restored afterwards, also when `body` panics.
pub fn rewrite_debugging<R>(
    debug: Option<RewriteDebug>,
    body: impl FnOnce() -> R,
) -> (R, Option<RewriteDebug>) {
    let Some(debug) = debug else {
        return (body(), None);
    };
    struct Restore(
        Option<RewriteDebug>,
        bool,
        Rc<RefCell<Option<RewriteDebug>>>,
    );
    impl Drop for Restore {
        fn drop(&mut self) {
            let watched = DEBUG.with(|d| d.replace(self.0.take()));
            WATCHING.with(|w| w.set(self.1));
            *self.2.borrow_mut() = watched;
        }
    }
    let out = Rc::new(RefCell::new(None));
    let previous = DEBUG.with(|d| d.replace(Some(debug)));
    let restore = Restore(previous, WATCHING.with(|w| w.replace(true)), out.clone());
    let result = body();
    drop(restore);
    let debug = out.borrow_mut().take();
    (result, debug)
}

/// One entry of [`function_fingerprint`]: a block with its arguments and edges, or an operation
/// with its opcode, operands, results, result types and properties.
#[derive(Clone, Debug, PartialEq)]
pub enum FingerprintEntry {
    Block {
        block: BlockId,
        arguments: Vec<ValueId>,
        edges: Vec<(BlockId, Vec<Option<ValueId>>)>,
    },
    Operation {
        operation: OperationId,
        name: OpId,
        operands: Vec<Option<ValueId>>,
        results: Vec<ValueId>,
        types: Vec<Type>,
        properties: Option<Box<OperationProperties>>,
    },
}

/// What the contract check compares. Two fingerprints of one function are equal while no rule
/// changed any of it.
pub fn function_fingerprint(context: &Context, function: &MIFunction) -> Vec<FingerprintEntry> {
    let mut entries = Vec::new();
    for &block in function.blocks(context) {
        let data = context.block(block);
        entries.push(FingerprintEntry::Block {
            block,
            arguments: data.arguments().to_vec(),
            edges: data
                .outgoing()
                .iter()
                .map(|&edge| {
                    let edge = context.edge(edge);
                    let operands = edge
                        .operands()
                        .iter()
                        .map(|&o| context.operand(o).value)
                        .collect();
                    (edge.dest, operands)
                })
                .collect(),
        });
        for &op in data.operations() {
            let operation = context.operation(op);
            entries.push(FingerprintEntry::Operation {
                operation: op,
                name: operation.name,
                operands: operation
                    .operands()
                    .iter()
                    .map(|&o| context.operand(o).value)
                    .collect(),
                results: operation.results().to_vec(),
                types: operation
                    .results()
                    .iter()
                    .map(|&r| context.value(r).ty.clone())
                    .collect(),
                properties: operation
                    .properties::<OperationProperties>()
                    .cloned()
                    .map(Box::new),
            });
        }
    }
    entries
}

/// Where two fingerprints first differ, for the error message.
fn difference(
    context: &Context,
    before: &[FingerprintEntry],
    after: &[FingerprintEntry],
) -> String {
    if before.len() != after.len() {
        let delta = after.len() as isize - before.len() as isize;
        return format!("{delta:+} blocks and operations");
    }
    for (old, new) in before.iter().zip(after) {
        if old == new {
            continue;
        }
        let (
            FingerprintEntry::Operation {
                operation: o1,
                name: n1,
                operands: a1,
                results: r1,
                types: t1,
                properties: p1,
            },
            FingerprintEntry::Operation {
                operation: o2,
                name: n2,
                operands: a2,
                results: r2,
                types: t2,
                properties: p2,
            },
        ) = (old, new)
        else {
            return "a block's arguments or edges".into();
        };
        let parts: Vec<&str> = [
            ("operation", o1 != o2),
            ("name", n1 != n2),
            ("operands", a1 != a2),
            ("results", r1 != r2),
            ("types", t1 != t2),
            ("properties", p1 != p2),
        ]
        .into_iter()
        .filter(|&(_, differs)| differs)
        .map(|(part, _)| part)
        .collect();
        return format!("{}: {}", context.op_name(*n1).name, parts.join(", "));
    }
    "nothing".into()
}

/// The chain as the runner applies it, watched: Python's `RewriteDebug.apply()`. An error is a
/// rule that broke the contract (Python's `RewriteContractError`).
pub(super) fn apply<X>(
    cx: &mut RewriteContext<'_, X>,
    op: OperationId,
    chain: &[Rc<RewriteRule<X>>],
) -> Result<bool, String> {
    let before = with(|d| d.check).then(|| function_fingerprint(cx.context, cx.function));
    for rule in chain {
        let name = rule.name;
        let limit = with(|d| {
            let limit = d.limit(name);
            if limit.is_some() {
                d.met.insert(name);
            }
            limit
        });
        if limit.is_some_and(|limit| with(|d| d.applied(name)) >= limit) {
            continue;
        }
        with(|d| *d.calls.entry(name).or_default() += 1);
        let opcode = cx
            .context
            .op_name(cx.context.try_opcode(op).expect("a live operation"))
            .name
            .clone();
        let handled = (rule.callback)(cx, op);
        if let Some(before) = &before {
            let after = function_fingerprint(cx.context, cx.function);
            let function = cx.function.name.escaped();
            if !handled && after != *before {
                return Err(format!(
                    "{name} declined {opcode} in {function} but changed {}",
                    difference(cx.context, before, &after)
                ));
            }
            if handled && after == *before {
                return Err(format!(
                    "{name} accepted {opcode} in {function} without changing anything the \
                     check compares"
                ));
            }
        }
        if handled {
            let function = cx.function.name.escaped();
            with(|d| {
                *d.applications.entry(name).or_default() += 1;
                if limit.is_some() {
                    d.last_limited
                        .insert(name, format!("{opcode} in {function}"));
                }
            });
            return Ok(true);
        }
    }
    Ok(false)
}

/// Applications and calls per rule, the most applied first, and the last application of each
/// limited rule.
pub fn print_rewrite_statistics(debug: &RewriteDebug, out: &mut impl std::fmt::Write) {
    let total: usize = debug.applications.values().sum();
    let _ = writeln!(out, "rewrite rules: {total} applications");
    let mut rows: Vec<(usize, &str, usize)> = debug
        .calls
        .iter()
        .map(|(&name, &calls)| (debug.applied(name), name, calls))
        .collect();
    rows.sort_by(|a, b| b.0.cmp(&a.0).then(a.1.cmp(b.1)).then(a.2.cmp(&b.2)));
    for (applications, name, calls) in rows {
        let _ = writeln!(out, "  {applications:8} of {calls:8}  {name}");
    }
}

/// What each limit did: the rule's last application, or that no chain held a rule of that name.
pub fn print_rewrite_limits(debug: &RewriteDebug, out: &mut impl std::fmt::Write) {
    for (name, limit) in &debug.limits {
        if !debug.met.contains(name.as_str()) {
            let _ = writeln!(out, "rewrite limit: no rule named {name} was tried");
        } else if let Some(last) = debug.last_limited.get(name.as_str()) {
            let _ = writeln!(
                out,
                "rewrite limit: {name} applied {} of at most {limit} times, last to {last}",
                debug.applied(name)
            );
        } else {
            let _ = writeln!(out, "rewrite limit: {name} never applied");
        }
    }
}
