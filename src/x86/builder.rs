//! Making x86 machine instructions (Python's `x86/operands.py` `add_*` helpers and the way
//! `x86/isel` uses them).
//!
//! A [`MachineBuilder`] takes the inputs of an instruction by the TableGen names of its
//! description (`src1`, `dst`, `cc`, ...; implicit registers by their lowercase name, `eflags`)
//! and makes the operation: operands and results in the order of the description, register
//! constraints widened the way selection does (a `GR32` operand is a `GR64` register read
//! through `sub_32bit`), properties filled in, address operands appended after the others. A
//! missing or surplus input is an error.
//!
//! ```ignore
//! let add = MachineBuilder::new(ADD32rr, block)
//!     .reg("src1", a).reg("src2", b)
//!     .build(context)?;
//! let sum = add.result("dst");
//! ```
use super::instructions::{AddressKind, Constraint, Opcode, OperandSpec, PropKind, traits};
use super::operands::{AddressProps, CondCode, ConstantAddress, PropValue, Relocation, Segment};
use super::registers::*;
use crate::ir::{BlockId, OperandId, OperationId, ValueId};
use crate::mir::{
    ClassConstraint, Context, FixedRegister, OperationProperties, Type, add_mi_operand,
    x86_instructions::instruction_op,
};

/// The constraint of an operand the description gives as `constraint`, widened as selection
/// does: scalar floating point lives in XMM registers, 8, 16 and 32-bit values are the low
/// parts of 64-bit registers.
pub fn operand_constraint(constraint: Constraint) -> Type {
    match constraint {
        Constraint::Class(class) => {
            let mut result = ClassConstraint::new(class);
            // LLVM's scalar FP classes use the same whole XMM registers as vector values.
            if class == CLS_FR32 || class == CLS_FR64 {
                result.class = CLS_VR128;
            } else if class == CLS_FR32X || class == CLS_FR64X {
                result.class = CLS_VR128X;
            } else if let Some(sub) = narrow_class(class) {
                result.class = CLS_GR64;
                result.subregister = Some(sub);
            }
            Type::Class(result)
        }
        Constraint::Register(register) => Type::Register(fixed_register(register)),
    }
}

/// The constraint of a result; like [`operand_constraint`], and a 32-bit class without REX
/// registers is the 64-bit one.
pub fn result_constraint(constraint: Constraint) -> Type {
    match constraint {
        Constraint::Class(class) if class == CLS_GR32_NOREX => {
            let mut result = ClassConstraint::new(CLS_GR64_NOREX);
            result.subregister = Some(sub_32bit);
            Type::Class(result)
        }
        other => operand_constraint(other),
    }
}

fn narrow_class(class: RegisterClass) -> Option<SubRegIndex> {
    if class == CLS_GR32 {
        Some(sub_32bit)
    } else if class == CLS_GR16 {
        Some(sub_16bit)
    } else if class == CLS_GR8 {
        Some(sub_8bit)
    } else {
        None
    }
}

/// A fixed register; a 32-bit one is the low part of its 64-bit register.
fn fixed_register(register: Register) -> FixedRegister {
    if CLS_GR32.contains(register)
        && let Some(parent) = CLS_GR64
            .members()
            .find(|parent| parent.sub_register(sub_32bit) == Some(register))
    {
        return FixedRegister {
            register: parent,
            subregister: Some(sub_32bit),
            early_clobber: false,
        };
    }
    FixedRegister {
        register,
        subregister: None,
        early_clobber: false,
    }
}

/// What an operand reads: a value that exists, or a value of the source function that selection
/// has not made yet (`Built::pending` names it; the caller sets or enqueues it).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Input {
    Now(ValueId),
    Later(ValueId),
    /// An operand the caller fills in after building (`Built::empty`), for a value it can only
    /// make once the instruction exists.
    Empty,
}

impl From<ValueId> for Input {
    fn from(value: ValueId) -> Self {
        Self::Now(value)
    }
}

