//! What an instruction keeps beyond its opcode and operands (doc/llvm_ir_layout.md): flags and
//! other small data inline, the large kinds as a row of a per-module table of their own, so
//! that every instruction has the size of the small ones.

use super::{
    AllocaProperties, AtomicRmwProperties, CallProperties, CastProperties, CatchSwitchProperties,
    CmpXchgProperties, FastMathFlags, FcmpProperties, FenceProperties, GepProperties,
    IcmpProperties, Index, InstructionData, IntegerFlags, LandingPadProperties, MemoryProperties,
    MetadataAttachment, OperandId,
};

/// An instruction's data as it is stored: small kinds inline, the others a row of their table
/// in [`Payloads`]. A row belongs to one instruction; it is not `Clone`, so that a copied
/// instruction cannot share the row of its original (a copy stores the loaded data anew).
#[derive(Debug, PartialEq, Eq)]
pub(crate) enum Payload {
    Plain,
    IntegerArithmetic(IntegerFlags),
    FloatingArithmetic(FastMathFlags),
    Phi(FastMathFlags),
    Cast(CastProperties),
    Select(FastMathFlags),
    IntegerCompare(Option<IcmpProperties>),
    FloatingCompare(Option<FcmpProperties>),
    Fence(Option<FenceProperties>),
    CatchSwitch(Option<CatchSwitchProperties>),
    GetElementPtr(Index),
    AggregateIndices(Index),
    Alloca(Index),
    Memory(Index),
    CmpXchg(Index),
    AtomicRmw(Index),
    LandingPad(Index),
    Call(Index),
}

/// The per-module tables of the large instruction kinds. Rows are never reused: the row of an
/// erased instruction, or one replaced by data of another kind, stays until the module is
/// dropped.
#[derive(Debug, Default)]
pub(crate) struct Payloads {
    geps: Vec<Option<GepProperties>>,
    aggregate_indices: Vec<Option<Vec<u64>>>,
    allocas: Vec<Option<AllocaProperties>>,
    memory: Vec<MemoryProperties>,
    cmpxchg: Vec<Option<CmpXchgProperties>>,
    atomic_rmw: Vec<Option<AtomicRmwProperties>>,
    landing_pads: Vec<Option<LandingPadProperties>>,
    calls: Vec<Option<CallProperties>>,
    /// The operand handles of the instructions, each instruction's a range of them. A list
    /// that changes is written anew at the end, so a range taken before an edit still reads
    /// the list it read then; only a list that ends the pool and starts at or after
    /// `operand_floor` grows in place.
    operand_lists: Vec<OperandId>,
    /// Each instruction owns a separate ordered slice. Replacement appends a
    /// new slice, so rollback can restore the old range and truncate the pool.
    attachments: Vec<MetadataAttachment>,
    /// The length of `operand_lists` at the last `marks`. A list from before the marks never
    /// grows in place, so that `truncate` leaves no list reaching past the end, whatever list
    /// the failed edit grew and did not restore.
    operand_floor: OperandFloor,
}

/// See [`Payloads::operand_floor`]. Its debug form is constant, so that a failed edit that
/// takes marks prints the module as before.
#[derive(Default)]
struct OperandFloor(usize);

impl std::fmt::Debug for OperandFloor {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("OperandFloor")
    }
}

/// The operand handles of an instruction: a range of [`Payloads::operand_lists`].
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) struct OperandRange {
    start: Index,
    len: Index,
}

impl OperandRange {
    pub(crate) fn len(self) -> usize {
        row(self.len)
    }

    fn end(self) -> usize {
        row(self.start) + row(self.len)
    }
}

fn push<T>(table: &mut Vec<T>, row: T) -> Index {
    let index = Index::try_from(table.len()).expect("instruction payload table overflow");
    table.push(row);
    index
}

fn row(index: Index) -> usize {
    usize::try_from(index).expect("an index fits usize")
}

fn index(row: usize) -> Index {
    Index::try_from(row).expect("instruction operand lists overflow")
}

fn range(start: usize, len: usize) -> OperandRange {
    OperandRange {
        start: index(start),
        len: index(len),
    }
}

/// A payload saved by [`Payloads::save`].
pub(crate) struct Saved {
    payload: Payload,
    data: InstructionData,
}

