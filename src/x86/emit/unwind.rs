//! Call frame information of the final code (Python `x86/unwind.py`, doc/x86_unwind.md).
//!
//! [`cfi_rows`] reads a laid-out function as the emitter is about to write it and says which
//! `.cfi_*` directives go where: at the top of a block whose description differs from where the
//! block before it in the layout left off, and after each instruction behind which it changes.
//! It needs nothing but the MIR.
//!
//! A row describes the frame before an instruction: the CFA, the stack pointer before the call
//! that entered the function, and where the caller's value of each callee-saved register is.
//! Forward data flows over the blocks find both: one follows how far RSP, and RBP where a frame
//! pointer is set up, are from the CFA; the other follows which registers and frame slots, named
//! by their offset from the CFA, hold each caller's value. Each row names one location per
//! register, a slot in preference, then the register itself, then another register, keeping the
//! location it named before while that stays valid. At a call the row has to hold after it too.

use crate::hash::HashMap;
use std::collections::BTreeSet;
use std::rc::Rc;

use crate::graph::dfs::postorder;
use crate::ir::{BlockId, OperationId, Trait, ValueId};
use crate::mir::notes::{NoteItem, Notes};
use crate::mir::{Context, FunctionProperty, MIFunction, Type};
use crate::x86::access::operand_value;
use crate::x86::callee_saves::{PUSH_ORDER, register_operand, register_result};
use crate::x86::extension_analysis::{int_property, memory_property, opcode_of};
use crate::x86::instructions::{
    ADD64ri32, LEA64r, MOV64mr, MOV64rm, MOV64rr, OperandSpec, POP64r, PUSH64r, SUB64ri32,
    XCHG64rr, traits,
};
use crate::x86::regalloc::support::assigned_register;
use crate::x86::registers::{CLS_GR64, R_RBP, R_RSP, Register};
use crate::x86::schedule::normal::clobbered_register_units;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CfiKind {
    /// CFA = register + offset.
    DefCfa,
    /// CFA = the CFA's register + offset.
    DefCfaOffset,
    /// CFA = register + the CFA's offset.
    DefCfaRegister,
    /// The caller's value of register is at CFA + offset.
    Offset,
    /// The caller's value of register is in register `other`.
    Register,
    /// The caller's value of register is in itself, the CIE's rule.
    Restore,
    /// The caller's value of register is lost.
    Undefined,
}