/// An operand the builder left empty: its value is `source` of the function being selected.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Pending {
    pub operand: OperandId,
    pub source: ValueId,
    /// A state operand: `source` is a state of the source function.
    pub state: bool,
}

/// An address operand: a constant part, a base and an index register with a power-of-two scale,
/// and a segment.
#[derive(Clone, Debug, Default)]
pub struct Address {
    pub constant: Option<ConstantAddress>,
    pub base: Option<Input>,
    pub index: Option<Input>,
    /// A power of two: the index is shifted left by this much.
    pub scale: u8,
    pub segment: Option<Segment>,
}

impl Address {
    /// `offset(base)`.
    pub fn base(base: impl Into<Input>, offset: i64) -> Self {
        Self {
            constant: (offset != 0).then(|| ConstantAddress::offset(offset)),
            base: Some(base.into()),
            ..Self::default()
        }
    }
    pub fn constant(constant: ConstantAddress) -> Self {
        Self {
            constant: Some(constant),
            ..Self::default()
        }
    }
    pub fn index(mut self, index: impl Into<Input>, scale: u8) -> Self {
        self.index = Some(index.into());
        self.scale = scale;
        self
    }
    pub fn segment(mut self, segment: Segment) -> Self {
        self.segment = Some(segment);
        self
    }
}

#[derive(Clone, Copy, Debug)]
enum Placement {
    BeforeTerminator,
    Before(OperationId),
}

/// The operation a builder made.
#[derive(Clone, Debug)]
pub struct Built {
    pub op: OperationId,
    /// The results, by the name the description gives them (`state` for a state result, the
    /// operand name for a register, the lowercase register name for an implicit one).
    results: Vec<(String, ValueId)>,
    /// Operands made without a value, for the caller to set or enqueue.
    pub pending: Vec<Pending>,
    /// The operands of `Input::Empty`, in the order of the operands.
    pub empty: Vec<OperandId>,
}

impl Built {
    /// The result named `name`; panics if the instruction has none.
    pub fn result(&self, name: &str) -> ValueId {
        self.results
            .iter()
            .find(|(n, _)| n == name)
            .unwrap_or_else(|| {
                let names: Vec<_> = self.results.iter().map(|(n, _)| n.as_str()).collect();
                panic!("no result '{name}'; the instruction has {names:?}")
            })
            .1
    }
    /// The state result, if the instruction makes one.
    pub fn state(&self) -> Option<ValueId> {
        self.results
            .iter()
            .find(|(n, _)| n == "state")
            .map(|(_, v)| *v)
    }
    pub fn results(&self) -> impl Iterator<Item = (&str, ValueId)> {
        self.results.iter().map(|(n, v)| (n.as_str(), *v))
    }
}

pub struct MachineBuilder {
    opcode: Opcode,
    block: BlockId,
    placement: Placement,
    state: Option<Input>,
    registers: Vec<(String, Input, bool)>,
    values: Vec<(String, PropValue)>,
    addresses: Vec<(String, Address)>,
    /// The addresses whose operands come after the extra operands.
    late_addresses: Vec<String>,
    frame_state: Option<Input>,
    /// A stack address without the frame-state operand (a fold of a load that had one).
    no_frame_state: bool,
    probabilities: Option<Vec<u32>>,
    /// The probabilities are the branch's own profile weights.
    profiled: bool,
    extra_operands: Vec<(Type, Input)>,
    extra_results: Vec<(String, Type)>,
    /// Address operands whose base and index registers take another class than GR64.
    address_classes: Vec<(String, RegisterClass)>,
    /// Register operands and results whose constraint replaces the description's.
    constraints: Vec<(String, Type)>,
}

