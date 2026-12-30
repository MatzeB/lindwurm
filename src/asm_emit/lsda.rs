//! Plan and emit exception tables and coalesce call-site ranges (Python `asm_emit/lsda.py` and `mir/exceptions.py`).
use crate::bytes::{ByteString, Raw};
use crate::{bformat, bwrite};
use std::collections::BTreeSet;
use std::fmt::Write;

use crate::ir::{BlockId, OperationId};
use crate::mir::notes::NoteItem;
use crate::mir::notes::Notes;
use crate::mir::{Context, MIFunction};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::ControlFlow;

/// An entry of the call-site table: the range between two labels, the landing pad's label or
/// None, and the action.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CallSite {
    pub begin: String,
    pub end: String,
    pub pad: Option<String>,
    pub action: i64,
}

/// Append `site`, or extend the entry before it where both lead to the same landing pad with the
/// same action, or both to none. Between two entries stands only code that cannot unwind, as a
/// call that may gets an entry of its own, so the code in the middle may have any entry. For
/// example `invoke a() unwind %pad`, a call of a `nounwind` function and `invoke b() unwind %pad`
/// take one entry.
pub fn add_call_site(call_sites: &mut Vec<CallSite>, site: CallSite) {
    if let Some(last) = call_sites.last_mut()
        && last.pad == site.pad
        && last.action == site.action
    {
        last.end = site.end;
        return;
    }
    call_sites.push(site);
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ActionRecord {
    pub filter: i64,
    pub next: i64,
}

#[derive(Clone, Debug, Default)]
pub struct ActionTable {
    pub records: Vec<ActionRecord>,
    pub first_actions: Vec<i64>,
    pub filters: Vec<i64>,
}

/// The parts of a function's LSDA that do not depend on addresses.
#[derive(Clone, Debug)]
pub struct LsdaPlan {
    pub personality: ByteString,
    /// The type infos by type ID - 1; None is a catch-all's null.
    pub type_infos: Vec<Option<ByteString>>,
    /// The landing pad blocks, in the function's block order.
    pub pads: Vec<BlockId>,
    pub table: ActionTable,
    /// The action field of each landing pad's call sites: parallel to `pads`.
    pub actions: Vec<i64>,
}

impl LsdaPlan {
    /// The action of the call sites that land at `pad`, if it is one of the plan's landing pads.
    pub fn action(&self, pad: BlockId) -> Option<i64> {
        self.pads
            .iter()
            .position(|&p| p == pad)
            .map(|i| self.actions[i])
    }
}

/// What the functions of a module refer to through indirections.
#[derive(Debug, Default)]
pub struct ModuleExceptions {
    pub personalities: BTreeSet<ByteString>,
    pub type_infos: BTreeSet<ByteString>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
enum ClauseKind {
    Catch,
    Filter,
}

/// A `catch` of one type info, or a `filter` of a list of them.
#[derive(Clone, Debug)]
struct Clause {
    kind: ClauseKind,
    type_infos: Vec<Option<ByteString>>,
}

/// The clauses of a `landingpad`, in its order, and whether it cleans up.
#[derive(Clone, Debug, Default)]
struct LandingPadActions {
    cleanup: bool,
    clauses: Vec<Clause>,
}

/// The type infos of each clause of a landing pad's actions, as written in `landing_pad(...)`,
/// in the order of the clauses; `None` stands for null.
pub(crate) fn clause_type_infos(actions: &str) -> Option<Vec<Vec<Option<ByteString>>>> {
    Some(
        parse_actions(actions)?
            .clauses
            .into_iter()
            .map(|clause| clause.type_infos)
            .collect(),
    )
}

/// The first symbol `@name` or `@"name"` of `text`.
pub fn first_symbol(text: &str) -> Option<ByteString> {
    symbol_at(text, text.find('@')?).map(|(name, _)| name)
}

/// The symbol after the `@` at byte `at`, and the end of it.
fn symbol_at(text: &str, at: usize) -> Option<(ByteString, usize)> {
    let rest = &text[at + 1..];
    if let Some(quoted) = rest.strip_prefix('"') {
        let end = quoted.find('"')?;
        let name = crate::llvm_text::names::unescape_llvm_bytes(&quoted.as_bytes()[..end]);
        return Some((name.into(), at + 1 + 1 + end + 1));
    }
    let end = rest
        .find(|c: char| !(c.is_ascii_alphanumeric() || "_.$-".contains(c)))
        .unwrap_or(rest.len());
    Some((rest[..end].into(), at + 1 + end))
}

/// The inverse of `format_landing_pad_actions()`: `cleanup, catch @_ZTIi, catch null, filter
/// [@_ZTIc]`, the text between the parentheses of `landing_pad(...)`.
fn parse_actions(text: &str) -> Option<LandingPadActions> {
    let mut actions = LandingPadActions::default();
    let mut position = 0;
    let type_info = |position: &mut usize| -> Option<Option<ByteString>> {
        let rest = &text[*position..];
        let trimmed = rest.trim_start();
        let start = text.len() - trimmed.len();
        if let Some(after) = trimmed.strip_prefix("null") {
            *position = text.len() - after.len();
            return Some(None);
        }
        let (name, end) = symbol_at(text, start)?;
        if !trimmed.starts_with('@') {
            return None;
        }
        *position = end;
        Some(Some(name))
    };
    loop {
        let rest = text[position..].trim_start();
        if rest.is_empty() {
            return Some(actions);
        }
        if let Some(after) = rest.strip_prefix(',') {
            position = text.len() - after.len();
            continue;
        }
        if let Some(after) = rest.strip_prefix("cleanup") {
            actions.cleanup = true;
            position = text.len() - after.len();
        } else if let Some(after) = rest.strip_prefix("catch") {
            position = text.len() - after.len();
            actions.clauses.push(Clause {
                kind: ClauseKind::Catch,
                type_infos: vec![type_info(&mut position)?],
            });
        } else if let Some(after) = rest.strip_prefix("filter") {
            position = text.len() - after.len();
            let rest = text[position..].trim_start().strip_prefix('[')?;
            position = text.len() - rest.len();
            let mut infos = Vec::new();
            loop {
                let rest = text[position..].trim_start();
                position = text.len() - rest.len();
                if let Some(after) = rest.strip_prefix(']') {
                    position = text.len() - after.len();
                    break;
                }
                if let Some(after) = rest.strip_prefix(',') {
                    position = text.len() - after.len();
                    continue;
                }
                infos.push(type_info(&mut position)?);
            }
            actions.clauses.push(Clause {
                kind: ClauseKind::Filter,
                type_infos: infos,
            });
        } else {
            return None;
        }
    }
}

fn sleb128_size(mut value: i64) -> i64 {
    let mut size = 1;
    while !(-64..64).contains(&value) {
        value >>= 7;
        size += 1;
    }
    size
}

fn uleb128_size(mut value: i64) -> i64 {
    let mut size = 1;
    while value >= 128 {
        value >>= 7;
        size += 1;
    }
    size
}

fn type_id(type_infos: &[Option<ByteString>], info: &Option<ByteString>) -> i64 {
    type_infos
        .iter()
        .position(|i| i == info)
        .expect("a type info the function lists") as i64
        + 1
}

/// LLVM's `MachineFunction::getFilterIDFor()`: a filter coinciding with the tail of an existing
/// one reuses it.
fn filter_id(filters: &mut Vec<i64>, ends: &mut Vec<usize>, type_ids: &[i64]) -> i64 {
    for &end in ends.iter() {
        if end >= type_ids.len() && filters[end - type_ids.len()..end] == *type_ids {
            return -(1 + (end - type_ids.len()) as i64);
        }
    }
    let id = -(1 + filters.len() as i64);
    filters.extend_from_slice(type_ids);
    ends.push(filters.len());
    filters.push(0);
    id
}

/// The landing pad's type IDs as LLVM's `MachineFunction::addLandingPad()` lists them: 0 for a
/// cleanup that comes with clauses, then the clauses from the last, catches by type ID, filters
/// by negative filter ID.
fn type_ids(
    type_infos: &[Option<ByteString>],
    actions: &LandingPadActions,
    filters: &mut Vec<i64>,
    ends: &mut Vec<usize>,
) -> Vec<i64> {
    let mut result = if actions.cleanup && !actions.clauses.is_empty() {
        vec![0]
    } else {
        vec![]
    };
    for clause in actions.clauses.iter().rev() {
        if clause.kind == ClauseKind::Catch {
            result.push(type_id(type_infos, &clause.type_infos[0]));
        } else {
            let ids: Vec<i64> = clause
                .type_infos
                .iter()
                .map(|i| type_id(type_infos, i))
                .collect();
            result.push(filter_id(filters, ends, &ids));
        }
    }
    result
}

fn shared(left: &[i64], right: &[i64]) -> usize {
    left.iter().zip(right).take_while(|(a, b)| a == b).count()
}

/// The action records, the first action of each of `pads` and the exception specifications, as
/// LLVM's `computeActionsTable()` builds them: each landing pad's records chain from its last
/// type ID back to its first, so landing pads whose type IDs start alike share the tail of the
/// chain.
fn action_table(type_infos: &[Option<ByteString>], pads: &[LandingPadActions]) -> ActionTable {
    let mut table = ActionTable::default();
    let mut ends = Vec::new();
    let pad_ids: Vec<Vec<i64>> = pads
        .iter()
        .map(|pad| type_ids(type_infos, pad, &mut table.filters, &mut ends))
        .collect();
    let mut offsets = Vec::new();
    let mut offset = -1;
    for &id in &table.filters {
        offsets.push(offset);
        offset -= uleb128_size(id);
    }
    // The record before each record in its chain, by index; -1 for none.
    let mut previous_records: Vec<i64> = Vec::new();
    let mut first_actions = vec![0; pads.len()];
    let mut size_actions = 0;
    let mut first_action = 0;
    let mut previous: Option<&Vec<i64>> = None;
    let mut order: Vec<usize> = (0..pads.len()).collect();
    order.sort_by(|&a, &b| pad_ids[a].cmp(&pad_ids[b]));
    for index in order {
        let ids = &pad_ids[index];
        let shared_count = previous.map_or(0, |previous| shared(ids, previous));
        let mut site_size = 0;
        if shared_count < ids.len() {
            let mut size_action = 0;
            let mut previous_action: i64 = -1;
            if shared_count > 0 {
                let previous = previous.expect("a previous landing pad");
                previous_action = table.records.len() as i64 - 1;
                let record = table.records[previous_action as usize];
                size_action = sleb128_size(record.next) + sleb128_size(record.filter);
                for _ in shared_count..previous.len() {
                    let record = table.records[previous_action as usize];
                    size_action -= sleb128_size(record.filter);
                    size_action += -record.next;
                    previous_action = previous_records[previous_action as usize];
                }
            }
            for &id in &ids[shared_count..] {
                let value = if id < 0 {
                    offsets[(-1 - id) as usize]
                } else {
                    id
                };
                let value_size = sleb128_size(value);
                let next_action = if size_action != 0 {
                    -(size_action + value_size)
                } else {
                    0
                };
                size_action = value_size + sleb128_size(next_action);
                site_size += size_action;
                table.records.push(ActionRecord {
                    filter: value,
                    next: next_action,
                });
                previous_records.push(previous_action);
                previous_action = table.records.len() as i64 - 1;
            }
            first_action = size_actions + site_size - size_action + 1;
        }
        first_actions[index] = first_action;
        size_actions += site_size;
        previous = Some(ids);
    }
    table.first_actions = first_actions;
    table
}

/// The plan of a function with landing pads that say what they catch; None for one without.
pub fn lsda_plan(cx: &Context, function: &MIFunction) -> Option<LsdaPlan> {
    let type_infos = function.type_infos.as_ref()?;
    let personality = first_symbol(function.personality.as_deref()?)?;
    let mut pads = Vec::new();
    let mut actions = Vec::new();
    for &block in function.blocks(cx) {
        if let Some(text) = &cx.block(block).properties.landing_pad_actions {
            pads.push(block);
            actions.push(parse_actions(text)?);
        }
    }
    if pads.is_empty() {
        return None;
    }
    let table = action_table(type_infos, &actions);
    let first = table.first_actions.clone();
    Some(LsdaPlan {
        personality,
        type_infos: type_infos.clone(),
        pads,
        table,
        actions: first,
    })
}

/// Whether `operation` is an invoke (a call whose terminator has a normal and an unwind edge).
pub fn is_invoke(cx: &Context, operation: OperationId) -> bool {
    opcode_of(cx, operation).is_some_and(|opcode| opcode.info().control_flow == ControlFlow::Invoke)
}

/// What the LSDA says, as notes (`--print-analysis=x86.lsda.exception_table`): the type table on
/// the entry block, each landing pad's action on it and the landing pad of each invoke on the
/// invoke. Call-site ranges are addresses; the emitted assembly has them.
pub fn exception_table_notes(cx: &Context, function: &MIFunction) -> Notes {
    let mut notes = Notes::default();
    let Some(plan) = lsda_plan(cx, function) else {
        return notes;
    };
    let Some(entry) = function.entry(cx) else {
        return notes;
    };
    let infos: Vec<String> = plan
        .type_infos
        .iter()
        .map(|i| {
            i.as_ref()
                .map_or("null".to_string(), |i| format!("@{}", i.escaped()))
        })
        .collect();
    notes.add(
        NoteItem::Block(entry),
        format!(
            "personality @{}, types [{}]",
            plan.personality.escaped(),
            infos.join(", ")
        ),
    );
    if !plan.table.filters.is_empty() {
        let filters: Vec<String> = plan.table.filters.iter().map(|f| f.to_string()).collect();
        notes.add(
            NoteItem::Block(entry),
            format!("filters [{}]", filters.join(", ")),
        );
    }
    if !plan.table.records.is_empty() {
        let records: Vec<String> = plan
            .table
            .records
            .iter()
            .map(|r| format!("({}, {})", r.filter, r.next))
            .collect();
        notes.add(
            NoteItem::Block(entry),
            format!("actions {}", records.join(", ")),
        );
    }
    for (&pad, &action) in plan.pads.iter().zip(&plan.actions) {
        notes.add(NoteItem::Block(pad), format!("action {action}"));
    }
    for &block in function.blocks(cx) {
        for &operation in cx.block(block).operations() {
            if !is_invoke(cx, operation) {
                continue;
            }
            let Some(&edge) = cx.block(block).outgoing().get(1) else {
                continue;
            };
            let pad = cx.edge(edge).dest;
            if plan.action(pad).is_some() {
                notes.add(
                    NoteItem::Operation(operation),
                    format!("lands at ^{}", cx.block(pad).label.escaped()),
                );
            }
        }
    }
    notes
}

/// A GOT entry writes the type symbol and, if needed, the displacement field label.
type GotEntry = fn(&mut ByteString, &ByteString, &ByteString);
pub struct LsdaFormat {
    pub section: &'static str,
    pub encoding: u32,
    /// Indirect PC-relative pointer, sdata4 or sdata8.
    pub indirect: u32,
    pub got_entry: Option<GotEntry>,
}
impl LsdaFormat {
    pub fn stubs(&self) -> bool {
        self.got_entry.is_none()
    }
}
const OMIT: u32 = 0xFF;
const ULEB128: u32 = 0x01;

pub fn stub_name(type_info: &[u8], private_label: &dyn Fn(&[u8]) -> ByteString) -> ByteString {
    private_label(&bformat!("{}.DW.stub", Raw(type_info)))
}

pub fn personality_reference(personality: &[u8]) -> ByteString {
    bformat!("DW.ref.{}", Raw(personality))
}

/// The LSDA `.Lexception<number>` of a function whose code starts at the label `function_begin`.
/// `symbol` maps an IR symbol to its assembly name, `private_label` makes a private label,
/// `section` is the section directive. Type infos reached through stubs are added to `module`.
#[allow(clippy::too_many_arguments)]
pub fn write_lsda(
    out: &mut ByteString,
    plan: &LsdaPlan,
    call_sites: &[CallSite],
    number: usize,
    function_begin: &str,
    symbol: &dyn Fn(&[u8]) -> ByteString,
    private_label: &dyn Fn(&[u8]) -> ByteString,
    section: &[u8],
    module: &mut ModuleExceptions,
    format: &LsdaFormat,
) {
    let table = &plan.table;
    let infos = &plan.type_infos;
    let has_types = !infos.is_empty() || !table.filters.is_empty();
    let label = private_label(format!("exception{number}").as_bytes());
    let ttbase = private_label(format!("ttbase{number}").as_bytes());
    let ttbase_reference = private_label(format!("ttbaseref{number}").as_bytes());
    let cst_begin = private_label(format!("cst_begin{number}").as_bytes());
    let cst_end = private_label(format!("cst_end{number}").as_bytes());
    bwrite!(out, "{}\n\t.p2align\t2, 0x0\n", Raw(section));
    bwrite!(out, "GCC_except_table{}:\n{}:\n", number, label);
    let _ = writeln!(out, "\t.byte\t{OMIT}");
    if has_types {
        let _ = writeln!(out, "\t.byte\t{}", format.indirect);
        bwrite!(
            out,
            "\t.uleb128 {}-{}\n{}:\n",
            ttbase,
            ttbase_reference,
            ttbase_reference
        );
    } else {
        let _ = writeln!(out, "\t.byte\t{OMIT}");
    }
    bwrite!(
        out,
        "\t.byte\t{}\n\t.uleb128 {}-{}\n",
        ULEB128,
        cst_end,
        cst_begin
    );
    bwrite!(out, "{}:\n", cst_begin);
    for site in call_sites {
        let _ = writeln!(out, "\t.uleb128 {}-{function_begin}", site.begin);
        let _ = writeln!(out, "\t.uleb128 {}-{}", site.end, site.begin);
        match &site.pad {
            None => out.push_str("\t.byte\t0\n"),
            Some(pad) => {
                let _ = writeln!(out, "\t.uleb128 {pad}-{function_begin}");
            }
        }
        let _ = writeln!(out, "\t.uleb128 {}", site.action);
    }
    bwrite!(out, "{}:\n", cst_end);
    for record in &table.records {
        let _ = write!(
            out,
            "\t.sleb128 {}\n\t.sleb128 {}\n",
            record.filter, record.next
        );
    }
    if !has_types {
        return;
    }
    out.push_str("\t.p2align\t2, 0x0\n");
    let directive = match format.indirect & 0xF {
        0xB => ".long",
        0xC => ".quad",
        _ => unreachable!("unsupported type entry width"),
    };
    for (index, info) in infos.iter().rev().enumerate() {
        let Some(info) = info else {
            let _ = writeln!(out, "\t{directive}\t0");
            continue;
        };
        if let Some(got_entry) = format.got_entry {
            let field = private_label(format!("ttref{number}_{index}").as_bytes());
            got_entry(out, &symbol(info), &field);
            continue;
        }
        module.type_infos.insert(info.clone());
        bwrite!(
            out,
            "\t{}\t{}-.\n",
            directive,
            stub_name(&symbol(info), private_label)
        );
    }
    bwrite!(out, "{}:\n", ttbase);
    for id in &table.filters {
        let _ = writeln!(out, "\t.uleb128 {id}");
    }
}

/// The type info stubs and the personality references of a module (`x86_emit_exception_data`
/// without its `stubs` check: the caller skips it for formats without stubs).
pub fn write_module_exception_data(
    out: &mut ByteString,
    module: &ModuleExceptions,
    symbol: &dyn Fn(&[u8]) -> ByteString,
    private_label: &dyn Fn(&[u8]) -> ByteString,
) {
    if !module.type_infos.is_empty() {
        out.push_str(".data\n\t.p2align\t3, 0x0\n");
        for info in &module.type_infos {
            let name = symbol(info);
            bwrite!(
                out,
                "{}:\n\t.quad\t{}\n",
                stub_name(&name, private_label),
                name
            );
        }
    }
    for personality in &module.personalities {
        let name = symbol(personality);
        let reference = personality_reference(&name);
        bwrite!(out, ".hidden\t{}\n.weak\t{}\n", reference, reference);
        bwrite!(
            out,
            ".section\t.data.{},\"awG\",@progbits,{},comdat\n",
            reference,
            reference
        );
        bwrite!(out, "\t.p2align\t3, 0x0\n.type\t{},@object\n", reference);
        bwrite!(
            out,
            ".size\t{}, 8\n{}:\n\t.quad\t{}\n",
            reference,
            reference,
            name
        );
    }
}
