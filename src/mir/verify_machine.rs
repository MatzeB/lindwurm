//! Checks of x86 machine instructions (Python's `mir/verify.py` and `mir/verify_registers.py`):
//! operands and results against the instruction's description, register constraints, ties,
//! referenced operands and control flow.
use super::*;
use crate::ir::VerifyError;
use crate::x86::instructions::{AddressKind, Constraint, ControlFlow, Opcode, OperandSpec, traits};
use crate::x86::operands::{AddressProps, AddressTarget, PropValue};
use crate::x86::registers::{
    CLS_GR32, CLS_GR64, CLS_GR64_NOREX, CLS_VR128, CLS_VR128X, CLS_VR256, CLS_VR256X, CLS_VR512,
    Register, RegisterClass, RegisterUnits, SubRegIndex,
};
use smallvec::SmallVec;

pub(super) struct MachineCheck<'a> {
    pub context: &'a Context,
    pub function: &'a MIFunction,
    pub registers_assigned: bool,
    /// Final encodings use the opcode's classes, after the target has resolved any forms that
    /// allow wider allocation classes.
    pub final_register_classes: bool,
    /// The units of the registers the function's target does not have.
    pub unavailable: &'a RegisterUnits,
    pub errors: &'a mut Vec<VerifyError>,
    /// The context of an error, made when there is one.
    pub location: &'a dyn Fn() -> String,
}

/// Which of an operation's operands its opcode describes. It may name others, which are not there.
struct Described(SmallVec<[u64; 2]>);

impl Described {
    fn new(operands: usize) -> Self {
        Described(SmallVec::from_elem(0, operands.div_ceil(64)))
    }
    fn insert(&mut self, operand: usize) {
        if let Some(word) = self.0.get_mut(operand / 64) {
            *word |= 1 << (operand % 64);
        }
    }
    fn contains(&self, operand: usize) -> bool {
        self.0[operand / 64] >> (operand % 64) & 1 == 1
    }
}

/// Whether two register classes have a register in common.
fn share_members(first: RegisterClass, second: RegisterClass) -> bool {
    first == second || first.members().any(|member| second.contains(member))
}

impl MachineCheck<'_> {
    /// Attach the operand or result number only to errors of that constraint.
    fn at(&mut self, kind: &str, index: usize, check: impl FnOnce(&mut Self)) {
        let start = self.errors.len();
        check(self);
        for error in &mut self.errors[start..] {
            error.context.push_str(&format!(": {kind} {index}"));
        }
    }

    fn error(&mut self, message: impl Into<String>) {
        self.errors.push(VerifyError {
            context: (self.location)(),
            message: message.into(),
        });
    }
}

/// The register a value is in: `None` for a value that is not a register value, `Some(None)`
/// for a register value that has not been given a register.
fn value_register(ty: &Type) -> Option<Option<Register>> {
    match ty {
        Type::Class(class) => Some(class.assigned),
        Type::Register(fixed) => Some(Some(fixed.register)),
        Type::Fixed(_, constraint) => Some(Register::by_text_name(&constraint.register)),
        // A generic value is a register value without a register yet.
        Type::Scalar { .. } | Type::Llvm(_) => Some(None),
        _ => None,
    }
}

fn selected(register: Option<Register>, subregister: Option<SubRegIndex>) -> Option<Register> {
    match (register, subregister) {
        (Some(register), Some(index)) => register.recursive_sub_register(index),
        (register, None) => register,
        (None, Some(_)) => None,
    }
}

/// The operand view used by the instruction's spelling (Python's `encoded_register`).
fn encoded_register(constraint: Option<&Type>, register: Option<Register>) -> Option<Register> {
    match constraint? {
        Type::Register(fixed) => selected(register, fixed.subregister),
        Type::Class(class) => {
            let register = selected(register, class.subregister)?;
            match class.outer {
                Some(outer) => outer.outer_register(register),
                None => Some(register),
            }
        }
        _ => None,
    }
}

fn constraint_units(constraint: &Type) -> Option<RegisterUnits> {
    match constraint {
        Type::Register(fixed) => Some(fixed.register.units()),
        Type::Class(class) => Some(class.class.info().units),
        _ => None,
    }
}