impl Payload {
    /// Whether the data is in the payload itself, not in a table row.
    pub(crate) fn is_inline(&self) -> bool {
        !matches!(
            self,
            Payload::GetElementPtr(_)
                | Payload::AggregateIndices(_)
                | Payload::Alloca(_)
                | Payload::Memory(_)
                | Payload::CmpXchg(_)
                | Payload::AtomicRmw(_)
                | Payload::LandingPad(_)
                | Payload::Call(_)
        )
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) struct MetadataRange {
    start: Index,
    len: Index,
}

impl MetadataRange {
    fn indices(self) -> std::ops::Range<usize> {
        row(self.start)..row(self.start) + row(self.len)
    }
}

impl Payloads {
    pub(super) fn share_call_attributes(&mut self) {
        let mut pool = crate::hash::HashSet::default();
        for call in self.calls.iter_mut().flatten() {
            let attrs = &mut call.call_attributes;
            if let Some(shared) = pool.get(attrs) {
                *attrs = std::sync::Arc::clone(shared);
            } else {
                pool.insert(attrs.clone());
            }
        }
    }

    pub(super) fn metadata(&self, range: MetadataRange) -> &[MetadataAttachment] {
        &self.attachments[range.indices()]
    }

    pub(super) fn metadata_mut(&mut self, range: MetadataRange) -> &mut [MetadataAttachment] {
        &mut self.attachments[range.indices()]
    }

    pub(super) fn store_metadata(&mut self, entries: Vec<MetadataAttachment>) -> MetadataRange {
        let range = MetadataRange {
            start: index(self.attachments.len()),
            len: index(entries.len()),
        };
        self.attachments.extend(entries);
        range
    }

    pub(super) fn retain_metadata(
        &mut self,
        range: &mut MetadataRange,
        mut keep: impl FnMut(&MetadataAttachment) -> bool,
    ) {
        let mut n = 0;
        for i in range.indices() {
            if keep(&self.attachments[i]) {
                self.attachments.swap(row(range.start) + n, i);
                n += 1;
            }
        }
        range.len = index(n);
    }

    /// Give back spare room, as [`super::Module::shrink_tables`] does.
    pub(super) fn shrink(&mut self) {
        macro_rules! shrink {
            ($($table:ident),*) => { $(super::shrink_table(&mut self.$table);)* };
        }
        shrink!(
            geps,
            aggregate_indices,
            allocas,
            memory,
            cmpxchg,
            atomic_rmw,
            landing_pads,
            calls,
            attachments,
            operand_lists
        );
    }

    /// Store an instruction's operand list.
    pub(crate) fn store_operands(
        &mut self,
        operands: impl IntoIterator<Item = OperandId>,
    ) -> OperandRange {
        let start = self.operand_lists.len();
        self.operand_lists.extend(operands);
        range(start, self.operand_lists.len() - start)
    }

    /// The operand handles in `range`.
    pub(crate) fn operands(&self, range: OperandRange) -> &[OperandId] {
        &self.operand_lists[row(range.start)..range.end()]
    }

    /// Append `operands` to the list in `range`: in place where the list ends the pool,
    /// otherwise as a copy at the end.
    pub(crate) fn push_operands(&mut self, list: &mut OperandRange, operands: &[OperandId]) {
        if list.end() != self.operand_lists.len() || row(list.start) < self.operand_floor.0 {
            let start = self.operand_lists.len();
            self.operand_lists
                .extend_from_within(row(list.start)..list.end());
            list.start = index(start);
        }
        self.operand_lists.extend_from_slice(operands);
        list.len = index(list.len() + operands.len());
    }

    /// Make `operands` the list in `range`, written anew.
    pub(crate) fn replace_operands(&mut self, list: &mut OperandRange, operands: &[OperandId]) {
        *list = self.store_operands(operands.iter().copied());
    }