impl MachineBuilder {
    /// An instruction of `block`, before its terminator unless it is one.
    pub fn new(opcode: Opcode, block: BlockId) -> Self {
        Self {
            opcode,
            block,
            placement: Placement::BeforeTerminator,
            state: None,
            registers: Vec::new(),
            values: Vec::new(),
            addresses: Vec::new(),
            late_addresses: Vec::new(),
            frame_state: None,
            no_frame_state: false,
            probabilities: None,
            profiled: false,
            extra_operands: Vec::new(),
            extra_results: Vec::new(),
            address_classes: Vec::new(),
            constraints: Vec::new(),
        }
    }
    /// The register operand and result `name` (the lowercase name of an implicit one) under
    /// `constraint` instead of the description's: the subregister of a full register Python names
    /// in place of a narrow one.
    pub fn constraint(mut self, name: &str, constraint: Type) -> Self {
        self.constraints.push((name.into(), constraint));
        self
    }
    /// Base and index registers of the plain address `name` in `class`, not GR64.
    pub fn address_class(mut self, name: &str, class: RegisterClass) -> Self {
        self.address_classes.push((name.to_string(), class));
        self
    }
    /// Insert before `anchor` instead, which has to be in `block`.
    pub fn before(mut self, anchor: OperationId) -> Self {
        self.placement = Placement::Before(anchor);
        self
    }
    /// The state a memory or side-effect instruction reads.
    pub fn state(mut self, state: impl Into<Input>) -> Self {
        self.state = Some(state.into());
        self
    }
    /// The register operand `name`: the operand's name in the description, or the lowercase name
    /// of an implicit register (`eflags`, `al`).
    pub fn reg(mut self, name: &str, value: impl Into<Input>) -> Self {
        self.registers.push((name.into(), value.into(), false));
        self
    }
    /// Bits 8 to 15 of `value`, as the `GR8_NOREX` operand `name` of a NOREX instruction: AH, BH,
    /// CH or DH, which only RAX, RBX, RCX and RDX have.
    pub fn high_byte(mut self, name: &str, value: impl Into<Input>) -> Self {
        self.registers.push((name.into(), value.into(), true));
        self
    }
    /// The immediate `name`.
    pub fn imm(mut self, name: &str, value: i128) -> Self {
        self.values.push((name.into(), PropValue::Int(value)));
        self
    }
    /// The property `name` with an arbitrary value.
    pub fn value(mut self, name: &str, value: PropValue) -> Self {
        self.values.push((name.into(), value));
        self
    }
    /// The symbolic immediate or call target `name`.
    pub fn symbol(mut self, name: &str, address: ConstantAddress) -> Self {
        self.values.push((name.into(), PropValue::Address(address)));
        self
    }
    /// The condition code `name`.
    pub fn cond(mut self, name: &str, code: CondCode) -> Self {
        self.values.push((name.into(), PropValue::Cond(code)));
        self
    }
    /// The mask of registers a call or inline assembly overwrites.
    pub fn clobbers(mut self, units: RegisterUnits) -> Self {
        self.values
            .push(("clobbers".into(), PropValue::Clobbers(units)));
        self
    }
    /// The address operand `name`.
    pub fn address(mut self, name: &str, address: Address) -> Self {
        self.addresses.push((name.into(), address));
        self
    }
    /// An address whose operands follow the extra operands (the scratch memory of the x87
    /// pseudo instructions).
    pub fn late_address(mut self, name: &str, address: Address) -> Self {
        self.addresses.push((name.into(), address));
        self.late_addresses.push(name.into());
        self
    }
    /// An operand the description does not have, after the others (a call's argument in its
    /// register).
    pub fn extra_operand(mut self, constraint: Type, value: impl Into<Input>) -> Self {
        self.extra_operands.push((constraint, value.into()));
        self
    }
    /// A result the description does not have, after the others (a call's returned register).
    pub fn extra_result(mut self, name: &str, ty: Type) -> Self {
        self.extra_results.push((name.into(), ty));
        self
    }
    /// The probabilities of a terminator's outgoing edges (numerators over 2^31).
    pub fn probabilities(mut self, probabilities: Vec<u32>) -> Self {
        self.probabilities = Some(probabilities);
        self
    }
    /// The probabilities of the source terminator's outgoing edges and whether they are its
    /// profile weights, as the selected terminator takes them on.
    pub fn source_probabilities(mut self, probabilities: Option<(Vec<u32>, bool)>) -> Self {
        if let Some((probabilities, profiled)) = probabilities {
            self.probabilities = Some(probabilities);
            self.profiled = profiled;
        }
        self
    }
    /// Leave out the frame-state operand of a stack address.
    pub fn without_frame_state(mut self) -> Self {
        self.no_frame_state = true;
        self
    }
    /// The state after frame setup, which an address of a frame slot reads.
    pub fn frame_state(mut self, state: impl Into<Input>) -> Self {
        self.frame_state = Some(state.into());
        self
    }