fn expected_units(constraint: Constraint) -> RegisterUnits {
    match constraint {
        Constraint::Register(register) => register.units(),
        Constraint::Class(class) => class.info().units,
    }
}

fn expected_name(constraint: Constraint) -> String {
    match constraint {
        Constraint::Register(register) => register.text_name(),
        Constraint::Class(class) => class.text_name(),
    }
}

impl MachineCheck<'_> {
    fn check_subregister(&mut self, register: Register, subregister: Option<SubRegIndex>) {
        if let Some(index) = subregister
            && register.recursive_sub_register(index).is_none()
        {
            self.error(format!(
                "No subregister {} for {}",
                index.name(),
                register.name()
            ));
        }
    }

    fn check_available(&mut self, register: Register) {
        if register.units().intersects(self.unavailable) {
            self.error(format!(
                "The target does not have register {}",
                register.name()
            ));
        }
    }

    pub(super) fn check_result_constraint(&mut self, constraint: &Type) {
        match constraint {
            Type::Register(fixed) => {
                self.check_available(fixed.register);
                self.check_subregister(fixed.register, fixed.subregister);
            }
            Type::Class(class) => match class.assigned {
                None if self.registers_assigned => self.error("No register assigned"),
                None => {}
                Some(register) => {
                    self.check_available(register);
                    self.check_subregister(register, class.subregister);
                    if !class.class.contains(register) {
                        self.error(format!(
                            "Register {} not a member of x.{}",
                            register.name(),
                            class.class.text_name()
                        ));
                    }
                }
            },
            _ => {}
        }
    }

    /// The register checks of an operand constrained by `constraint` reading `value_type`.
    fn check_operand_constraint(&mut self, constraint: &Type, value_type: &Type) {
        match constraint {
            Type::State if !matches!(value_type, Type::State | Type::AntiDependency) => {
                self.error("Expected state value for state operand");
            }
            Type::Register(fixed) => {
                self.check_available(fixed.register);
                self.check_subregister(fixed.register, fixed.subregister);
                let Some(register) = value_register(value_type) else {
                    self.error("value is not a register value");
                    return;
                };
                let expected = selected(Some(fixed.register), fixed.subregister);
                let got = selected(register, fixed.subregister);
                if self.registers_assigned && register.is_some() && got != expected {
                    self.error(format!(
                        "expected value in register {}, got {}",
                        expected.map_or("?", Register::name),
                        got.map_or("?", Register::name)
                    ));
                }
                if self.registers_assigned
                    && let Some(register) = register
                {
                    self.check_subregister(register, fixed.subregister);
                }
            }
            Type::Class(class) => {
                let Some(register) = value_register(value_type) else {
                    self.error("value is not a register value");
                    return;
                };
                // The value is in a register of the class, as after allocation, where the operand
                // reads the value's register itself (a subregister index then selects from it):
                // the value's class and the operand's have a register in common, or a fixed
                // register is a member. A flags value feeds no GR64 operand, and a
                // `vr256<sub_xmm>` value no `vr128` operand, though their units overlap.
                match value_type {
                    // A fixed register may also be part of a member, as EDI of RDI for a
                    // `gr64<sub_32bit>` operand.
                    Type::Register(fixed)
                        if !class.class.contains(fixed.register)
                            && !class.class.members().any(|member| {
                                member
                                    .info()
                                    .sub_registers
                                    .iter()
                                    .any(|&(_, sub)| sub == fixed.register)
                            }) =>
                    {
                        self.error(format!(
                            "value in {} read by an operand of x.{}",
                            fixed.register.name(),
                            class.class.text_name()
                        ));
                    }
                    Type::Class(value_class) if !share_members(value_class.class, class.class) => {
                        self.error(format!(
                            "value of x.{} read by an operand of x.{}",
                            value_class.class.text_name(),
                            class.class.text_name()
                        ));
                    }
                    _ => {}
                }
                if self.registers_assigned
                    && let Some(register) = register
                {
                    if !class.class.contains(register) {
                        self.error(format!(
                            "Register {} not a member of x.{}",
                            register.name(),
                            class.class.text_name()
                        ));
                    }
                    self.check_subregister(register, class.subregister);
                    if let Some(outer) = class.outer
                        && !outer
                            .members()
                            .any(|m| m.units().contains(&register.units()))
                    {
                        self.error(format!(
                            "No register of x.{} around {}",
                            outer.text_name(),
                            register.name()
                        ));
                    }
                }
            }
            _ => {}
        }
    }

    /// `constraint`, of an operand or a result, names registers sharing units with `expected`.
    fn check_register_constraint(
        &mut self,
        what: &dyn Fn() -> String,
        constraint: Option<&Type>,
        expected: Constraint,
    ) {
        let Some(units) = constraint.and_then(constraint_units) else {
            self.error(format!("{} must be a register", what()));
            return;
        };
        if !units.intersects(&expected_units(expected)) {
            self.error(format!("{} must be in {}", what(), expected_name(expected)));
        }
    }

    /// The register an instruction names must be one its opcode can encode.
    fn check_encoded_register(
        &mut self,
        what: &dyn Fn() -> String,
        constraint: Option<&Type>,
        register: Option<Register>,
        expected: Constraint,
    ) {
        let Some(register) = encoded_register(constraint, register) else {
            return;
        };
        let admitted = match expected {
            Constraint::Register(expected) => register == expected,
            Constraint::Class(class) => class.contains(register),
        };
        if !admitted {
            self.error(format!(
                "{} uses ${}, which is not in the final opcode class {}",
                what(),
                register.name(),
                expected_name(expected)
            ));
        }
    }

    /// The register operand `index` of `op` is read from (Python's `encoded_input`).
    fn encoded_input(
        &self,
        op: &crate::ir::Operation,
        opcode: Opcode,
        index: usize,
        constraint: Option<&Type>,
    ) -> Option<Register> {
        if let Some(Type::Register(fixed)) = constraint {
            return Some(fixed.register);
        }
        let c = self.context;
        let value = c.operand(*op.operands().get(index)?).value?;
        if let Some(Type::Class(class)) = constraint
            && state::is_arbitrary(c, value)
        {
            // Any register will do: that of the tied result, else the first of the class.
            let tied = opcode
                .info()
                .operands()
                .iter()
                .find_map(|spec| match *spec {
                    OperandSpec::WriteRegister {
                        result,
                        tied_to: Some(tied),
                        ..
                    } if usize::from(tied) == index => op.results().get(usize::from(result)),
                    _ => None,
                });
            return match tied {
                Some(&result) => value_register(&c.value(result).ty).flatten(),
                None => class.class.members().next(),
            };
        }
        value_register(&c.value(value).ty).flatten()
    }

    fn check_tie(&mut self, operand_type: &Type, operand: &Type, result: &Type) {
        if !self.registers_assigned {
            return;
        }
        let (Type::Class(operand_class), Type::Class(result_class)) = (operand, result) else {
            return;
        };
        let operand_register = value_register(operand_type).flatten();
        let operand_register = selected(operand_register, operand_class.subregister);
        let result_register = selected(result_class.assigned, result_class.subregister);
        if let (Some(a), Some(b)) = (operand_register, result_register)
            && a != b
        {
            self.error(format!(
                "Registers on tied operands do not match: {}, {}",
                a.name(),
                b.name()
            ));
        }
    }

    /// The address properties of the `n`th address operand description.
    fn nth_address(machine: &[PropValue], n: usize) -> Option<&AddressProps> {
        machine
            .iter()
            .filter_map(|value| match value {
                PropValue::Mem(address) => Some(address),
                _ => None,
            })
            .nth(n)
    }

    pub(super) fn check_operation(
        &mut self,
        o: crate::ir::OperationId,
        opcode: Opcode,
        edges: usize,
    ) {
        let c = self.context;
        let info = opcode.info();
        let op = c.operation(o);
        let Some(properties) = c.properties::<OperationProperties>(o) else {
            self.error("wrong property object type for MIR");
            return;
        };
        let layout = info.properties();
        if properties.fields().len() != layout.len()
            || !properties
                .fields()
                .iter()
                .zip(layout)
                .all(|(value, field)| value.fits(field.kind))
        {
            self.error("properties do not match the layout of the opcode");
            return;
        }
        let constraints = &properties.operand_constraints;
        let results: SmallVec<[&Type; 4]> = op.results().iter().map(|&v| &c.value(v).ty).collect();
        let operand_values: SmallVec<[Option<&Type>; 8]> = op
            .operands()
            .iter()
            .map(|&id| c.operand(id).value.map(|v| &c.value(v).ty))
            .collect();
        if constraints.len() != operand_values.len() {
            self.error("Number of constraints does not match number of operands");
        }
        // Results.
        for (index, &result) in results.iter().enumerate() {
            self.at("Result", index, |check| {
                check.check_result_constraint(result)
            });
        }
        // Operands.
        for (index, value_type) in operand_values.iter().enumerate() {
            if let (Some(Some(constraint)), Some(value_type)) = (constraints.get(index), value_type)
            {
                self.at("OpOperand", index, |check| {
                    check.check_operand_constraint(constraint, value_type)
                });
            }
        }
        // Ties, from the opcode's description.
        for spec in info.operands() {
            if let OperandSpec::WriteRegister {
                result,
                tied_to: Some(tied),
                ..
            } = *spec
            {
                let (Some(result_type), Some(Some(constraint)), Some(Some(value_type))) = (
                    results.get(usize::from(result)),
                    constraints.get(usize::from(tied)),
                    operand_values.get(usize::from(tied)),
                ) else {
                    continue;
                };
                self.at("OpOperand", usize::from(tied), |check| {
                    check.check_tie(value_type, constraint, result_type)
                });
            }
        }
        // Operands and results against the description.
        let mut described = Described::new(constraints.len());
        let mut address_number = 0;
        for spec in info.operands() {
            match *spec {
                OperandSpec::ReadState { operand } => {
                    let index = usize::from(operand);
                    described.insert(index);
                    match constraints.get(index) {
                        None => self.error(format!("missing operand {index} (state)")),
                        Some(Some(Type::State)) => {}
                        Some(_) => self.error(format!("operand {index} (state) must be a state")),
                    }
                }
                OperandSpec::ReadRegister {
                    name,
                    operand,
                    constraint,
                } => {
                    let index = usize::from(operand);
                    let what = || format!("operand {index} ({})", spec_name(name, constraint));
                    described.insert(index);
                    match constraints.get(index) {
                        None => self.error(format!("missing {}", what())),
                        Some(found) => {
                            let found = found.as_ref();
                            self.check_register_constraint(&what, found, constraint);
                            if self.final_register_classes {
                                let register = self.encoded_input(op, opcode, index, found);
                                self.check_encoded_register(&what, found, register, constraint);
                            }
                        }
                    }
                }
                OperandSpec::WriteState { result }
                | OperandSpec::AntiDependencyState { result } => {
                    match results.get(usize::from(result)) {
                        // A state orders what comes after, so it stays.
                        None => self.error(format!("missing result {result} (state)")),
                        Some(Type::State | Type::AntiDependency) => {}
                        Some(_) => self.error(format!("result {result} (state) must be a state")),
                    }
                }
                OperandSpec::WriteRegister {
                    name,
                    result,
                    constraint,
                    early_clobber,
                    omissible,
                    ..
                } => {
                    let what = || format!("result {result} ({})", spec_name(name, constraint));
                    // Only what the opcode marks may be left out, as VZEROUPPER goes without its
                    // YMM results. Without a written register the allocator would keep a value
                    // there across.
                    if results.get(usize::from(result)).is_none() && !omissible {
                        self.error(format!("missing {}", what()));
                    }
                    if let Some(found) = results.get(usize::from(result)) {
                        self.check_register_constraint(&what, Some(found), constraint);
                        if self.final_register_classes {
                            let register = value_register(found).flatten();
                            self.check_encoded_register(&what, Some(found), register, constraint);
                        }
                        if early_clobber
                            && !matches!(found, Type::Class(c) if c.early_clobber)
                            && !matches!(found, Type::Register(r) if r.early_clobber)
                        {
                            // Without the mark nothing keeps the result out of the registers of
                            // the operands (the register verifier).
                            self.error(format!(
                                "{} is written before the operands are read: it must be \
                                 early_clobber",
                                what()
                            ));
                        }
                    }
                }
                OperandSpec::Address { name, kind, .. } => {
                    let Some(address) = Self::nth_address(properties.fields(), address_number)
                    else {
                        continue;
                    };
                    address_number += 1;
                    let (base_class, index_class) = match kind {
                        AddressKind::Plain => (CLS_GR64, CLS_GR64),
                        AddressKind::NoRex => (CLS_GR64_NOREX, CLS_GR64_NOREX),
                        AddressKind::XmmIndex => (CLS_GR64, CLS_VR128),
                        AddressKind::YmmIndex => (CLS_GR64, CLS_VR256),
                        AddressKind::EvexXmmIndex => (CLS_GR64, CLS_VR128X),
                        AddressKind::EvexYmmIndex => (CLS_GR64, CLS_VR256X),
                        AddressKind::ZmmIndex => (CLS_GR64, CLS_VR512),
                    };
                    for (index, class) in [(address.base, base_class), (address.index, index_class)]
                    {
                        let Ok(index) = usize::try_from(index) else {
                            continue;
                        };
                        if index >= constraints.len() {
                            continue; // reported with the referenced operands
                        }
                        described.insert(index);
                        let what = || format!("operand {index} ({name} address)");
                        let found = constraints[index].as_ref();
                        let class = Constraint::Class(class);
                        self.check_register_constraint(&what, found, class);
                        if self.final_register_classes {
                            let register = self.encoded_input(op, opcode, index, found);
                            self.check_encoded_register(&what, found, register, class);
                        }
                    }
                }
                _ => {}
            }
        }
        // The register inputs an x87 expression program names (`f64:1`, `s32:2`).
        for (field, value) in info.properties().iter().zip(properties.fields()) {
            if let (true, PropValue::Template(program)) = (field.name == "program", value) {
                // A direct input (`fldt:1`) is a state dependency its own spec describes.
                for word in program.to_text().split_whitespace() {
                    if let Some((kind, number)) = word.split_once(':')
                        && !kind.starts_with("fld")
                        && let Ok(number) = number.parse::<usize>()
                    {
                        described.insert(number);
                        let class = Constraint::Class(match kind {
                            "s32" => CLS_GR32,
                            "s64" | "u64" => CLS_GR64,
                            _ => CLS_VR128,
                        });
                        if self.final_register_classes {
                            let what = || format!("operand {number} (program)");
                            let found = constraints.get(number).and_then(Option::as_ref);
                            let register = self.encoded_input(op, opcode, number, found);
                            self.check_encoded_register(&what, found, register, class);
                        }
                    }
                }
            }
        }
        // The register operands an inline assembly template refers to.
        for value in properties.fields() {
            if let PropValue::Asm(asm) = value {
                for entry in &asm.entries {
                    if let Some(address) = &entry.address {
                        for number in [address.base, address.index] {
                            if let Ok(index) = usize::try_from(number)
                                && let Some(binding) = constraints.get(index)
                            {
                                described.insert(index);
                                self.check_register_constraint(
                                    &|| format!("operand {index} (asm address)"),
                                    binding.as_ref(),
                                    Constraint::Class(CLS_GR64),
                                );
                            }
                        }
                    } else if entry.names_operand() {
                        described.insert(entry.index as usize);
                    }
                }
                for &(operand, result) in &asm.ties {
                    described.insert(operand as usize);
                    let partner = constraints.get(operand as usize).and_then(Option::as_ref);
                    match (results.get(result as usize), partner) {
                        (Some(Type::Class(_)), Some(Type::Class(_))) => {}
                        (Some(Type::Register(result)), Some(Type::Register(partner)))
                            if result.early_clobber
                                && partner.register == result.register
                                && partner.subregister == result.subregister => {}
                        (Some(Type::Register(_)), _) => {
                            self.error("Fixed early-clobber tie requires the same register operand")
                        }
                        _ => self.error("INLINEASM: a tied operand needs a register class"),
                    }
                }
            }
        }
        for (index, constraint) in constraints.iter().enumerate() {
            if !described.contains(index) && matches!(constraint, Some(Type::Class(_))) {
                self.error(format!(
                    "operand {index} is none the opcode describes, so it must be in a fixed register"
                ));
            }
        }
        // Referenced operands and frame slots.
        for value in properties.fields() {
            if let PropValue::Asm(asm) = value {
                for entry in &asm.entries {
                    if let Some(a) = &entry.address
                        && let Some(c) = &a.address
                        && let AddressTarget::FrameSlot(name) = &c.target
                    {
                        let f = self.function;
                        if f.properties.contains(&FunctionProperty::FrameLowered) {
                            self.error("asm: lowered frame still has a symbolic frame address");
                        } else if let Some(slot) = f.stack_objects.iter().find(|s| &s.name == name)
                        {
                            if f.properties.contains(&FunctionProperty::FrameLayouted) {
                                match slot.offset {
                                    Some(offset) if offset >= 0 => {
                                        if slot.incoming_offset.is_none()
                                            && offset as u64 + slot.size_bytes > f.frame_size
                                        {
                                            self.error("asm: stack object lies outside the frame");
                                        }
                                    }
                                    _ => self.error("asm: stack object has no valid frame offset"),
                                }
                            }
                        } else {
                            self.error(format!(
                                "unknown stack slot '{}'; globals require @",
                                name.escaped()
                            ));
                        }
                    }
                }
                let template = properties
                    .fields()
                    .iter()
                    .find_map(|v| match v {
                        PropValue::Template(t) => Some(t.as_bytes()),
                        _ => None,
                    })
                    .unwrap_or_default();
                for error in asm.reference_errors(
                    &results,
                    constraints,
                    edges,
                    template,
                    &operand_values,
                    self.function,
                ) {
                    self.error(error);
                }
                for entry in &asm.entries {
                    if let Some(address) = &entry.address {
                        for index in [
                            i64::from(address.base),
                            i64::from(address.index),
                            entry.index,
                        ] {
                            if index >= 0 && index as usize >= operand_values.len() {
                                self.error(format!(
                                    "asm refers to operand {index}, operation has {}",
                                    operand_values.len()
                                ));
                            }
                        }
                    }
                }
            }
            let (address, constant) = match value {
                PropValue::Mem(address) => (Some(address), address.address.as_ref()),
                PropValue::Address(constant) => (None, Some(constant)),
                _ => (None, None),
            };
            if let Some(address) = address {
                for index in [address.base, address.index] {
                    if index >= 0 && index as usize >= operand_values.len() {
                        self.error(format!(
                            "address refers to operand {index}, operation has {}",
                            operand_values.len()
                        ));
                    }
                }
            }
            if let Some(constant) = constant
                && let AddressTarget::FrameSlot(name) = &constant.target
                && !self
                    .function
                    .stack_objects
                    .iter()
                    .any(|slot| &slot.name == name)
            {
                self.error(format!(
                    "unknown stack slot '{}'; globals require @",
                    name.escaped()
                ));
            }
        }
        self.check_control_flow(op, opcode, edges);
    }

    pub(super) fn check_control_flow(
        &mut self,
        op: &crate::ir::Operation,
        opcode: Opcode,
        edges: usize,
    ) {
        let info = opcode.info();
        let expected = match info.control_flow {
            ControlFlow::None => None,
            ControlFlow::Jump | ControlFlow::Exit => Some(1),
            ControlFlow::Conditional
            | ControlFlow::ConditionalFixed
            | ControlFlow::Invoke
            | ControlFlow::Always => Some(2),
            ControlFlow::NoReturn => Some(0),
            ControlFlow::Indirect | ControlFlow::Dispatch | ControlFlow::AsmGoto => None,
        };
        // An invoke that may jump back has its abnormal edge last (doc/returns_twice.md).
        let abnormal_invoke = info.control_flow == ControlFlow::Invoke
            && edges == 3
            && op.block.is_some_and(|block| {
                self.context
                    .block(block)
                    .outgoing()
                    .get(2)
                    .is_some_and(|&edge| {
                        crate::mir::returns_twice::is_dispatch(
                            self.context,
                            self.context.edge(edge).dest,
                        )
                    })
            });
        if let Some(expected) = expected
            && edges != expected
            && !abnormal_invoke
        {
            self.error(format!(
                "{:?} terminator needs {expected} outgoing edges, has {edges}",
                info.control_flow
            ));
        }
        if info.has_trait(traits::TERMINATOR) != (info.control_flow != ControlFlow::None) {
            self.error("a terminator has a control-flow shape, and only a terminator");
        }
    }
}