    /// Store `data`, in a new row where its kind has a table.
    pub(crate) fn store(&mut self, data: InstructionData) -> Payload {
        match data {
            InstructionData::Plain => Payload::Plain,
            InstructionData::IntegerArithmetic(flags) => Payload::IntegerArithmetic(flags),
            InstructionData::FloatingArithmetic(flags) => Payload::FloatingArithmetic(flags),
            InstructionData::Phi(flags) => Payload::Phi(flags),
            InstructionData::Cast(properties) => Payload::Cast(properties),
            InstructionData::Select(flags) => Payload::Select(flags),
            InstructionData::IntegerCompare(properties) => Payload::IntegerCompare(properties),
            InstructionData::FloatingCompare(properties) => Payload::FloatingCompare(properties),
            InstructionData::Fence(properties) => Payload::Fence(properties),
            InstructionData::CatchSwitch(properties) => Payload::CatchSwitch(properties),
            InstructionData::GetElementPtr(properties) => {
                Payload::GetElementPtr(push(&mut self.geps, properties))
            }
            InstructionData::AggregateIndices(indices) => {
                Payload::AggregateIndices(push(&mut self.aggregate_indices, indices))
            }
            InstructionData::Alloca(properties) => {
                Payload::Alloca(push(&mut self.allocas, properties))
            }
            InstructionData::Memory(properties) => {
                Payload::Memory(push(&mut self.memory, properties))
            }
            InstructionData::CmpXchg(properties) => {
                Payload::CmpXchg(push(&mut self.cmpxchg, properties))
            }
            InstructionData::AtomicRmw(properties) => {
                Payload::AtomicRmw(push(&mut self.atomic_rmw, properties))
            }
            InstructionData::LandingPad(properties) => {
                Payload::LandingPad(push(&mut self.landing_pads, properties))
            }
            InstructionData::Call(properties) => Payload::Call(push(&mut self.calls, properties)),
        }
    }

    /// The lengths of the tables, for [`Self::truncate`] to undo what was stored since.
    pub(crate) fn marks(&mut self) -> [usize; 10] {
        self.operand_floor.0 = self.operand_lists.len();
        [
            self.attachments.len(),
            self.operand_lists.len(),
            self.geps.len(),
            self.aggregate_indices.len(),
            self.allocas.len(),
            self.memory.len(),
            self.cmpxchg.len(),
            self.atomic_rmw.len(),
            self.landing_pads.len(),
            self.calls.len(),
        ]
    }

    /// Drop the rows stored since `marks` were taken; a failed edit leaves no trace.
    pub(crate) fn truncate(&mut self, marks: [usize; 10]) {
        let [
            attachments,
            operand_lists,
            geps,
            aggregate_indices,
            allocas,
            memory,
            cmpxchg,
            atomic_rmw,
            landing_pads,
            calls,
        ] = marks;
        self.attachments.truncate(attachments);
        self.operand_lists.truncate(operand_lists);
        self.geps.truncate(geps);
        self.aggregate_indices.truncate(aggregate_indices);
        self.allocas.truncate(allocas);
        self.memory.truncate(memory);
        self.cmpxchg.truncate(cmpxchg);
        self.atomic_rmw.truncate(atomic_rmw);
        self.landing_pads.truncate(landing_pads);
        self.calls.truncate(calls);
    }

    /// The data `payload` stands for.
    pub(crate) fn load(&self, payload: &Payload) -> InstructionData {
        match *payload {
            Payload::Plain => InstructionData::Plain,
            Payload::IntegerArithmetic(flags) => InstructionData::IntegerArithmetic(flags),
            Payload::FloatingArithmetic(flags) => InstructionData::FloatingArithmetic(flags),
            Payload::Phi(flags) => InstructionData::Phi(flags),
            Payload::Cast(properties) => InstructionData::Cast(properties),
            Payload::Select(flags) => InstructionData::Select(flags),
            Payload::IntegerCompare(properties) => InstructionData::IntegerCompare(properties),
            Payload::FloatingCompare(properties) => InstructionData::FloatingCompare(properties),
            Payload::Fence(properties) => InstructionData::Fence(properties),
            Payload::CatchSwitch(properties) => InstructionData::CatchSwitch(properties),
            Payload::GetElementPtr(index) => {
                InstructionData::GetElementPtr(self.geps[row(index)].clone())
            }
            Payload::AggregateIndices(index) => {
                InstructionData::AggregateIndices(self.aggregate_indices[row(index)].clone())
            }
            Payload::Alloca(index) => InstructionData::Alloca(self.allocas[row(index)].clone()),
            Payload::Memory(index) => InstructionData::Memory(self.memory[row(index)]),
            Payload::CmpXchg(index) => InstructionData::CmpXchg(self.cmpxchg[row(index)]),
            Payload::AtomicRmw(index) => InstructionData::AtomicRmw(self.atomic_rmw[row(index)]),
            Payload::LandingPad(index) => {
                InstructionData::LandingPad(self.landing_pads[row(index)].clone())
            }
            Payload::Call(index) => InstructionData::Call(self.calls[row(index)].clone()),
        }
    }