impl CfiKind {
    fn name(self) -> &'static str {
        match self {
            Self::DefCfa => "def_cfa",
            Self::DefCfaOffset => "def_cfa_offset",
            Self::DefCfaRegister => "def_cfa_register",
            Self::Offset => "offset",
            Self::Register => "register",
            Self::Restore => "restore",
            Self::Undefined => "undefined",
        }
    }
    fn has_offset(self) -> bool {
        matches!(self, Self::DefCfa | Self::DefCfaOffset | Self::Offset)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CfiDirective {
    pub kind: CfiKind,
    pub register: Option<Register>,
    pub offset: i64,
    pub other: Option<Register>,
}

impl CfiDirective {
    /// The directive as the assembler reads it, e.g. `.cfi_def_cfa_offset 16`, without
    /// indentation.
    pub fn assembly(&self) -> String {
        let mut arguments: Vec<String> = [self.register, self.other]
            .into_iter()
            .flatten()
            .map(|register| format!("%{}", register.info().asm_name))
            .collect();
        if self.kind.has_offset() {
            arguments.push(self.offset.to_string());
        }
        format!(".cfi_{} {}", self.kind.name(), arguments.join(", "))
    }
}

/// The directives at the top of blocks and after operations (only blocks and operations of the
/// laid-out function that are emitted, and only where a row changes).
#[derive(Debug, Default)]
pub struct CfiRows {
    pub at_top: HashMap<BlockId, Vec<CfiDirective>>,
    pub after: HashMap<OperationId, Vec<CfiDirective>>,
}

/// Whether the function has unwind tables (Python `X86Policy.unwind_table`): not naked, and
/// `uwtable`, no `nounwind`, or a personality.
pub fn has_unwind_table(function: &MIFunction) -> bool {
    let attributes = function.attributes.as_deref().unwrap_or("");
    if crate::x86::naked::is_naked(function) {
        return false;
    }
    attributes
        .split_whitespace()
        .any(|a| a.starts_with("uwtable"))
        || !attributes.split_whitespace().any(|a| a == "nounwind")
        || function.personality.is_some()
}

// The return address the call pushed: on entry RSP is 8 below the CFA.
const ENTRY_OFFSET: i64 = -8;
const SLOT: i64 = 8;
// The bytes below RSP that the System V x86-64 ABI keeps signal handlers from overwriting.
const RED_ZONE: i64 = 128;

/// Where a caller's value is: a full 64-bit register, or the 8-byte frame slot at this offset
/// from the CFA.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
enum Location {
    Register(Register),
    Slot(i64),
}

type Locations = BTreeSet<Location>;

/// How far RSP and RBP are from the CFA (their value minus it), where known.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Frame {
    rsp: Option<i64>,
    rbp: Option<i64>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
struct State {
    frame: Frame,
    /// For each register of `PUSH_ORDER`, where its caller's value is. The list and each set
    /// are shared between the states of consecutive instructions that change none of them.
    locations: Rc<Vec<Rc<Locations>>>,
}

/// The CFA rule, CFA = register + offset, and for each register of `PUSH_ORDER` the location
/// named for its caller's value, None for none.
#[derive(Clone, Debug, PartialEq, Eq)]
struct Row {
    register: Register,
    offset: i64,
    saved: Vec<Option<Location>>,
}

fn entry_state() -> State {
    State {
        frame: Frame {
            rsp: Some(ENTRY_OFFSET),
            rbp: None,
        },
        locations: Rc::new(
            PUSH_ORDER
                .iter()
                .map(|&r| Rc::new(BTreeSet::from([Location::Register(r)])))
                .collect(),
        ),
    }
}

fn initial_row() -> Row {
    Row {
        register: R_RSP,
        offset: -ENTRY_OFFSET,
        saved: PUSH_ORDER
            .iter()
            .map(|&r| Some(Location::Register(r)))
            .collect(),
    }
}

fn defines(cx: &Context, operation: OperationId, register: Register) -> bool {
    cx.operation(operation)
        .results()
        .iter()
        .any(|&r| assigned_register(cx, r) == Some(register))
}

fn offset_of(register: Option<Register>, frame: &Frame) -> Option<i64> {
    match register {
        Some(r) if r == R_RSP => frame.rsp,
        Some(r) if r == R_RBP => frame.rbp,
        _ => None,
    }
}

fn defined_offset(cx: &Context, operation: OperationId, frame: &Frame) -> Option<i64> {
    let opcode = opcode_of(cx, operation)?;
    if opcode == PUSH64r {
        return frame.rsp.map(|rsp| rsp - SLOT);
    }
    if opcode == POP64r {
        return frame.rsp.map(|rsp| rsp + SLOT);
    }
    if opcode == ADD64ri32 || opcode == SUB64ri32 {
        let source = offset_of(
            assigned_register(
                cx,
                operand_value(cx, operation, register_operand(ADD64ri32, "src1")),
            ),
            frame,
        )?;
        let size = int_property(cx, operation, "src2")? as i64;
        return Some(if opcode == ADD64ri32 {
            source + size
        } else {
            source - size
        });
    }
    if opcode == LEA64r {
        return slot(cx, operation, "src", frame);
    }
    if opcode == MOV64rr {
        return offset_of(
            assigned_register(cx, operand_value(cx, operation, 0)),
            frame,
        );
    }
    None
}

fn step_frame(cx: &Context, operation: OperationId, frame: &Frame) -> Frame {
    let (mut rsp, mut rbp) = (frame.rsp, frame.rbp);
    if defines(cx, operation, R_RSP) {
        rsp = defined_offset(cx, operation, frame);
    }
    if defines(cx, operation, R_RBP) {
        // A pop into RBP defines RSP too; only the RSP result moves by 8.
        rbp = if opcode_of(cx, operation) == Some(POP64r) {
            None
        } else {
            defined_offset(cx, operation, frame)
        };
    }
    Frame { rsp, rbp }
}

/// The offset from the CFA that the address `name` of `operation` names, if it is a constant
/// distance from RSP or RBP and that one's is known.
fn slot(cx: &Context, operation: OperationId, name: &str, frame: &Frame) -> Option<i64> {
    let address = memory_property(cx, operation, name).expect("an address property");
    let displacement = address.address.as_ref();
    if address.base < 0
        || address.index >= 0
        || address.segment.is_some()
        || displacement.is_some_and(|d| d.target != crate::x86::operands::AddressTarget::None)
    {
        return None;
    }
    let base = offset_of(
        assigned_register(cx, operand_value(cx, operation, address.base as usize)),
        frame,
    )?;
    Some(base + displacement.map_or(0, |d| d.offset))
}

/// A full 64-bit general purpose register, which can hold a caller's value.
fn gr64(register: Option<Register>) -> Option<Register> {
    register.filter(|&r| CLS_GR64.contains(r))
}

/// The full register `value` is in, if it is in one.
fn whole(cx: &Context, value: ValueId) -> Option<Register> {
    let subregister = match &cx.value(value).ty {
        Type::Class(class) => class.subregister.is_some(),
        Type::Register(fixed) => fixed.subregister.is_some(),
        _ => false,
    };
    if subregister {
        return None;
    }
    gr64(assigned_register(cx, value))
}

/// The frame byte ranges an operation stores to, as offsets from the CFA; None where it stores
/// relative to RSP at an unknown distance.
type Ranges = Option<Vec<(i64, i64)>>;

/// The register units `operation` writes, and the frame ranges it stores to. A store through any
/// other pointer, or with an index, cannot reach a slot holding a caller's value.
fn written(
    cx: &Context,
    operation: OperationId,
    frame: &Frame,
) -> (crate::x86::registers::RegisterUnits, Ranges) {
    let mut units = clobbered_register_units(cx, operation);
    for &value in cx.operation(operation).results() {
        if let Some(register) = assigned_register(cx, value) {
            units.insert(&register.units());
        }
    }
    let Some(opcode) = opcode_of(cx, operation) else {
        return (units, Some(Vec::new()));
    };
    if opcode == PUSH64r {
        return (units, frame.rsp.map(|rsp| vec![(rsp - SLOT, rsp)]));
    }
    let mut ranges = Vec::new();
    if !opcode.info().has_trait(traits::MAY_STORE) {
        return (units, Some(ranges));
    }
    for spec in opcode.info().operands() {
        let OperandSpec::Address { name, bits, .. } = spec else {
            continue;
        };
        if name.is_empty() {
            continue;
        }
        let address = memory_property(cx, operation, name).expect("an address property");
        let base = (address.base >= 0)
            .then(|| assigned_register(cx, operand_value(cx, operation, address.base as usize)))
            .flatten();
        if address.index >= 0
            || !(base == Some(R_RSP) || (base == Some(R_RBP) && frame.rbp.is_some()))
        {
            // Through a pointer or into an array: neither reaches a slot holding a caller's
            // value. RBP is a pointer like any other unless it is the frame pointer.
            continue;
        }
        if base == Some(R_RSP) && frame.rsp.is_none() {
            // Only dynamic allocas lose RSP's distance, and what they store relative to RSP is
            // a call's stack argument.
            continue;
        }
        let Some(start) = slot(cx, operation, name, frame) else {
            return (units, None);
        };
        ranges.push((start, start + i64::from(*bits).div_euclid(8).max(1)));
    }
    (units, Some(ranges))
}

fn kept(
    location: Location,
    units: &crate::x86::registers::RegisterUnits,
    ranges: &Ranges,
    rsp: Option<i64>,
    call: bool,
) -> bool {
    let slot = match location {
        Location::Register(register) => return !register.units().intersects(units),
        Location::Slot(slot) => slot,
    };
    let Some(ranges) = ranges else { return false };
    if ranges
        .iter()
        .any(|&(start, end)| start < slot + SLOT && slot < end)
    {
        return false;
    }
    // Where RSP's distance is unknown, a dynamic alloca has moved it below the frame. Below RSP,
    // a call's return address and the callee's frame overwrite a slot; a signal handler's frame
    // does only beyond the red zone, so a pop leaves its slot valid.
    let Some(rsp) = rsp else { return true };
    slot >= if call { rsp } else { rsp - RED_ZONE }
}

/// Where `operation` copies a caller's value held in `locations`.
fn copied(
    cx: &Context,
    operation: OperationId,
    frame: &Frame,
    locations: &Locations,
) -> Vec<Location> {
    if opcode_of(cx, operation) == Some(XCHG64rr) {
        // Parallel-copy resolution can exchange two full registers. Both old contents move, even
        // though each operand is tied to its own overwritten physical register.
        let mut copied = Vec::new();
        for (source, destination) in [("src1", "dst2"), ("src2", "dst1")] {
            let source = whole(
                cx,
                operand_value(cx, operation, register_operand(XCHG64rr, source)),
            );
            let destination = gr64(assigned_register(
                cx,
                cx.operation(operation).results()[register_result(XCHG64rr, destination)],
            ));
            if let (Some(source), Some(destination)) = (source, destination)
                && locations.contains(&Location::Register(source))
            {
                copied.push(Location::Register(destination));
            }
        }
        return copied;
    }
    copied_one(cx, operation, frame, locations)
        .into_iter()
        .collect()
}

/// [`copied`] of an instruction copying one register or slot.
fn copied_one(
    cx: &Context,
    operation: OperationId,
    frame: &Frame,
    locations: &Locations,
) -> Option<Location> {
    let opcode = opcode_of(cx, operation)?;
    if opcode == MOV64rr {
        let source = whole(cx, operand_value(cx, operation, 0))?;
        let destination = gr64(assigned_register(cx, cx.operation(operation).results()[0]))?;
        if locations.contains(&Location::Register(source)) {
            return Some(Location::Register(destination));
        }
    } else if opcode == PUSH64r {
        let source = whole(
            cx,
            operand_value(cx, operation, register_operand(PUSH64r, "reg")),
        )?;
        let rsp = frame.rsp?;
        if locations.contains(&Location::Register(source)) {
            return Some(Location::Slot(rsp - SLOT));
        }
    } else if opcode == POP64r {
        let destination = gr64(assigned_register(
            cx,
            cx.operation(operation).results()[register_result(POP64r, "reg")],
        ))?;
        if locations.contains(&Location::Slot(frame.rsp?)) {
            return Some(Location::Register(destination));
        }
    } else if opcode == MOV64mr {
        let source = whole(
            cx,
            operand_value(cx, operation, register_operand(MOV64mr, "src")),
        )?;
        if locations.contains(&Location::Register(source)) {
            return slot(cx, operation, "dst", frame).map(Location::Slot);
        }
    } else if opcode == MOV64rm {
        let slot = slot(cx, operation, "src", frame)?;
        let destination = gr64(assigned_register(
            cx,
            cx.operation(operation).results()[register_result(MOV64rm, "dst")],
        ))?;
        if locations.contains(&Location::Slot(slot)) {
            return Some(Location::Register(destination));
        }
    }
    None
}

/// The state after `operation`.
fn step(cx: &Context, operation: OperationId, state: &State) -> State {
    let frame = state.frame;
    let after = step_frame(cx, operation, &frame);
    let (units, ranges) = written(cx, operation, &frame);
    let call = opcode_of(cx, operation).is_some_and(|o| o.info().has_trait(traits::IS_CALL));
    // Most instructions neither overwrite a location nor copy a value to a new one: then the
    // state keeps the sets, and the list too if none changes.
    let mut locations: Option<Vec<Rc<Locations>>> = None;
    for (index, held) in state.locations.iter().enumerate() {
        let copies = copied(cx, operation, &frame, held);
        if held
            .iter()
            .all(|&l| kept(l, &units, &ranges, after.rsp, call))
            && copies.iter().all(|new| held.contains(new))
        {
            continue;
        }
        let mut kept_locations: Locations = held
            .iter()
            .copied()
            .filter(|&l| kept(l, &units, &ranges, after.rsp, call))
            .collect();
        kept_locations.extend(copies);
        if kept_locations != **held {
            locations.get_or_insert_with(|| state.locations.to_vec())[index] =
                Rc::new(kept_locations);
        }
    }
    let locations = match locations {
        Some(locations) => Rc::new(locations),
        None => Rc::clone(&state.locations),
    };
    State {
        frame: after,
        locations,
    }
}

/// A forward data flow's value at the top of each block reachable from the entry, starting
/// optimistically from what the first path brings.
fn solve<T: Clone + PartialEq>(
    cx: &Context,
    entry_block: BlockId,
    entry: T,
    step: impl Fn(BlockId, &T) -> T,
    meet: impl Fn(&T, &T) -> T,
) -> HashMap<BlockId, T> {
    let mut order = postorder([entry_block], |b| cx.successors_iter(b));
    order.reverse();
    let mut at_entry: HashMap<BlockId, T> = HashMap::from_iter([(entry_block, entry)]);
    let mut changed = true;
    while changed {
        changed = false;
        for &block in &order {
            let Some(value) = at_entry.get(&block) else {
                continue;
            };
            let value = step(block, value);
            for successor in cx.successors(block) {
                let merged = match at_entry.get(&successor) {
                    None => value.clone(),
                    Some(known) => meet(known, &value),
                };
                if at_entry.get(&successor) != Some(&merged) {
                    at_entry.insert(successor, merged);
                    changed = true;
                }
            }
        }
    }
    at_entry
}

fn instructions(cx: &Context, block: BlockId) -> impl Iterator<Item = OperationId> + '_ {
    cx.block(block)
        .operations()
        .iter()
        .copied()
        .filter(|&o| !cx.has_trait(o, &Trait::Unscheduled))
}