/// Whether an edge may feed `value_type` to a block argument of machine type `argument`: the
/// registers match when both are known (Python's `_check_block_edge_operand`). `Err` is the
/// message.
pub(super) fn check_edge(
    argument: &Type,
    value_type: &Type,
    registers_assigned: bool,
) -> Result<(), String> {
    match argument {
        Type::State => {
            if matches!(value_type, Type::State | Type::AntiDependency) {
                Ok(())
            } else {
                Err("Expected state value to match block argument".into())
            }
        }
        Type::Register(_) | Type::Class(_) | Type::Fixed(..) => {
            if !registers_assigned {
                check_edge_bank(argument, value_type)?;
            }
            let Some(register) = value_register(value_type) else {
                return Err("value is not a register value".into());
            };
            let subregister = match argument {
                Type::Register(fixed) => fixed.subregister,
                Type::Class(class) => class.subregister,
                _ => None,
            };
            let argument_register = selected(value_register(argument).flatten(), subregister);
            let operand_register = selected(register, subregister);
            match (registers_assigned, operand_register, argument_register) {
                (true, Some(a), Some(b)) if a != b => Err(format!(
                    "Register does not match block argument: {}, expected {}",
                    a.name(),
                    b.name()
                )),
                _ => Ok(()),
            }
        }
        _ => Ok(()),
    }
}