    /// Make the instruction; `Err` says what is missing or surplus, and nothing is made then.
    pub fn build(mut self, context: &mut Context) -> Result<Built, String> {
        let name = self.opcode.name();
        self.check()
            .map_err(|message| format!("x.{name}: {message}"))?;
        Ok(self.make(context))
    }

    /// Every input is one the description asks for, and every one it asks for is there.
    fn check(&mut self) -> Result<(), String> {
        let info = self.opcode.info();
        let layout = info.properties();
        let mut registers = std::collections::BTreeSet::new();
        let mut addresses = std::collections::BTreeSet::new();
        let mut needs_state = false;
        for spec in info.operands() {
            match *spec {
                OperandSpec::ReadState { .. } => needs_state = true,
                OperandSpec::ReadRegister {
                    name, constraint, ..
                } => {
                    let key = if name.is_empty() {
                        implicit_name(constraint)
                    } else {
                        name.into()
                    };
                    if !self.registers.iter().any(|(n, _, _)| *n == key) {
                        return Err(format!("missing register operand '{key}'"));
                    }
                    registers.insert(key);
                }
                OperandSpec::Address { name, .. } => {
                    let Some((_, address)) = self.addresses.iter().find(|(n, _)| n == name) else {
                        return Err(format!("missing address operand '{name}'"));
                    };
                    if address
                        .constant
                        .as_ref()
                        .is_some_and(|c| c.relocation == Relocation::StackAddress)
                        && self.frame_state.is_none()
                        && !self.no_frame_state
                    {
                        return Err("an address of a frame slot needs the frame state".into());
                    }
                    addresses.insert(name.to_string());
                }
                _ => {}
            }
        }
        if needs_state && self.state.is_none() {
            return Err("missing the state operand".into());
        }
        if !needs_state && self.state.is_some() {
            return Err("this instruction takes no state".into());
        }
        if let Some((key, _, _)) = self
            .registers
            .iter()
            .find(|(n, _, _)| !registers.contains(n))
        {
            return Err(format!("no register operand '{key}'"));
        }
        if let Some((key, _)) = self.addresses.iter().find(|(n, _)| !addresses.contains(n)) {
            return Err(format!("no address operand '{key}'"));
        }
        // Properties: each field once, of the right kind; all but the clobber mask and the
        // addresses given.
        let mut given = std::collections::BTreeSet::new();
        for (key, value) in &self.values {
            let names = || layout.iter().map(|f| f.name).collect::<Vec<_>>();
            let Some(field) = layout.iter().find(|field| field.name == key) else {
                return Err(format!(
                    "no property '{key}'; the instruction has {:?}",
                    names()
                ));
            };
            if !value.fits(field.kind) {
                return Err(format!(
                    "property '{key}' cannot be {value:?}, it is {:?}",
                    field.kind
                ));
            }
            if !given.insert(key.as_str()) {
                return Err(format!("property '{key}' given twice"));
            }
        }
        for field in layout {
            let optional = matches!(
                field.kind,
                PropKind::Clobbers
                    | PropKind::Address(_)
                    | PropKind::TrapSlots
                    | PropKind::Probabilities
                    | PropKind::Profiled
                    | PropKind::Unpredictable
            );
            if !optional && !given.contains(field.name) {
                return Err(format!("missing property '{}'", field.name));
            }
        }
        Ok(())
    }