    /// Whether `left` and `right` stand for equal data.
    pub(crate) fn equal(&self, left: &Payload, right: &Payload) -> bool {
        match (left, right) {
            (&Payload::GetElementPtr(a), &Payload::GetElementPtr(b)) => {
                self.geps[row(a)] == self.geps[row(b)]
            }
            (&Payload::AggregateIndices(a), &Payload::AggregateIndices(b)) => {
                self.aggregate_indices[row(a)] == self.aggregate_indices[row(b)]
            }
            (&Payload::Alloca(a), &Payload::Alloca(b)) => {
                self.allocas[row(a)] == self.allocas[row(b)]
            }
            (&Payload::Memory(a), &Payload::Memory(b)) => {
                self.memory[row(a)] == self.memory[row(b)]
            }
            (&Payload::CmpXchg(a), &Payload::CmpXchg(b)) => {
                self.cmpxchg[row(a)] == self.cmpxchg[row(b)]
            }
            (&Payload::AtomicRmw(a), &Payload::AtomicRmw(b)) => {
                self.atomic_rmw[row(a)] == self.atomic_rmw[row(b)]
            }
            (&Payload::LandingPad(a), &Payload::LandingPad(b)) => {
                self.landing_pads[row(a)] == self.landing_pads[row(b)]
            }
            (&Payload::Call(a), &Payload::Call(b)) => self.calls[row(a)] == self.calls[row(b)],
            _ => left.is_inline() && left == right,
        }
    }

    /// The rows that hold types, for [`RowsMut`].
    pub(crate) fn rows_mut(&mut self) -> RowsMut<'_> {
        RowsMut {
            geps: self.geps.iter_mut().map(Some).collect(),
            allocas: self.allocas.iter_mut().map(Some).collect(),
            calls: self.calls.iter_mut().map(Some).collect(),
        }
    }

    /// Replace the data of `payload` with `data`: in its row where the kind stays the same,
    /// otherwise in a new one.
    pub(crate) fn replace(&mut self, payload: &mut Payload, data: InstructionData) {
        match (&*payload, data) {
            (&Payload::GetElementPtr(index), InstructionData::GetElementPtr(properties)) => {
                self.geps[row(index)] = properties;
            }
            (&Payload::AggregateIndices(index), InstructionData::AggregateIndices(indices)) => {
                self.aggregate_indices[row(index)] = indices;
            }
            (&Payload::Alloca(index), InstructionData::Alloca(properties)) => {
                self.allocas[row(index)] = properties;
            }
            (&Payload::Memory(index), InstructionData::Memory(properties)) => {
                self.memory[row(index)] = properties;
            }
            (&Payload::CmpXchg(index), InstructionData::CmpXchg(properties)) => {
                self.cmpxchg[row(index)] = properties;
            }
            (&Payload::AtomicRmw(index), InstructionData::AtomicRmw(properties)) => {
                self.atomic_rmw[row(index)] = properties;
            }
            (&Payload::LandingPad(index), InstructionData::LandingPad(properties)) => {
                self.landing_pads[row(index)] = properties;
            }
            (&Payload::Call(index), InstructionData::Call(properties)) => {
                self.calls[row(index)] = properties;
            }
            (_, data) => *payload = self.store(data),
        }
    }