/// The register units of a machine constraint, its spelling, and whether it is a fixed register.
fn bank(ty: &Type) -> Option<(RegisterUnits, String, bool)> {
    match ty {
        Type::Register(fixed) => Some((
            fixed.register.units(),
            fixed.register.name().to_string(),
            true,
        )),
        Type::Class(class) => Some((
            class.class.info().units,
            format!("x.{}", class.class.text_name()),
            false,
        )),
        _ => None,
    }
}

/// Before allocation an edge may pass a value in another register of the argument's kind, for
/// the allocator copies it: a value of a class sharing units with the argument's, or one fixed
/// register to another. A value of another bank, a vector to an integer argument, no copy puts
/// there (Python's `_check_edge_bank`).
fn check_edge_bank(argument: &Type, value_type: &Type) -> Result<(), String> {
    let argument = match argument {
        Type::Fixed(_, constraint) => match Register::by_text_name(&constraint.register) {
            Some(register) => Type::Register(crate::mir::FixedRegister {
                register,
                subregister: None,
                early_clobber: false,
            }),
            None => return Ok(()),
        },
        other => other.clone(),
    };
    let (Some((units, value_name, value_fixed)), Some((expected, argument_name, argument_fixed))) =
        (bank(value_type), bank(&argument))
    else {
        return Ok(());
    };
    if value_fixed && argument_fixed {
        return Ok(());
    }
    if !units.intersects(&expected) {
        return Err(format!(
            "A value in {value_name} cannot be copied to a block argument in {argument_name}"
        ));
    }
    Ok(())
}

/// The name of what a register spec describes: its own, or that of the fixed register or class it
/// stands for (Python's `_spec_name`).
fn spec_name(name: &str, constraint: crate::x86::instructions::Constraint) -> String {
    use crate::x86::instructions::Constraint;
    if !name.is_empty() {
        return name.to_string();
    }
    match constraint {
        Constraint::Register(register) => register.name().to_string(),
        Constraint::Class(class) => class.name().to_string(),
    }
}