/// Both states enter one block, whose frame is already known.
fn meet_locations(a: &State, b: &State) -> State {
    if Rc::ptr_eq(&a.locations, &b.locations) {
        return a.clone();
    }
    State {
        frame: a.frame,
        locations: Rc::new(
            a.locations
                .iter()
                .zip(b.locations.iter())
                .map(|(x, y)| common_locations(x, y))
                .collect(),
        ),
    }
}

fn common_locations(a: &Rc<Locations>, b: &Rc<Locations>) -> Rc<Locations> {
    if Rc::ptr_eq(a, b) {
        Rc::clone(a)
    } else {
        Rc::new(a.intersection(b).copied().collect())
    }
}

fn meet_frames(a: &Frame, b: &Frame) -> Frame {
    Frame {
        rsp: if a.rsp == b.rsp { a.rsp } else { None },
        rbp: if a.rbp == b.rbp { a.rbp } else { None },
    }
}

/// The state at the top of each block reachable from the entry. The frame comes first, to its
/// fixed point: which stores reach which slots depends on it.
fn states_at_entry(cx: &Context, entry: BlockId) -> HashMap<BlockId, State> {
    let initial = entry_state();
    let frames = solve(
        cx,
        entry,
        initial.frame,
        |block, frame: &Frame| {
            instructions(cx, block).fold(*frame, |frame, op| step_frame(cx, op, &frame))
        },
        meet_frames,
    );
    let states = solve(
        cx,
        entry,
        initial,
        |block, state: &State| {
            let mut state = State {
                frame: frames[&block],
                locations: state.locations.clone(),
            };
            for operation in instructions(cx, block) {
                state = step(cx, operation, &state);
            }
            state
        },
        meet_locations,
    );
    states
        .into_iter()
        .map(|(block, state)| {
            (
                block,
                State {
                    frame: frames[&block],
                    locations: state.locations,
                },
            )
        })
        .collect()
}