    /// The payload and its data, for [`Self::restore`] to put back after a failed edit.
    pub(crate) fn save(&self, payload: &Payload) -> Saved {
        let handle = match *payload {
            Payload::GetElementPtr(index) => Payload::GetElementPtr(index),
            Payload::AggregateIndices(index) => Payload::AggregateIndices(index),
            Payload::Alloca(index) => Payload::Alloca(index),
            Payload::Memory(index) => Payload::Memory(index),
            Payload::CmpXchg(index) => Payload::CmpXchg(index),
            Payload::AtomicRmw(index) => Payload::AtomicRmw(index),
            Payload::LandingPad(index) => Payload::LandingPad(index),
            Payload::Call(index) => Payload::Call(index),
            // Inline data is all in `data`.
            _ => Payload::Plain,
        };
        Saved {
            payload: handle,
            data: self.load(payload),
        }
    }

    /// Put back what [`Self::save`] took: the same row, with its data as it was, so that the
    /// row survives a [`Self::truncate`] to marks taken after the save.
    pub(crate) fn restore(&mut self, payload: &mut Payload, saved: Saved) {
        *payload = saved.payload;
        self.replace(payload, saved.data);
    }

    pub(crate) fn gep(&self, payload: &Payload) -> Option<&GepProperties> {
        match *payload {
            Payload::GetElementPtr(index) => self.geps[row(index)].as_ref(),
            _ => None,
        }
    }

    pub(crate) fn aggregate_indices(&self, payload: &Payload) -> Option<&[u64]> {
        match *payload {
            Payload::AggregateIndices(index) => self.aggregate_indices[row(index)].as_deref(),
            _ => None,
        }
    }

    pub(crate) fn alloca(&self, payload: &Payload) -> Option<&AllocaProperties> {
        match *payload {
            Payload::Alloca(index) => self.allocas[row(index)].as_ref(),
            _ => None,
        }
    }

    pub(crate) fn memory(&self, payload: &Payload) -> Option<MemoryProperties> {
        match *payload {
            Payload::Memory(index) => Some(self.memory[row(index)]),
            _ => None,
        }
    }

    pub(crate) fn cmpxchg(&self, payload: &Payload) -> Option<CmpXchgProperties> {
        match *payload {
            Payload::CmpXchg(index) => self.cmpxchg[row(index)],
            _ => None,
        }
    }

    pub(crate) fn atomic_rmw(&self, payload: &Payload) -> Option<AtomicRmwProperties> {
        match *payload {
            Payload::AtomicRmw(index) => self.atomic_rmw[row(index)],
            _ => None,
        }
    }

    pub(crate) fn landing_pad(&self, payload: &Payload) -> Option<&LandingPadProperties> {
        match *payload {
            Payload::LandingPad(index) => self.landing_pads[row(index)].as_ref(),
            _ => None,
        }
    }

    pub(crate) fn call(&self, payload: &Payload) -> Option<&CallProperties> {
        match *payload {
            Payload::Call(index) => self.calls[row(index)].as_ref(),
            _ => None,
        }
    }

    pub(crate) fn call_mut(&mut self, payload: &Payload) -> Option<&mut CallProperties> {
        match *payload {
            Payload::Call(index) => self.calls[row(index)].as_mut(),
            _ => None,
        }
    }
}

/// A mutable borrow of each row of the tables that hold types, taken one instruction at a time
/// so that a caller can hold borrows of many rows at once, in the instructions' order.
pub(crate) struct RowsMut<'a> {
    geps: Vec<Option<&'a mut Option<GepProperties>>>,
    allocas: Vec<Option<&'a mut Option<AllocaProperties>>>,
    calls: Vec<Option<&'a mut Option<CallProperties>>>,
}

impl<'a> RowsMut<'a> {
    pub(crate) fn gep(&mut self, payload: &Payload) -> Option<&'a mut GepProperties> {
        match *payload {
            Payload::GetElementPtr(index) => self.geps[row(index)].take()?.as_mut(),
            _ => None,
        }
    }

    pub(crate) fn alloca(&mut self, payload: &Payload) -> Option<&'a mut AllocaProperties> {
        match *payload {
            Payload::Alloca(index) => self.allocas[row(index)].take()?.as_mut(),
            _ => None,
        }
    }

    pub(crate) fn call(&mut self, payload: &Payload) -> Option<&'a mut CallProperties> {
        match *payload {
            Payload::Call(index) => self.calls[row(index)].take()?.as_mut(),
            _ => None,
        }
    }
}
