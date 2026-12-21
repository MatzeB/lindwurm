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
use crate::ir::{BlockId, IdMap, OperationId, Trait, ValueId};
use crate::mir::notes::{NoteItem, Notes};
use crate::mir::{Context, FunctionProperty, MIFunction, Type};
use crate::x86::access::operand_value;
use crate::x86::callee_saves::{PUSH_ORDER, register_operand, register_result};
use crate::x86::extension_analysis::{immediate_number, memory_property, opcode_of};
use crate::x86::instructions::{
    ADD64ri32, LEA64r, MOV64mr, MOV64rm, MOV64rr, OperandSpec, POP64r, PUSH64i32, PUSH64r,
    STACK_PROBE_FIXED, SUB64ri32, XCHG64rr, traits,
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
    saved: [Option<Location>; PUSH_ORDER.len()],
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
        saved: PUSH_ORDER.map(|r| Some(Location::Register(r))),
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

#[derive(Clone, Copy)]
struct FrameChange {
    rsp: bool,
    rbp: bool,
    base: Option<Register>,
    offset: Option<i64>,
    pop: bool,
}

fn frame_change(cx: &Context, operation: OperationId) -> Option<FrameChange> {
    let rsp = defines(cx, operation, R_RSP);
    let rbp = defines(cx, operation, R_RBP);
    // A mask alone kills locations but does not define a frame register.
    if !rsp && !rbp {
        return None;
    }
    let opcode = opcode_of(cx, operation);
    let (base, offset) = match opcode {
        Some(PUSH64r | PUSH64i32) => (Some(R_RSP), Some(-SLOT)),
        Some(POP64r) => (Some(R_RSP), Some(SLOT)),
        Some(STACK_PROBE_FIXED) => (
            Some(R_RSP),
            Some(
                -(immediate_number(cx, operation, "size").expect("numeric stack probe size")
                    as i64),
            ),
        ),
        Some(ADD64ri32 | SUB64ri32) => {
            let source = assigned_register(
                cx,
                operand_value(cx, operation, register_operand(ADD64ri32, "src1")),
            );
            let offset = immediate_number(cx, operation, "src2").map(|n| {
                if opcode == Some(SUB64ri32) {
                    -(n as i64)
                } else {
                    n as i64
                }
            });
            (source, offset)
        }
        Some(LEA64r) => {
            address(cx, operation, "src").map_or((None, Some(0)), |(r, d)| (Some(r), Some(d)))
        }
        Some(MOV64rr) => (
            assigned_register(cx, operand_value(cx, operation, 0)),
            Some(0),
        ),
        _ => (None, Some(0)),
    };
    Some(FrameChange {
        rsp,
        rbp,
        base,
        offset,
        pop: opcode == Some(POP64r),
    })
}

fn step_frame(change: FrameChange, frame: Frame) -> Frame {
    // When used as an ordinary register, RBP can be adjusted by a symbol.
    let value = offset_of(change.base, &frame)
        .map(|base| base + change.offset.expect("frame code moves RSP by numbers"));
    Frame {
        rsp: if change.rsp { value } else { frame.rsp },
        rbp: if !change.rbp {
            frame.rbp
        } else if change.pop {
            None
        } else {
            value
        },
    }
}

fn address(cx: &Context, operation: OperationId, name: &str) -> Option<(Register, i64)> {
    let address = memory_property(cx, operation, name).expect("an address property");
    let displacement = address.address.as_ref();
    if address.base < 0
        || address.index >= 0
        || address.segment.is_some()
        || displacement.is_some_and(|d| d.target != crate::x86::operands::AddressTarget::None)
    {
        return None;
    }
    let base = assigned_register(cx, operand_value(cx, operation, address.base as usize))?;
    Some((base, displacement.map_or(0, |d| d.offset)))
}

fn slot(cx: &Context, operation: OperationId, name: &str, frame: &Frame) -> Option<i64> {
    let (base, d) = address(cx, operation, name)?;
    Some(offset_of(Some(base), frame)? + d)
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

type Held = Rc<Vec<Rc<Locations>>>;
struct Step {
    operation: OperationId,
    after: Frame,
    units: crate::x86::registers::RegisterUnits,
    ranges: Ranges,
    copies: Vec<(Location, Location)>,
    call: bool,
}

fn written(cx: &Context, operation: OperationId) -> (Step, Option<FrameChange>) {
    let mut units = clobbered_register_units(cx, operation);
    for &value in cx.operation(operation).results() {
        if let Some(register) = assigned_register(cx, value) {
            units.insert(&register.units());
        }
    }
    let change = if units.intersects(&R_RSP.units()) || units.intersects(&R_RBP.units()) {
        frame_change(cx, operation)
    } else {
        None
    };
    (
        Step {
            operation,
            units,
            // Filled in by resolve once the incoming frame is known.
            after: Frame {
                rsp: None,
                rbp: None,
            },
            ranges: None,
            copies: Vec::new(),
            call: false,
        },
        change,
    )
}

fn stores(cx: &Context, operation: OperationId, frame: &Frame) -> Ranges {
    let Some(opcode) = opcode_of(cx, operation) else {
        return Some(Vec::new());
    };
    if matches!(opcode, PUSH64r | PUSH64i32) {
        return frame.rsp.map(|rsp| vec![(rsp - SLOT, rsp)]);
    }
    let mut ranges = Vec::new();
    if !opcode.info().has_trait(traits::MAY_STORE) {
        return Some(ranges);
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
        let start = slot(cx, operation, name, frame)?;
        ranges.push((start, start + i64::from(*bits).div_euclid(8).max(1)));
    }
    Some(ranges)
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

fn copies(
    cx: &Context,
    operation: OperationId,
    frame: &Frame,
    ranges: &Ranges,
) -> Vec<(Location, Location)> {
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
            if let (Some(source), Some(destination)) = (source, destination) {
                copied.push((Location::Register(source), Location::Register(destination)));
            }
        }
        return copied;
    }
    copied_one(cx, operation, frame, ranges)
        .into_iter()
        .collect()
}

fn copied_one(
    cx: &Context,
    operation: OperationId,
    frame: &Frame,
    ranges: &Ranges,
) -> Option<(Location, Location)> {
    let opcode = opcode_of(cx, operation)?;
    let src = |n| whole(cx, operand_value(cx, operation, n)).map(Location::Register);
    let dst = |n: usize| {
        gr64(assigned_register(cx, cx.operation(operation).results()[n])).map(Location::Register)
    };
    Some(match opcode {
        MOV64rr => (src(0)?, dst(0)?),
        PUSH64r | MOV64mr => {
            let name = if opcode == PUSH64r { "reg" } else { "src" };
            (
                src(register_operand(opcode, name))?,
                Location::Slot(ranges.as_ref()?.first()?.0),
            )
        }
        POP64r => (
            Location::Slot(frame.rsp?),
            dst(register_result(opcode, "reg"))?,
        ),
        MOV64rm => (
            Location::Slot(slot(cx, operation, "src", frame)?),
            dst(register_result(opcode, "dst"))?,
        ),
        _ => return None,
    })
}

fn resolve(cx: &Context, frame: Frame, effect: &mut Step, change: Option<FrameChange>) {
    let operation = effect.operation;
    effect.after = change.map_or(frame, |c| step_frame(c, frame));
    effect.ranges = stores(cx, operation, &frame);
    effect.copies = copies(cx, operation, &frame, &effect.ranges);
    effect.call = opcode_of(cx, operation).is_some_and(|o| o.info().has_trait(traits::IS_CALL));
}

fn step(effect: &Step, before: &Held) -> Held {
    // Most instructions neither overwrite a location nor copy a value to a new one: then the
    // state keeps the sets, and the list too if none changes.
    let mut locations: Option<Vec<Rc<Locations>>> = None;
    for (index, held) in before.iter().enumerate() {
        let copies = effect
            .copies
            .iter()
            .filter_map(|(src, dst)| held.contains(src).then_some(*dst));
        if held.iter().all(|&l| {
            kept(
                l,
                &effect.units,
                &effect.ranges,
                effect.after.rsp,
                effect.call,
            )
        }) && copies.clone().all(|new| held.contains(&new))
        {
            continue;
        }
        let mut kept_locations: Locations = held
            .iter()
            .copied()
            .filter(|&l| {
                kept(
                    l,
                    &effect.units,
                    &effect.ranges,
                    effect.after.rsp,
                    effect.call,
                )
            })
            .collect();
        kept_locations.extend(copies);
        if kept_locations != **held {
            locations.get_or_insert_with(|| before.to_vec())[index] = Rc::new(kept_locations);
        }
    }
    locations.map_or_else(|| Rc::clone(before), Rc::new)
}

/// Both fixed points visit reachable blocks in reverse postorder. The
/// emitted layout can have a different order and include unreachable blocks.
struct Order {
    blocks: Vec<BlockId>,
    index: IdMap<BlockId, usize>,
}

impl Order {
    fn new(cx: &Context, entry: BlockId) -> Self {
        let mut blocks = postorder([entry], |b| cx.successors_iter(b));
        blocks.reverse();
        let index = blocks.iter().enumerate().map(|(i, &b)| (b, i)).collect();
        Self { blocks, index }
    }
}

/// Start optimistically from what the first path brings. None means no
/// path has reached this block yet, distinct from a frame of unknown offsets.
fn solve<T: Clone + PartialEq>(
    cx: &Context,
    order: &Order,
    entry: T,
    step: impl Fn(usize, &T) -> T,
    meet: impl Fn(&T, &T) -> T,
) -> Vec<Option<T>> {
    let mut at_entry = vec![None; order.blocks.len()];
    at_entry[0] = Some(entry);
    let mut changed = true;
    while changed {
        changed = false;
        for (i, &block) in order.blocks.iter().enumerate() {
            let Some(value) = &at_entry[i] else { continue };
            let value = step(i, value);
            for successor in cx.successors_iter(block) {
                let slot = &mut at_entry[order.index[&successor]];
                let merged = match slot.as_ref() {
                    None => value.clone(),
                    Some(known) => meet(known, &value),
                };
                if slot.as_ref() != Some(&merged) {
                    *slot = Some(merged);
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
fn meet_locations(a: &Held, b: &Held) -> Held {
    if Rc::ptr_eq(a, b) {
        return a.clone();
    }
    Rc::new(
        a.iter()
            .zip(b.iter())
            .map(|(x, y)| common_locations(x, y))
            .collect(),
    )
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

struct Steps {
    effects: Vec<Step>,
    starts: Vec<usize>,
}

impl Steps {
    fn block(&self, index: usize) -> &[Step] {
        &self.effects[self.starts[index]..self.starts[index + 1]]
    }
}

/// Keep sparse frame changes separately for the first solve. A back edge
/// can invalidate a provisional stack address, so resolve transfers in
/// place only after convergence.
fn steps(cx: &Context, order: &Order, entry: Frame) -> (Vec<Option<Frame>>, Steps) {
    let count = order
        .blocks
        .iter()
        .map(|&b| cx.block(b).operations().len())
        .sum();
    let mut effects = Vec::with_capacity(count);
    let mut starts = Vec::with_capacity(order.blocks.len() + 1);
    let mut changes = Vec::new();
    let mut first = Vec::with_capacity(order.blocks.len() + 1);
    for &block in &order.blocks {
        starts.push(effects.len());
        first.push(changes.len());
        for operation in instructions(cx, block) {
            let (effect, change) = written(cx, operation);
            if let Some(change) = change {
                changes.push((effects.len(), change));
            }
            effects.push(effect);
        }
    }
    starts.push(effects.len());
    first.push(changes.len());
    let frames = solve(
        cx,
        order,
        entry,
        |i, f| {
            changes[first[i]..first[i + 1]]
                .iter()
                .fold(*f, |frame, &(_, c)| step_frame(c, frame))
        },
        meet_frames,
    );
    let mut changes = changes.into_iter().peekable();
    for (i, bounds) in starts.windows(2).enumerate() {
        let mut frame = frames[i].expect("reachable block");
        for (offset, effect) in effects[bounds[0]..bounds[1]].iter_mut().enumerate() {
            let change = changes
                .next_if(|&(position, _)| position == bounds[0] + offset)
                .map(|(_, c)| c);
            resolve(cx, frame, effect, change);
            frame = effect.after;
        }
    }
    debug_assert!(changes.next().is_none());
    (frames, Steps { effects, starts })
}

/// The state at the top of each reachable block, in solve order.
fn states_at_entry(cx: &Context, order: &Order) -> (Vec<State>, Steps) {
    let entry = entry_state();
    let (frames, steps) = steps(cx, order, entry.frame);
    let locations = solve(
        cx,
        order,
        entry.locations,
        |i, held| {
            steps
                .block(i)
                .iter()
                .fold(held.clone(), |before, effect| step(effect, &before))
        },
        meet_locations,
    );
    let states = frames
        .into_iter()
        .zip(locations)
        .map(|(frame, locations)| State {
            frame: frame.expect("reachable block"),
            locations: locations.expect("reachable block"),
        })
        .collect();
    (states, steps)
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
            let (mut effect, change) = written(cx, operation);
            resolve(cx, state.frame, &mut effect, change);
            state = State {
                frame: effect.after,
                locations: step(&effect, &state.locations),
            };
        }
    }
    EntryState(state)
}

/// [`EntryState`] for each block reachable from the entry.
pub fn unwind_entry_states(cx: &Context, function: &MIFunction) -> HashMap<BlockId, EntryState> {
    let Some(entry) = function.entry(cx) else {
        return HashMap::default();
    };
    let order = Order::new(cx, entry);
    let (states, _) = states_at_entry(cx, &order);
    order
        .blocks
        .into_iter()
        .zip(states)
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
    if candidates.len() <= 1 {
        return candidates.iter().next().copied();
    }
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
    let mut saved = current.saved;
    for (index, &register_saved) in PUSH_ORDER.iter().enumerate() {
        if !kept.contains(&register_saved) {
            // The caller does not expect it back (preserve_none): the rows keep the CIE's rule,
            // as llc's do.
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
        saved[index] = location;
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

/// The rows of a laid-out function, in its block order: rows follow addresses, so each block is
/// reconciled with the one before it. An error says the frame cannot be described (Python's
/// ValueError).
pub fn cfi_rows(
    cx: &Context,
    function: &MIFunction,
    layout: &[BlockId],
) -> Result<CfiRows, String> {
    if !function
        .properties
        .contains(&FunctionProperty::BlocksLayouted)
    {
        return Err("cfi_rows needs blocks_layouted".into());
    }
    let mut rows = CfiRows::default();
    let Some(entry) = function.entry(cx) else {
        return Ok(rows);
    };
    let order = Order::new(cx, entry);
    let (at_entry, steps) = states_at_entry(cx, &order);
    let frame_pointer = crate::x86::policy::X86Policy::of_function(function).is_ok_and(|policy| {
        policy.decide_frame_pointer(cx, function) == crate::x86::policy::FramePointerKind::All
    });
    let mut emitted = initial_row();
    let kept = crate::x86::callee_saves::saved_registers(cx, function);
    for &block in layout {
        let Some(&index) = order.index.get(&block) else {
            continue;
        };
        let mut state = at_entry[index].clone();
        let mut previous: Option<OperationId> = None;
        for effect in steps.block(index) {
            let operation = effect.operation;
            let terminator = cx.has_trait(operation, &Trait::Terminator);
            if terminator && cx.has_trait(operation, &Trait::NoCode) {
                // An `unreachable` without an instruction to describe.
                break;
            }
            let after = State {
                frame: effect.after,
                locations: step(effect, &state.locations),
            };
            let call = effect.call;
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
    let tails = crate::x86::conditional_tails::conditional_tails(cx, function, []);
    let rows = cfi_rows(cx, function, &tails.layout)?;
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

#[cfg(test)]
mod tests {
    use super::*;

    fn example(back_edge: bool) -> crate::mir::Module {
        let destination = if back_edge { "save" } else { "done" };
        crate::mir_parse::parse_file(format!(
            r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
x = import x86
func @f scheduled registers_assigned frame_layouted frame_lowered blocks_layouted {{
  ^entry(%s:state, %p:x.rsp, %b:x.rbx):
    x.JMP_1
    > ^save %s, %p
  ^save(%t:state, %q:x.rsp):
    %u:state, %r:x.rsp = x.PUSH64r %t:state, %q:x.rsp, %b:x.gr64
    x.JMP_1
    > ^{destination} %u, %r
  ^dead(%v:state, %a:x.rsp):
    x.JMP_1
    > ^done %v, %a
  ^done(%w:state, %d:x.rsp):
    x.RET64
    > ^exit %w
  ^exit(%e:state):
}}
"#
        ))
        .unwrap()
    }

    #[test]
    fn back_edge_invalidates_the_first_push_address() {
        let module = example(true);
        let cx = &module.contexts[0];
        let blocks = module.functions[0].blocks(cx);
        let order = Order::new(cx, blocks[0]);
        let (states, steps) = states_at_entry(cx, &order);
        let save = order.index[&blocks[1]];
        let push = &steps.block(save)[0];
        // The first path would save RBX at CFA - 16. Each trip pushes
        // again, so no fixed slot describes the transfer after the meet.
        assert_eq!(
            stores(cx, push.operation, &entry_state().frame),
            Some(vec![(-16, -8)])
        );
        assert_eq!(states[save].frame.rsp, None);
        assert_eq!(push.ranges, None);
        assert!(push.copies.is_empty());
    }

    #[test]
    fn cfi_follows_addresses_even_when_a_successor_is_emitted_first() {
        let module = example(false);
        let cx = &module.contexts[0];
        let f = &module.functions[0];
        let &[entry, save, _, done, _] = f.blocks(cx) else {
            panic!()
        };
        let rows = cfi_rows(cx, f, &[entry, done, save]).unwrap();
        assert_eq!(rows.at_top[&done][0].kind, CfiKind::DefCfaOffset);
        assert_eq!(rows.at_top[&done][0].offset, 16);
        assert_eq!(rows.at_top[&save][0].offset, 8);
    }

    #[test]
    fn unreachable_layout_block_does_not_change_rows() {
        let module = example(false);
        let cx = &module.contexts[0];
        let f = &module.functions[0];
        let &[entry, save, dead, done, _] = f.blocks(cx) else {
            panic!()
        };
        let with = cfi_rows(cx, f, &[entry, save, dead, done]).unwrap();
        let without = cfi_rows(cx, f, &[entry, save, done]).unwrap();
        assert!(!unwind_entry_states(cx, f).contains_key(&dead));
        assert_eq!(with.at_top, without.at_top);
        assert_eq!(with.after, without.after);
    }
}