    fn make(self, context: &mut Context) -> Built {
        let Self {
            opcode,
            block,
            placement,
            state,
            registers,
            values,
            addresses,
            late_addresses,
            frame_state,
            no_frame_state,
            probabilities,
            profiled,
            extra_operands,
            extra_results,
            address_classes,
            constraints,
        } = self;
        let replaced = |key: &str| {
            constraints
                .iter()
                .find(|(n, _)| n == key)
                .map(|(_, ty)| ty.clone())
        };
        let info = opcode.info();
        let layout = info.properties();
        let mut pending = Vec::new();
        let mut empty = Vec::new();
        let mut properties = OperationProperties::machine(opcode);
        if probabilities.is_some() {
            // The probabilities of a terminator's edges are its block's.
            crate::mir::set_successor_probabilities(context, block, probabilities, profiled);
        }
        for (key, value) in values {
            let position = layout
                .iter()
                .position(|field| field.name == key)
                .expect("checked");
            properties.fields_mut()[position] = value;
        }
        let id = instruction_op(context, opcode);
        let op = context.add_operation(block, id, properties);
        // Operands in the order of the description: the state and the registers, ...
        for spec in info.operands() {
            match *spec {
                OperandSpec::ReadState { .. } => {
                    add_input(
                        context,
                        op,
                        state.expect("checked"),
                        Type::State,
                        true,
                        &mut pending,
                        &mut empty,
                    );
                }
                OperandSpec::ReadRegister {
                    name, constraint, ..
                } => {
                    let key = if name.is_empty() {
                        implicit_name(constraint)
                    } else {
                        name.into()
                    };
                    let (_, value, high) = registers
                        .iter()
                        .find(|(n, _, _)| *n == key)
                        .expect("checked");
                    let constraint = if *high {
                        let mut class = ClassConstraint::new(CLS_GR64_ABCD);
                        class.subregister = Some(sub_8bit_hi);
                        Type::Class(class)
                    } else if let Some(replaced) = replaced(&key) {
                        replaced
                    } else {
                        operand_constraint(constraint)
                    };
                    add_input(
                        context,
                        op,
                        *value,
                        constraint,
                        false,
                        &mut pending,
                        &mut empty,
                    );
                }
                _ => {}
            }
        }
        // ... then the base and index of each address, those after the extra operands last.
        let mut extra_operands = Some(extra_operands);
        for late_phase in [false, true] {
            if late_phase {
                for (constraint, input) in extra_operands.take().expect("once") {
                    add_input(
                        context,
                        op,
                        input,
                        constraint,
                        false,
                        &mut pending,
                        &mut empty,
                    );
                }
            }
            for spec in info.operands() {
                let OperandSpec::Address { name, kind, .. } = *spec else {
                    continue;
                };
                if late_addresses.iter().any(|n| n == name) != late_phase {
                    continue;
                }
                let (_, given) = addresses.iter().find(|(n, _)| n == name).expect("checked");
                let mut props = AddressProps::new(kind);
                props.address = given.constant.clone();
                props.scale = given.scale;
                props.segment = given.segment;
                let plain = address_classes
                    .iter()
                    .find(|(n, _)| n == name)
                    .map_or(CLS_GR64, |&(_, class)| class);
                let (base_class, index_class) = match kind {
                    AddressKind::Plain => (plain, plain),
                    AddressKind::NoRex => (CLS_GR64_NOREX, CLS_GR64_NOREX),
                    AddressKind::XmmIndex => (CLS_GR64, CLS_VR128),
                    AddressKind::YmmIndex => (CLS_GR64, CLS_VR256),
                    AddressKind::EvexXmmIndex => (CLS_GR64, CLS_VR128X),
                    AddressKind::EvexYmmIndex => (CLS_GR64, CLS_VR256X),
                    AddressKind::ZmmIndex => (CLS_GR64, CLS_VR512),
                };
                for (value, class, is_base) in [
                    (given.base, base_class, true),
                    (given.index, index_class, false),
                ] {
                    let Some(value) = value else { continue };
                    let number = context.operation(op).operands().len() as i32;
                    add_input(
                        context,
                        op,
                        value,
                        Type::Class(ClassConstraint::new(class)),
                        false,
                        &mut pending,
                        &mut empty,
                    );
                    if is_base {
                        props.base = number;
                    } else {
                        props.index = number;
                    }
                }
                if !no_frame_state
                    && given
                        .constant
                        .as_ref()
                        .is_some_and(|c| c.relocation == Relocation::StackAddress)
                {
                    // Direct stack accesses need the frame set up.
                    add_input(
                        context,
                        op,
                        frame_state.expect("checked"),
                        Type::State,
                        true,
                        &mut pending,
                        &mut empty,
                    );
                }
                let position = layout
                    .iter()
                    .position(|field| {
                        field.name == name && matches!(field.kind, PropKind::Address(_))
                    })
                    .expect("an address operand has an address property");
                context
                    .properties_mut::<OperationProperties>(op)
                    .expect("MIR properties")
                    .fields_mut()[position] = PropValue::Mem(props);
            }
        }
        // Results.
        let mut results: Vec<(String, ValueId)> = Vec::new();
        for spec in info.operands() {
            match *spec {
                OperandSpec::WriteState { .. } | OperandSpec::AntiDependencyState { .. } => {
                    results.push(("state".into(), context.add_result(op, Type::State)));
                }
                OperandSpec::WriteRegister {
                    name,
                    constraint,
                    early_clobber,
                    ..
                } => {
                    let key = if name.is_empty() {
                        implicit_name(constraint)
                    } else {
                        name.into()
                    };
                    let mut ty = replaced(&key).unwrap_or_else(|| result_constraint(constraint));
                    if early_clobber {
                        match &mut ty {
                            Type::Class(class) => class.early_clobber = true,
                            Type::Register(fixed) => fixed.early_clobber = true,
                            _ => {}
                        }
                    }
                    results.push((key, context.add_result(op, ty)));
                }
                _ => {}
            }
        }
        for (name, ty) in extra_results {
            results.push((name, context.add_result(op, ty)));
        }
        // Placement: before the block's terminator unless it is one.
        match placement {
            Placement::Before(anchor) => {
                crate::isel::rewrite::builder::insert_before(context, anchor, op)
            }
            Placement::BeforeTerminator if !info.has_trait(traits::TERMINATOR) => {
                let operations = context.block(block).operations();
                if operations.len() >= 2 {
                    let last = operations[operations.len() - 2];
                    if context.has_trait(last, &crate::ir::Trait::Terminator) {
                        let index = operations.len() - 2;
                        context.move_operation(op, block, index);
                    }
                }
            }
            Placement::BeforeTerminator => {}
        }
        Built {
            op,
            results,
            pending,
            empty,
        }
    }
}

fn add_input(
    context: &mut Context,
    op: OperationId,
    input: Input,
    constraint: Type,
    state: bool,
    pending: &mut Vec<Pending>,
    empty: &mut Vec<OperandId>,
) {
    match input {
        Input::Empty => {
            empty.push(add_mi_operand(context, op, None, Some(constraint)));
        }
        Input::Now(value) => {
            add_mi_operand(context, op, Some(value), Some(constraint));
        }
        Input::Later(source) => {
            let operand = add_mi_operand(context, op, None, Some(constraint));
            pending.push(Pending {
                operand,
                source,
                state,
            });
        }
    }
}

/// The key of an implicit register in the builder: its lowercase name.
fn implicit_name(constraint: Constraint) -> String {
    match constraint {
        Constraint::Register(register) => register.text_name(),
        Constraint::Class(class) => class.text_name(),
    }
}