/// What `cfi_rows` starts from at the top of a block (Python's `unwind_entry_states`): how far
/// the stack and frame pointers are from the CFA, and where the callers' values of the
/// callee-saved registers are. Blocks with equal states and equal instructions have the same
/// rows, so one can stand for the other (block merging).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct EntryState(State);

/// A state of [`unwind_entry_states`] as it is behind `operations`, the first instructions of the
/// block it belongs to (Python's `unwind_state_after`).
pub fn unwind_state_after(
    cx: &Context,
    state: &EntryState,
    operations: &[OperationId],
) -> EntryState {
    let mut state = state.0.clone();
    for &operation in operations {
        if !cx.has_trait(operation, &Trait::Unscheduled) {
            state = step(cx, operation, &state);
        }
    }
    EntryState(state)
}

/// [`EntryState`] for each block reachable from the entry.
pub fn unwind_entry_states(cx: &Context, function: &MIFunction) -> HashMap<BlockId, EntryState> {
    let Some(entry) = function.entry(cx) else {
        return HashMap::default();
    };
    states_at_entry(cx, entry)
        .into_iter()
        .map(|(block, state)| (block, EntryState(state)))
        .collect()
}

/// A slot first, then the register itself, then another register; the current one first among
/// equals.
fn rank(
    location: Location,
    register: Register,
    current: Option<Location>,
) -> (u8, bool, i64, &'static str) {
    match location {
        Location::Slot(slot) => (0, Some(location) != current, slot, ""),
        Location::Register(r) => (
            if r == register { 1 } else { 2 },
            Some(location) != current,
            0,
            r.name(),
        ),
    }
}

fn choose(
    register: Register,
    candidates: &Locations,
    current: Option<Location>,
) -> Option<Location> {
    candidates
        .iter()
        .copied()
        .min_by_key(|&l| rank(l, register, current))
}

fn row(
    state: &State,
    after: Option<&State>,
    call: bool,
    current: &Row,
    function: &MIFunction,
    frame_pointer: bool,
    kept: &[Register],
) -> Result<Row, String> {
    let frame = state.frame;
    // While the frame pointer is established, the CFA is described relative to RBP.
    let (register, offset) = if let Some(rbp) = frame.rbp.filter(|_| frame_pointer) {
        (R_RBP, -rbp)
    } else if let Some(rsp) = frame.rsp {
        (R_RSP, -rsp)
    } else if let Some(rbp) = frame.rbp {
        (R_RBP, -rbp)
    } else {
        return Err(format!(
            "@{}: the CFA is neither RSP- nor RBP-relative here",
            function.name.escaped()
        ));
    };
    let mut saved = Vec::new();
    for (index, &register_saved) in PUSH_ORDER.iter().enumerate() {
        if !kept.contains(&register_saved) {
            // The caller does not expect it back (preserve_none): the rows keep the CIE's rule,
            // as llc's do.
            saved.push(current.saved[index]);
            continue;
        }
        let held = &state.locations[index];
        let both = match after {
            None => Rc::clone(held),
            Some(after) => common_locations(held, &after.locations[index]),
        };
        let candidates = if !both.is_empty() || call {
            &both
        } else {
            held
        };
        let location = choose(register_saved, candidates, current.saved[index]);
        if location.is_none() && call {
            return Err(format!(
                "@{}: the caller's {} is lost at a call",
                function.name.escaped(),
                register_saved.name()
            ));
        }
        saved.push(location);
    }
    Ok(Row {
        register,
        offset,
        saved,
    })
}

fn directives(old: &Row, new: &Row) -> Vec<CfiDirective> {
    let mut directives = Vec::new();
    let plain = |kind, register, offset, other| CfiDirective {
        kind,
        register,
        offset,
        other,
    };
    if old.register != new.register || old.offset != new.offset {
        directives.push(if old.register == new.register {
            plain(CfiKind::DefCfaOffset, None, new.offset, None)
        } else if old.offset == new.offset {
            plain(CfiKind::DefCfaRegister, Some(new.register), 0, None)
        } else {
            plain(CfiKind::DefCfa, Some(new.register), new.offset, None)
        });
    }
    for ((&register, &before), &location) in PUSH_ORDER.iter().zip(&old.saved).zip(&new.saved) {
        if location == before {
            continue;
        }
        directives.push(match location {
            None => plain(CfiKind::Undefined, Some(register), 0, None),
            Some(Location::Slot(slot)) => plain(CfiKind::Offset, Some(register), slot, None),
            Some(Location::Register(r)) if r == register => {
                plain(CfiKind::Restore, Some(register), 0, None)
            }
            Some(Location::Register(r)) => plain(CfiKind::Register, Some(register), 0, Some(r)),
        });
    }
    directives
}

/// Whether only the never-taken edge of a `LOOP_INFINITE` leads to `block`: its trap is not
/// emitted.
fn never_reached(cx: &Context, block: BlockId) -> bool {
    let incoming = cx.block(block).incoming();
    if incoming.len() != 1 {
        return false;
    }
    let edge = incoming[0];
    let source = cx.edge(edge).source;
    cx.block(source)
        .operations()
        .last()
        .is_some_and(|&t| cx.operation(t).name == crate::mir::GenericOp::LoopInfinite.id())
        && cx.block(source).outgoing().get(1) == Some(&edge)
}

/// The rows of a laid-out function, in its block order: rows follow addresses, so each block is
/// reconciled with the one before it. An error says the frame cannot be described (Python's
/// ValueError).
pub fn cfi_rows(cx: &Context, function: &MIFunction) -> Result<CfiRows, String> {
    if !function
        .properties
        .contains(&FunctionProperty::BlocksLayouted)
    {
        return Err("cfi_rows needs blocks_layouted".into());
    }
    let mut rows = CfiRows::default();
    let blocks = function.blocks(cx);
    let Some(entry) = function.entry(cx) else {
        return Ok(rows);
    };
    let at_entry = states_at_entry(cx, entry);
    let frame_pointer = crate::x86::policy::X86Policy::of_function(function).is_ok_and(|policy| {
        policy.decide_frame_pointer(cx, function) == crate::x86::policy::FramePointerKind::All
    });
    let mut emitted = initial_row();
    let kept = crate::x86::callee_saves::saved_registers(cx, function);
    for &block in blocks[..blocks.len() - 1]
        .iter()
        .filter(|&&b| !never_reached(cx, b) && !crate::mir::returns_twice::is_dispatch(cx, b))
    {
        let Some(state) = at_entry.get(&block) else {
            continue;
        };
        let mut state = state.clone();
        let mut previous: Option<OperationId> = None;
        for operation in instructions(cx, block) {
            let after = step(cx, operation, &state);
            let terminator = cx.has_trait(operation, &Trait::Terminator);
            let call =
                opcode_of(cx, operation).is_some_and(|o| o.info().has_trait(traits::IS_CALL));
            let new = row(
                &state,
                if terminator { None } else { Some(&after) },
                call,
                &emitted,
                function,
                frame_pointer,
                &kept,
            )?;
            if new != emitted {
                let changes = directives(&emitted, &new);
                match previous {
                    None => rows.at_top.insert(block, changes),
                    Some(previous) => rows.after.insert(previous, changes),
                };
                emitted = new;
            }
            state = after;
            previous = Some(operation);
            if terminator {
                break;
            }
        }
    }
    Ok(rows)
}

/// The directives the emitter writes, as notes on the blocks and operations they belong to
/// (`--print-analysis=x86.unwind.cfi_rows`): none for a function without unwind tables.
pub fn cfi_notes(cx: &Context, function: &MIFunction) -> Result<Notes, String> {
    let mut notes = Notes::default();
    if !has_unwind_table(function) {
        return Ok(notes);
    }
    let rows = cfi_rows(cx, function)?;
    for (&block, directives) in &rows.at_top {
        for directive in directives {
            notes.add(NoteItem::Block(block), directive.assembly());
        }
    }
    for (&operation, directives) in &rows.after {
        for directive in directives {
            notes.add(NoteItem::Operation(operation), directive.assembly());
        }
    }
    Ok(notes)
}
