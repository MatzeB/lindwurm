//! A call of inline assembly as `INLINEASM` (Python `_isel_inline_asm.py`).
//!
//! LLVM numbers the constraints outputs first: each direct output is a result of the call, a
//! struct of them where there are several; an indirect one, as `=*m`, and every input take the
//! call's arguments in order. Inputs are registers, fixed or of a class, immediates where the
//! constraint allows one and the value is a constant, or memory where the argument is its
//! address. An input tied to an output shares the output's register. An early-clobber output
//! (`=&r`) is written before the inputs are read. The operation takes the call's state and makes
//! one, whether or not the assembly has side effects: it stays where the program has it.

use super::address::AddressMatch;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::generic::GenericOp;
use crate::mir::{ClassConstraint, DataValue, FixedRegister, LlvmType, Type};
use crate::x86::available_registers::missing_register_units;
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::{FeatureAVX512, FeatureBWI, FeatureEGPR, FeatureVLX, Features};
use crate::x86::inline_asm::{
    ColumnError, Constraint, Constraints, GPR_CLASSES, gpr_class, gpr_subregister,
    parse_constraints, permits_memory, permits_reload,
};
use crate::x86::instructions::{
    INLINEASM, INLINEASM_BR, KMOVDkr, KMOVDrk, KMOVQkr, KMOVQrk, KMOVWkr, KMOVWrk, MOV64toPQIrr,
    MOVDI2PDIrr, MOVPDI2DIrr, MOVPQIto64rr, Opcode, SHL32ri, SHR32ri, VEXTRACTF32X4Zrri,
    VEXTRACTF64X4Zrri, VMOV64toPQIZrr, VMOVAPSZrr, VMOVDI2PDIZrr, VMOVPDI2DIZrr, VMOVPQIto64Zrr,
};
use crate::x86::operands::{AddressProps, AsmOperand, AsmOperandKind, AsmOperands, PropValue};
use crate::x86::registers::{
    CLS_GR64, CLS_VK16WM, CLS_VK32WM, CLS_VK64, CLS_VK64WM, CLS_VR128, CLS_VR128X, CLS_VR256,
    CLS_VR256X, CLS_VR512, Register, RegisterClass, RegisterUnits, SubRegIndex, sub_8bit,
    sub_8bit_hi, sub_16bit, sub_32bit, sub_xmm, sub_ymm,
};

impl Selector<'_> {
    /// Python includes the dataclass representation of a value type in
    /// binding failures, including the reasons collected across columns.
    fn diagnostic_type(&self, ty: &LlvmType) -> String {
        let structure = |fields: &[LlvmType], packed: bool| {
            let mut elements = fields
                .iter()
                .map(|f| self.diagnostic_type(f))
                .collect::<Vec<_>>()
                .join(", ");
            if fields.len() == 1 {
                elements.push(',');
            }
            let packed = if packed { "True" } else { "False" };
            format!("contained_types=({elements}), packed={packed}")
        };
        match ty {
            LlvmType::Array { count, element } => format!(
                "ArrayType(contained_types=({},), num_elements={count})",
                self.diagnostic_type(element)
            ),
            LlvmType::Struct { fields, packed } => {
                format!("StructType({})", structure(fields, *packed))
            }
            LlvmType::Named(text) => {
                let name = match crate::llvm_parse::parse_type_name(&text[1..]) {
                    Some(crate::llvm_ir::TypeName::Named(bytes)) => {
                        crate::bytes::python_repr(bytes.as_ref(), false)
                    }
                    _ => "None".into(),
                };
                // Resolve one level at a time to retain the names of nested fields.
                let mut body = ty.clone();
                body.resolve_named_in_layout(&self.layout);
                let (fields, has_body) = match &body {
                    LlvmType::Struct { fields, packed } => (structure(fields, *packed), "True"),
                    _ => (structure(&[], false), "False"),
                };
                format!("IdentifiedStructType({fields}, name={name}, _has_body={has_body})")
            }
            _ => register_type_repr(ty),
        }
    }

    fn asm_bits(&self, ty: &LlvmType) -> Result<u32> {
        match ty {
            LlvmType::Integer(1) => Ok(8),
            LlvmType::Integer(bits @ (8 | 16 | 32 | 64)) => Ok(*bits),
            LlvmType::Pointer { .. } | LlvmType::Double => Ok(64),
            LlvmType::Float => Ok(32),
            other => match vector_bits(other) {
                0 => Err(format!(
                    "inline asm operand of type {}",
                    self.diagnostic_type(other)
                )),
                bits => Ok(bits),
            },
        }
    }
}

fn register_type_repr(ty: &LlvmType) -> String {
    match ty {
        LlvmType::Integer(bits) => format!("IntegerType(contained_types=(), bits={bits})"),
        LlvmType::Pointer { address_space } => {
            format!("PointerType(contained_types=(), address_space_id={address_space})")
        }
        LlvmType::Vector {
            count,
            scalable,
            element,
        } => format!(
            "VectorType(contained_types=({},), num_elements={count}, scalable={})",
            register_type_repr(element),
            if *scalable { "True" } else { "False" }
        ),
        _ => format!("{ty}(contained_types=())"),
    }
}

/// The width of a vector one vector register holds whole, 0 for other types.
fn vector_bits(ty: &LlvmType) -> u32 {
    let LlvmType::Vector {
        count,
        scalable: false,
        element,
    } = ty
    else {
        return 0;
    };
    let lane = match **element {
        LlvmType::Float => 32,
        LlvmType::Double => 64,
        LlvmType::Half | LlvmType::BFloat => 16,
        LlvmType::Integer(bits) if [8, 16, 32, 64].contains(&bits) => bits,
        LlvmType::Pointer { address_space: 0 } => 64,
        _ => return 0,
    };
    match u64::from(lane) * count {
        bits @ (128 | 256 | 512) => bits as u32,
        _ => 0,
    }
}

/// A float, double or vector that fits one vector register.
fn is_vector(ty: &LlvmType) -> bool {
    matches!(ty, LlvmType::Float | LlvmType::Double) || vector_bits(ty) != 0
}

/// A float or double in a general-purpose register, moved there and back around the template.
fn gpr_float(ty: &LlvmType) -> Result<bool> {
    if matches!(ty, LlvmType::Vector { .. }) {
        return Err(format!(
            "inline asm vector of type {} in a general register",
            register_type_repr(ty)
        ));
    }
    Ok(matches!(ty, LlvmType::Float | LlvmType::Double))
}

/// The 64-bit register around a general-purpose register `{eax}` names, and the part of it;
/// vector registers are as they are.
fn full_register(register: Register) -> (Register, Option<SubRegIndex>) {
    for full in CLS_GR64.members() {
        if full == register {
            return (full, None);
        }
        for index in [sub_32bit, sub_16bit, sub_8bit, sub_8bit_hi] {
            if full.recursive_sub_register(index) == Some(register) {
                return (full, Some(index));
            }
        }
    }
    (register, None)
}

/// Refuse a register named for an operand that the target does not have, as llc does for vector
/// and mask registers. It takes R16 to R31 without EGPR too; nothing here can hold a value in one,
/// with it or without. A clobber may name any register, for both.
fn check_named_register(features: &Features, register: Register) -> Result<()> {
    let name = register.info().asm_name;
    if register
        .units()
        .intersects(&missing_register_units(features))
    {
        return Err(format!(
            "inline asm register {name}, which the target does not have"
        ));
    }
    let mut legacy = features.clone();
    legacy.remove(FeatureEGPR);
    if register
        .units()
        .intersects(&missing_register_units(&legacy))
    {
        return Err(format!("inline asm register {name}"));
    }
    Ok(())
}

/// The register an operand in the named register `register` is in, and the part of it.
fn fixed(register: Register, ty: &LlvmType, bits: u32) -> Result<(Register, Option<SubRegIndex>)> {
    let (full, mut index) = full_register(register);
    if CLS_GR64.contains(full) {
        // Diagnose a vector in a general-purpose register before allocation.
        gpr_float(ty)?;
        if index != Some(sub_8bit_hi) || *ty != LlvmType::Integer(8) {
            index = gpr_subregister(bits);
        }
    } else {
        // LLVM selects the width of a general-purpose register from the operand type. The XMM,
        // YMM and ZMM spellings, however, each require their own vector width.
        let expected = match bits {
            256 => CLS_VR256X,
            512 => CLS_VR512,
            _ => CLS_VR128X,
        };
        if !expected.contains(full) || bits < 32 {
            return Err(format!(
                "inline asm register {} for a {bits}-bit value",
                full.info().asm_name
            ));
        }
    }
    Ok((full, index))
}

fn register_class(constraint: &Constraint, ty: &LlvmType, bits: u32) -> Result<RegisterClass> {
    if is_vector(ty) && constraint.allows_vector() {
        return Ok(match vector_bits(ty) {
            256 => CLS_VR256,
            512 => CLS_VR512,
            _ => CLS_VR128,
        });
    }
    if constraint.allows_register() {
        return Ok(gpr_class(&constraint.codes, bits));
    }
    Err(format!(
        "inline asm constraint '{}' for a value of type {}",
        constraint.codes,
        register_type_repr(ty)
    ))
}

/// An input made once the operation exists ([`Selector::register_input`]).
enum Deferred {
    /// An `i1`, zero-extended to the whole register, and then moved by the opcode, if any.
    Boolean(ValueId, Option<Opcode>),
    /// A float or double in a general-purpose register, or an integer in an XMM one, moved there by
    /// the opcode.
    Move(Opcode, ValueId),
    ThroughZmm(ValueId, RegisterClass),
    /// A byte in a high-byte register, shifted to its place in the enclosing one: transfers to a
    /// fixed register copy all of it, and no `movb` to AH can read a register that needs REX.
    HighByte(ValueId),
    /// An integer zero-extended from the first width to the second, for a wider tied register.
    Extended(ValueId, u32, u32, Option<RegisterClass>),
    Constrained(ValueId, RegisterClass),
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Location {
    Register(Register),
    Class(RegisterClass),
}

/// A resolved LLVM asm register operand, before allocation.
#[derive(Clone)]
struct RegisterBinding {
    location: Location,
    part: Option<SubRegIndex>,
    ty: LlvmType,
    bits: u32,
    /// The instruction in front of the template that takes an input into the register.
    read: Option<Opcode>,
    /// The instruction behind the template that takes an output out of it.
    write: Option<Opcode>,
}

impl RegisterBinding {
    fn new(
        location: Location,
        part: Option<SubRegIndex>,
        ty: &LlvmType,
        bits: u32,
    ) -> Result<Self> {
        let gpr = match location {
            Location::Register(register) => CLS_GR64.contains(register),
            Location::Class(class) => GPR_CLASSES.contains(&class),
        };
        let moves = if part == Some(sub_8bit_hi) {
            Some((SHL32ri, SHR32ri))
        } else if gpr && gpr_float(ty)? {
            Some(if *ty == LlvmType::Float {
                (MOVPDI2DIrr, MOVDI2PDIrr)
            } else {
                (MOVPQIto64rr, MOV64toPQIrr)
            })
        } else if matches!(location, Location::Register(r) if CLS_VR128X.contains(r))
            && !is_vector(ty)
        {
            // Only EVEX transfers reach high XMM registers, even without VL.
            Some(
                if matches!(location, Location::Register(r) if !CLS_VR128.contains(r)) {
                    if bits == 32 {
                        (VMOVDI2PDIZrr, VMOVPDI2DIZrr)
                    } else {
                        (VMOV64toPQIZrr, VMOVPQIto64Zrr)
                    }
                } else if bits == 32 {
                    (MOVDI2PDIrr, MOVPDI2DIrr)
                } else {
                    (MOV64toPQIrr, MOVPQIto64rr)
                },
            )
        } else {
            None
        };
        Ok(Self {
            location,
            part,
            ty: ty.clone(),
            bits,
            read: moves.map(|m| m.0),
            write: moves.map(|m| m.1),
        })
    }

    /// A scalar in a mask register, named or of their class (Python's `_mask_binding`).
    fn mask(ctx: &Selector<'_>, constraint: &Constraint, ty: &LlvmType) -> Result<Self> {
        if !matches!(ty, LlvmType::Integer(_)) {
            return Err("inline asm mask constraints need scalar integer operands".into());
        }
        let bits = ctx.asm_bits(ty)?;
        let features = &ctx.policy.features;
        if !features.contains(FeatureAVX512) {
            return Err("inline asm mask constraints require AVX-512F".into());
        }
        let wide = features.contains(FeatureBWI);
        if !wide && bits > 16 {
            return Err("inline asm mask operands above 16 bits require AVX-512BW".into());
        }
        let (class, read, write) = match bits {
            64 => (CLS_VK64WM, KMOVQkr, KMOVQrk),
            _ if wide => (CLS_VK32WM, KMOVDkr, KMOVDrk),
            _ => (CLS_VK16WM, KMOVWkr, KMOVWrk),
        };
        Ok(Self {
            location: constraint
                .register
                .map_or(Location::Class(class), Location::Register),
            part: None,
            ty: ty.clone(),
            bits,
            read: Some(read),
            write: Some(write),
        })
    }

    fn resolve(ctx: &Selector<'_>, constraint: &Constraint, ty: &LlvmType) -> Result<Self> {
        if constraint.codes == "^Yk" || constraint.register.is_some_and(|r| CLS_VK64.contains(r)) {
            return Self::mask(ctx, constraint, ty);
        }
        let bits = ctx.asm_bits(ty)?;
        if let Some(register) = constraint.register {
            let (location, part) = fixed(register, ty, bits)?;
            if is_vector(ty) && !ctx.policy.features.contains(FeatureVLX) {
                // Without VL, transfer the enclosing ZMM and keep the named view for the template.
                let (view, extract) =
                    if CLS_VR128X.contains(location) && !CLS_VR128.contains(location) {
                        (sub_xmm, VEXTRACTF32X4Zrri)
                    } else if CLS_VR256X.contains(location) && !CLS_VR256.contains(location) {
                        (sub_ymm, VEXTRACTF64X4Zrri)
                    } else {
                        return Self::new(Location::Register(location), part, ty, bits);
                    };
                return Ok(Self {
                    location: Location::Register(
                        CLS_VR512.outer_register(location).expect("enclosing ZMM"),
                    ),
                    part: Some(view),
                    ty: ty.clone(),
                    bits,
                    read: Some(VMOVAPSZrr),
                    write: Some(extract),
                });
            }
            return Self::new(Location::Register(location), part, ty, bits);
        }
        let class = register_class(constraint, ty, bits)?;
        let part = if GPR_CLASSES.contains(&class) {
            gpr_subregister(bits)
        } else {
            None
        };
        Self::new(Location::Class(class), part, ty, bits)
    }

    fn narrow_gpr(&self) -> Option<RegisterClass> {
        match self.location {
            Location::Class(class) if class != CLS_GR64 && GPR_CLASSES.contains(&class) => {
                Some(class)
            }
            _ => None,
        }
    }

    fn is_gpr(&self) -> bool {
        match self.location {
            Location::Register(register) => CLS_GR64.contains(register),
            Location::Class(class) => GPR_CLASSES.contains(&class),
        }
    }

    /// The constraint of an operand.
    fn operand(&self) -> Type {
        self.result(false)
    }

    /// The constraint of a result.
    fn result(&self, early_clobber: bool) -> Type {
        match self.location {
            Location::Register(register) => Type::Register(FixedRegister {
                register,
                subregister: self.part,
                early_clobber,
            }),
            Location::Class(class) => {
                let mut constraint = ClassConstraint::new(class);
                constraint.subregister = self.part;
                constraint.early_clobber = early_clobber;
                Type::Class(constraint)
            }
        }
    }
}

#[derive(Default)]
struct FoldableInputs {
    loads: std::collections::BTreeMap<usize, (OperationId, AddressMatch)>,
    retained: Vec<ValueId>,
}

type ColumnResult<T> = std::result::Result<T, ColumnError>;

fn check_tied_width(ctx: &Selector<'_>, binding: &RegisterBinding, ty: &LlvmType) -> Result<u32> {
    let bits = ctx.asm_bits(ty)?;
    if bits != binding.bits
        && (!binding.is_gpr()
            || !matches!(ty, LlvmType::Integer(_) | LlvmType::Pointer { .. })
            || binding.part == Some(sub_8bit_hi)
            || binding.bits > 64)
    {
        return Err("inline asm tied registers have different widths".into());
    }
    Ok(bits)
}

fn check_indirect(constraint: &Constraint) -> Result<()> {
    if constraint.codes == "^Yk" {
        return Err("inline asm indirect mask register constraint".into());
    }
    if constraint.register.is_some() {
        return Err("inline asm indirect named register constraint".into());
    }
    if !constraint.codes.is_empty() && !constraint.allows_memory() {
        return Err(format!("inline asm constraint *{}", constraint.codes));
    }

    Ok(())
}

/// Restricted integer constraints of X86TargetLowering. An integer too
/// wide for i64 cannot fit any of these ranges.
fn fits_immediate(code: char, number: Option<i64>) -> bool {
    match code {
        'I' => matches!(number, Some(0..=31)),
        'J' => matches!(number, Some(0..=63)),
        'K' => matches!(number, Some(-128..=127)),
        'L' => matches!(number, Some(255 | 65535 | 4294967295)),
        'M' => matches!(number, Some(0..=3)),
        'N' => matches!(number, Some(0..=255)),
        'O' => matches!(number, Some(0..=127)),
        'e' => matches!(number, Some(-2147483648..=2147483647)),
        'Z' => matches!(number, Some(0..=4294967295)),
        _ => true,
    }
}

impl Selector<'_> {
    /// A register input: a byte for a high-byte register is shifted there, an `i1` is zero-extended
    /// to the whole register, and a value of another register bank is moved bitwise, which the
    /// caller does once the operation exists (`deferred`, Python's `_register_input`).
    fn register_input(
        &self,
        binding: &RegisterBinding,
        argument: ValueId,
        deferred: &mut Vec<Deferred>,
    ) -> Input {
        deferred.push(match binding.read {
            Some(VMOVAPSZrr) => Deferred::ThroughZmm(
                argument,
                if binding.part == Some(sub_xmm) {
                    CLS_VR128
                } else {
                    CLS_VR256
                },
            ),
            Some(SHL32ri) => Deferred::HighByte(argument),
            read if binding.ty == LlvmType::Integer(1) => Deferred::Boolean(argument, read),
            Some(opcode) => Deferred::Move(opcode, argument),
            None => match binding.narrow_gpr() {
                Some(class) => Deferred::Constrained(argument, class),
                None => return self.input_of(argument),
            },
        });
        Input::Empty
    }

    /// An input in the register of the output `output`, resolved as `binding` (Python's
    /// `_tied_input`): its constraint, value and the part the template spells where that is not
    /// the constraint's. An input wider than the result `result` widens the register the result
    /// holds.
    fn tied_input(
        &self,
        argument: ValueId,
        ty: &LlvmType,
        output: &mut AsmOperand,
        binding: &RegisterBinding,
        result: &mut Type,
        deferred: &mut Vec<Deferred>,
    ) -> Result<(Type, Input, Option<SubRegIndex>)> {
        let bits = check_tied_width(self, binding, ty)?;
        let mut spelling = None;
        if bits > binding.bits {
            spelling = binding.part;
            output.spelling = spelling;
            match result {
                Type::Register(fixed) => fixed.subregister = gpr_subregister(bits),
                Type::Class(class) => class.subregister = gpr_subregister(bits),
                _ => {}
            }
        }
        let mut input_binding = if *ty == binding.ty {
            binding.clone()
        } else if matches!(binding.read, Some(KMOVWkr | KMOVDkr | KMOVQkr)) {
            RegisterBinding {
                ty: ty.clone(),
                ..binding.clone()
            }
        } else {
            RegisterBinding::new(binding.location, binding.part, ty, bits)?
        };
        if bits > binding.bits {
            input_binding.part = gpr_subregister(bits);
        }
        let input = if bits < binding.bits {
            let from_bits = if *ty == LlvmType::Integer(1) { 1 } else { bits };
            deferred.push(Deferred::Extended(
                argument,
                from_bits,
                binding.bits.max(32),
                input_binding.narrow_gpr(),
            ));
            Input::Empty
        } else {
            self.register_input(&input_binding, argument, deferred)
        };
        Ok((input_binding.operand(), input, spelling))
    }

    /// A byte shifted to or from the high-byte position of its register (Python's
    /// `_shift_high_byte`).
    fn shift_high_byte(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        value: ValueId,
    ) -> Result<ValueId> {
        let input = self.input_of(value);
        Ok(self
            .build(
                MachineBuilder::new(opcode, block)
                    .imm("src2", 8)
                    .reg("src1", input),
            )?
            .result("dst"))
    }

    /// A symbol or block label, with a constant addend where permitted: for a block label only
    /// with `allow_block_offset`.
    fn symbolic_immediate(
        &self,
        value: ValueId,
        bits: u32,
        allow_block_offset: bool,
    ) -> Option<AsmOperand> {
        let mut value = value;
        if bits == 64 && matchers::matches(self.cx, value, &[GenericOp::Ptrtoint]) {
            let op = matchers::defining_op(self.cx, value)?;
            let [input] = matchers::data_inputs(self.cx, op)[..] else {
                return None;
            };
            value = input;
        }
        let mut offset = 0i64;
        while matchers::matches(self.cx, value, &[GenericOp::PtrAdd]) {
            let op = matchers::defining_op(self.cx, value)?;
            let [base, addend] = matchers::data_inputs(self.cx, op)[..] else {
                return None;
            };
            let amount = i64::try_from(matchers::int_constant(self.cx, addend)?).ok()?;
            offset += amount;
            value = base;
        }
        let symbol = if let Some(name) = matchers::global_symbol(self.cx, value) {
            name.clone()
        } else {
            if offset != 0 && !allow_block_offset {
                return None;
            }
            let source = matchers::source(self.cx, value)?;
            let Some(DataValue::String(text)) = source.attributes.get("constant") else {
                return None;
            };
            text.to_text()
                .trim()
                .strip_prefix("ptr ")
                .filter(|t| t.starts_with("blockaddress("))?
                .into()
        };
        let mut entry = AsmOperand::new(AsmOperandKind::Symbol, offset, bits);
        entry.symbol = Some(symbol);
        Some(entry)
    }

    pub(super) fn select_inline_asm_state(&mut self, call: OperationId) -> Result<Selected> {
        Ok(self.select_inline_asm(call, false)?.0)
    }

    pub(super) fn select_inline_asm_value(&mut self, call: OperationId) -> Result<Selected> {
        match self.select_inline_asm(call, false)?.1 {
            Some(value) => Ok(Selected::Value(value)),
            None => Err("an inline asm without a value was asked for one".into()),
        }
    }

    fn element_type(&self, call: OperationId, position: usize) -> Option<LlvmType> {
        let view = matchers::call_view(self.cx, call)?;
        for attribute in view
            .argument_attributes
            .get(position)
            .map(Vec::as_slice)
            .unwrap_or(&[])
        {
            let DataValue::Constructor(_, fields) = attribute else {
                continue;
            };
            let field = |name: &str| fields.iter().find(|(k, _)| k == name).map(|(_, v)| v);
            if field("name") == Some(&DataValue::String("elementtype".into()))
                && let Some(DataValue::Type(Type::Llvm(text))) = field("argument")
            {
                return Some(LlvmType::from_mir_text(text));
            }
        }
        None
    }

    /// A display width only. Never use this fallback to prove disjointness.
    fn element_bits(&self, call: OperationId, position: usize) -> u32 {
        self.element_type(call, position)
            .and_then(|ty| self.asm_bits(&ty).ok())
            .unwrap_or(64)
    }

    fn output_types(
        &self,
        call: OperationId,
        constraints: &Constraints,
    ) -> ColumnResult<Vec<LlvmType>> {
        let direct_outputs = constraints
            .operands
            .iter()
            .filter(|c| c.output && !c.indirect)
            .count();
        let view = matchers::call_view(self.cx, call)
            .ok_or(ColumnError::Fatal("an inline asm without its record"))?;
        let Type::Llvm(text) = view.function_type else {
            return Err(ColumnError::Fatal(
                "an inline asm without its function type",
            ));
        };
        let LlvmType::Function {
            result: return_type,
            ..
        } = LlvmType::from_mir_text(text)
        else {
            return Err(ColumnError::Fatal(
                "an inline asm without its function type",
            ));
        };
        let output_types: Vec<LlvmType> = match direct_outputs {
            0 => Vec::new(),
            1 => vec![*return_type],
            count => match return_type.resolved().as_ref() {
                LlvmType::Struct { fields, .. } if fields.len() == count => fields.clone(),
                _ => {
                    return Err(ColumnError::Reject(
                        "inline asm outputs do not match its result type".into(),
                    ));
                }
            },
        };
        Ok(output_types)
    }

    fn asm_immediate(
        &self,
        c: &Constraint,
        argument: ValueId,
        ty: &LlvmType,
    ) -> ColumnResult<Option<AsmOperand>> {
        if c.symbolic {
            let symbol = self
                .symbolic_immediate(argument, self.asm_bits(ty)?, false)
                .ok_or_else(|| {
                    ColumnError::Reject(
                        "inline asm constraint ^Ws requires a symbol or block label".into(),
                    )
                })?;
            return Ok(Some(symbol));
        }
        if c.allows_immediate() {
            if let Some(value) = matchers::int_constant(self.cx, argument) {
                let bits = self.asm_bits(ty)?;
                let index = i64::try_from(value)
                    .map_err(|_| ColumnError::Fatal("an immediate that does not fit"))?;
                return Ok(Some(AsmOperand::new(
                    AsmOperandKind::Immediate,
                    index,
                    bits,
                )));
            }
            if c.codes.contains('i') {
                if matchers::is_null_pointer(self.cx, argument) {
                    return Ok(Some(AsmOperand::new(
                        AsmOperandKind::Immediate,
                        0,
                        self.asm_bits(ty)?,
                    )));
                }
                return Ok(self.symbolic_immediate(argument, self.asm_bits(ty)?, true));
            }
        }
        Ok(None)
    }

    fn asm_memory(
        &mut self,
        mut builder: MachineBuilder,
        operand_count: &mut i64,
        bits: u32,
        found: &AddressMatch,
    ) -> Result<(MachineBuilder, AsmOperand)> {
        let (address, frame) = self.address_input(found, false)?;
        let mut props = AddressProps::new(crate::x86::instructions::AddressKind::Plain);
        props.address = address.constant;
        props.scale = address.scale;
        props.segment = address.segment;
        for (input, number) in [
            (address.base, &mut props.base),
            (address.index, &mut props.index),
        ] {
            if let Some(input) = input {
                *operand_count += 1;
                *number = *operand_count as i32;
                builder = builder.extra_operand(Type::Class(ClassConstraint::new(CLS_GR64)), input);
            }
        }
        if let Some(frame) = frame {
            *operand_count += 1;
            builder = builder.extra_operand(Type::State, frame);
        }
        Ok((builder, AsmOperand::memory(bits, props)))
    }

    /// Reject barriers before the general load matcher can sink a read.
    fn asm_load(
        &mut self,
        call: OperationId,
        value: ValueId,
        template: &[u8],
        index: usize,
    ) -> Result<Option<(OperationId, AddressMatch)>> {
        let Some(load) = matchers::defining_op(self.cx, value) else {
            return Ok(None);
        };
        if self.cx.opcode(load) != GenericOp::Load.id()
            || self.cx.operation(load).block != self.cx.operation(call).block
        {
            return Ok(None);
        }
        let crate::mir::generic::GenericProps::Load(access) = matchers::generic(self.cx, load)
        else {
            unreachable!()
        };
        if !permits_memory(template, index)
            || self.load_fold_crosses_barrier(load, call)
            || (access.memory_bits.is_some()
                && access.memory_bits
                    != Some(i64::from(
                        self.asm_bits(&matchers::value_type(self.cx, value))?,
                    )))
        {
            return Ok(None);
        }
        self.match_load_address_operand(value, &super::fold::Fold::default())
    }

    /// Trial contractions leave the state chain alone. Indirect outputs
    /// can clobber any overlapping input before the template reads it.
    fn foldable_inputs(
        &mut self,
        call: OperationId,
        template: &[u8],
        constraints: &Constraints,
    ) -> ColumnResult<FoldableInputs> {
        use crate::isel::memory_disambiguate::{
            MemoryView, accesses_disjoint, memory_access_size, store_size,
        };
        let mut folded = FoldableInputs {
            retained: vec![self.state_input(call)],
            ..Default::default()
        };
        if constraints.memory_clobber {
            return Ok(folded);
        }
        fn view<'a>(this: &'a Selector<'_>) -> MemoryView<'a> {
            MemoryView {
                context: this.cx,
                function: this.source,
                data: this.data,
                layout: &this.layout,
                policy: this.policy.disambiguation,
            }
        }
        let mut outputs = vec![];
        let mut values = matchers::call_arguments(self.cx, call)
            .into_iter()
            .enumerate();
        for (index, c) in constraints.operands.iter().enumerate() {
            if c.label || (c.output && !c.indirect) {
                continue;
            }
            let (position, value) = values
                .next()
                .ok_or(ColumnError::Fatal("fewer arguments than inputs"))?;
            if c.output {
                let Some(size) = self
                    .element_type(call, position)
                    .and_then(|ty| store_size(&view(self), &ty))
                else {
                    folded.loads.clear();
                    return Ok(folded);
                };
                outputs.push((value, size));
                continue;
            }
            if c.indirect || !c.allows_memory() {
                continue;
            }
            let Some((load, address)) = self.asm_load(call, value, template, index)? else {
                continue;
            };
            if !outputs.is_empty() {
                let memory = view(self);
                let pointer =
                    matchers::operand_value(self.cx, self.cx.operation(load).operands()[0]);
                let Some(width) = memory_access_size(&memory, load) else {
                    continue;
                };
                if outputs.iter().any(|&(ptr, size)| {
                    !accesses_disjoint(&memory, pointer, width, ptr, size, None)
                }) {
                    continue;
                }
            }
            if let Some(retained) = self.contract_load_inputs(load, &folded.retained) {
                folded.retained = retained;
                folded.loads.insert(index, (load, address));
            }
        }
        Ok(folded)
    }

    /// Count direct inputs needing registers. Only the candidate's codes
    /// change here. No input is selected until the whole column wins.
    fn alternative_cost(
        &mut self,
        template: &[u8],
        call: OperationId,
        branch: bool,
        constraints: &mut Constraints,
    ) -> ColumnResult<usize> {
        use ColumnError::{Fatal, Reject};
        let folded = self.foldable_inputs(call, template, constraints)?;
        let mut outputs = self.output_types(call, constraints)?.into_iter();
        let mut arguments = matchers::call_arguments(self.cx, call).into_iter();
        let mut bindings = vec![None; constraints.operands.len()];
        let mut cost = 0;
        let mut early = RegisterUnits::EMPTY;
        for (index, c) in constraints.operands.iter_mut().enumerate() {
            if c.label {
                continue;
            }
            let ty = if c.indirect || !c.output {
                let value = arguments
                    .next()
                    .ok_or(Fatal("fewer arguments than inputs"))?;
                if c.indirect {
                    check_indirect(c)?;
                    continue;
                }
                let ty = matchers::value_type(self.cx, value);
                if let Some(tied) = c.tied {
                    if let Some(Some(binding)) = bindings.get(tied) {
                        check_tied_width(self, binding, &ty)?;
                    }
                    continue;
                }
                if c.allows_immediate()
                    && let Some(number) = matchers::int_constant(self.cx, value)
                {
                    let n = i64::try_from(number).ok();
                    c.codes.retain(|code| fits_immediate(code, n));
                    if c.codes.is_empty() {
                        return Err(Reject(format!("immediate {number} out of range")));
                    }
                }
                if self.asm_immediate(c, value, &ty)?.is_some() {
                    continue;
                }
                if folded.loads.contains_key(&index) {
                    continue;
                }
                cost += 1;
                if c.codes.contains('p') {
                    if !matches!(ty, LlvmType::Pointer { .. } | LlvmType::Integer(64)) {
                        return Err(Reject(
                            "inline asm address operand requires a pointer-sized value".into(),
                        ));
                    }
                    continue;
                }
                ty
            } else {
                let ty = outputs
                    .next()
                    .ok_or(Fatal("fewer output types than outputs"))?;
                if c.condition.is_some() {
                    if branch || !matches!(ty, LlvmType::Integer(_)) {
                        return Err(Reject(
                            "inline asm flag output requires an integer and fallthrough".into(),
                        ));
                    }
                    continue;
                }
                ty
            };
            if let Some(register) = c.register {
                check_named_register(&self.policy.features, register)?;
                if c.early_clobber {
                    early = early.union(&register.units());
                } else if !c.output && early.intersects(&register.units()) {
                    return Err(Reject(
                        "named early-clobber output overlaps an untied named input".into(),
                    ));
                }
            }
            let binding = RegisterBinding::resolve(self, c, &ty)?;
            if c.output {
                if branch && binding.write.is_some() {
                    return Err(Reject("asm goto output that needs code behind it".into()));
                }
                bindings[index] = Some(binding);
            }
        }
        Ok(cost)
    }

    /// The state after the assembly, and its result where it has one output; several are the
    /// parts of the call's struct. With `branch`, `INLINEASM_BR` for a `callbr`, whose edges its
    /// caller adds.
    fn select_inline_asm(
        &mut self,
        call: OperationId,
        branch: bool,
    ) -> Result<(Selected, Option<ValueId>)> {
        if let Some(&state) = self.state_map.get(&call) {
            let result = matchers::call_view(self.cx, call).and(
                self.cx
                    .operation(call)
                    .results()
                    .iter()
                    .copied()
                    .find(|&r| self.cx.value(r).ty != Type::State),
            );
            return Ok((state, result.and_then(|r| self.value_map.get(&r).copied())));
        }
        let record = matchers::asm_record(self.cx, call)
            .ok_or("an inline asm without its record")?
            .clone();
        if record.can_unwind {
            return Err("inline asm that may unwind".into());
        }
        let constraints = parse_constraints(
            crate::llvm_ir::keywords::decode_keyword(
                &record.constraints,
                "inline asm constraint string",
            )
            .map_err(|error| error.to_string())?,
            Some(&mut |cs| self.alternative_cost(&record.asm_string, call, branch, cs)),
        )?;
        let output_types = self.output_types(call, &constraints)?;
        let arguments = matchers::call_arguments(self.cx, call);
        let block = self.parent(call);
        let folded = self.foldable_inputs(call, &record.asm_string, &constraints)?;
        let state_input = match folded.retained.as_slice() {
            [state] => *state,
            retained => crate::mir::state::join_states(
                self.cx,
                self.cx.operation(call).block.unwrap(),
                retained,
                None,
            ),
        };

        // The operands and results after the state, as constraints, to build the operation.
        let opcode = if branch { INLINEASM_BR } else { INLINEASM };
        let mut builder = MachineBuilder::new(opcode, block)
            .state(Input::Later(state_input))
            .value(
                "template",
                PropValue::Template(record.asm_string.as_slice().into()),
            )
            .value("clobbers", PropValue::Clobbers(constraints.clobbers));
        let mut entries: Vec<AsmOperand> = Vec::new();
        let mut ties: Vec<(i64, i64)> = Vec::new();
        let mut result_types: Vec<Type> = Vec::new();
        // The binding of each result, none for a flag output.
        let mut bindings: Vec<Option<RegisterBinding>> = Vec::new();
        let mut operand_count = 0i64;
        // The operands in named registers.
        let mut fixed_inputs: Vec<(i64, Register)> = Vec::new();
        let mut outputs = output_types.iter();
        let mut inputs = arguments.iter().copied().enumerate();
        let mut deferred: Vec<Deferred> = Vec::new();
        let mut output_moves: Vec<(usize, Opcode)> = Vec::new();
        // The indirect destinations' edges follow the default one.
        let call_block = self.cx.operation(call).block.expect("a placed call");
        let mut labels = 1..if branch {
            self.cx.block(call_block).outgoing().len()
        } else {
            1
        };
        for (index, constraint) in constraints.operands.iter().enumerate() {
            if constraint.label {
                let edge_index = labels
                    .next()
                    .ok_or("inline asm label without a destination")?;
                entries.push(AsmOperand::new(AsmOperandKind::Label, edge_index as i64, 0));
                continue;
            }
            if let Some(register) = constraint.register {
                check_named_register(&self.policy.features, register)?;
            }
            if constraint.output && !constraint.indirect {
                let ty = outputs.next().ok_or("fewer output types than outputs")?;
                let index = result_types.len() as i64 + 1;
                let binding = if constraint.condition.is_none() {
                    let binding = RegisterBinding::resolve(self, constraint, ty)?;
                    result_types.push(binding.result(constraint.early_clobber));
                    entries.push(AsmOperand::register(AsmOperandKind::Result, index, None));
                    Some(binding)
                } else {
                    if !matches!(ty, LlvmType::Integer(_)) {
                        return Err("inline asm flag output requires an integer".into());
                    }
                    let bits = self.asm_bits(ty)?;
                    let mut result = ClassConstraint::new(CLS_GR64);
                    result.subregister = gpr_subregister(bits);
                    result_types.push(Type::Class(result));
                    let mut entry = AsmOperand::new(AsmOperandKind::FlagOutput, index, bits);
                    entry.condition = constraint.condition;
                    entries.push(entry);
                    None
                };
                let after = binding.as_ref().and_then(|b| b.write);
                if branch && (constraint.condition.is_some() || after.is_some()) {
                    return Err("asm goto output that needs code behind it".into());
                }
                if let Some(opcode) = after {
                    output_moves.push((bindings.len(), opcode));
                }
                bindings.push(binding);
                continue;
            }
            let (position, argument) = inputs.next().ok_or("fewer arguments than inputs")?;
            let ty = matchers::value_type(self.cx, argument);
            if constraint.indirect {
                check_indirect(constraint)?;
                let found = self.match_address(
                    argument,
                    64,
                    self.cx.value(argument).uses().len() == 1,
                    true,
                )?;
                let bits = self.element_bits(call, position);
                let (next, entry) = self.asm_memory(builder, &mut operand_count, bits, &found)?;
                builder = next;
                entries.push(entry);
                continue;
            }
            if let Some(tied) = constraint.tied {
                let output = entries
                    .get_mut(tied)
                    .ok_or("inline asm input tied to a later operand")?;
                match output.kind {
                    // The same memory, which holds the input's value, as LLVM has it.
                    AsmOperandKind::Memory => {
                        let memory = output.clone();
                        entries.push(memory);
                    }
                    AsmOperandKind::Result => {
                        operand_count += 1;
                        let index = output.index;
                        let result = index as usize - 1;
                        let (operand_type, input, spelling) = self.tied_input(
                            argument,
                            &ty,
                            output,
                            bindings[result].as_ref().expect("a result's binding"),
                            &mut result_types[result],
                            &mut deferred,
                        )?;
                        match &result_types[result] {
                            Type::Register(fixed) => {
                                if fixed.early_clobber {
                                    if ties.iter().any(|&(_, result)| result == index) {
                                        return Err(
                                            "multiple inputs tied to a named early-clobber \
                                                    output"
                                                .into(),
                                        );
                                    }
                                    ties.push((operand_count, index));
                                }
                                fixed_inputs.push((operand_count, fixed.register));
                            }
                            _ => ties.push((operand_count, index)),
                        }
                        builder = builder.extra_operand(operand_type, input);
                        entries.push(AsmOperand::register(
                            AsmOperandKind::Operand,
                            operand_count,
                            spelling,
                        ));
                    }
                    _ => return Err("inline asm input tied to a non-register output".into()),
                }
                continue;
            }
            if let Some(operand) = self.asm_immediate(constraint, argument, &ty)? {
                entries.push(operand);
                continue;
            }
            if let Some((_, found)) = folded.loads.get(&index) {
                let (next, entry) =
                    self.asm_memory(builder, &mut operand_count, self.asm_bits(&ty)?, found)?;
                builder = next;
                entries.push(entry);
                continue;
            }
            if constraint.codes.contains('p') {
                if !matches!(ty, LlvmType::Pointer { .. } | LlvmType::Integer(64)) {
                    return Err("inline asm address operand requires a pointer-sized value".into());
                }
                operand_count += 1;
                builder = builder.extra_operand(
                    Type::Class(ClassConstraint::new(CLS_GR64)),
                    self.input_of(argument),
                );
                entries.push(AsmOperand::new(AsmOperandKind::Address, operand_count, 64));
                continue;
            }
            if constraint.register.is_none()
                && !(constraint.allows_register()
                    || constraint.allows_vector()
                    || constraint.codes == "^Yk")
            {
                // A memory operand of a value, which would need a slot to hold it.
                return Err(format!("inline asm constraint '{}'", constraint.codes));
            }
            let binding = RegisterBinding::resolve(self, constraint, &ty)?;
            operand_count += 1;
            let input = self.register_input(&binding, argument, &mut deferred);
            if let Location::Register(register) = binding.location {
                fixed_inputs.push((operand_count, register));
            }
            let operand = binding.operand();
            let mut entry = AsmOperand::new(AsmOperandKind::Operand, operand_count, binding.bits);
            entry.memory_allowed = (constraint.allows_memory() || constraint.memory_alternative)
                && permits_reload(
                    Some(&operand),
                    false,
                    binding.bits,
                    &record.asm_string,
                    index,
                );
            builder = builder.extra_operand(operand, input);
            entries.push(entry);
        }
        if labels.next().is_some() {
            return Err("asm goto destination without a label constraint".into());
        }
        for (index, ty) in result_types.iter().enumerate() {
            let Type::Register(output) = ty else { continue };
            if !output.early_clobber {
                continue;
            }
            let tied = ties
                .iter()
                .find(|&&(_, result)| result == index as i64 + 1)
                .map(|&(operand, _)| operand);
            if fixed_inputs.iter().any(|&(operand, register)| {
                Some(operand) != tied && register.units().intersects(&output.register.units())
            }) {
                return Err("named early-clobber output overlaps an untied named input".into());
            }
        }
        // A wider input tied to a result has widened it.
        for (index, ty) in result_types.into_iter().enumerate() {
            builder = builder.extra_result(&format!("asm{}", index + 1), ty);
        }
        builder = builder.value(
            "asm",
            PropValue::Asm(AsmOperands {
                entries,
                ties,
                intel_dialect: record.intel_dialect,
            }),
        );
        let built = self.build(builder)?;
        let mut results: Vec<ValueId> = self.cx.operation(built.op).results()[1..].to_vec();
        // Python moves an output out of its register as it adds the result.
        for (index, opcode) in output_moves {
            results[index] = if matches!(opcode, VEXTRACTF32X4Zrri | VEXTRACTF64X4Zrri) {
                let low = if opcode == VEXTRACTF32X4Zrri {
                    CLS_VR128
                } else {
                    CLS_VR256
                };
                self.build(
                    MachineBuilder::new(opcode, block)
                        .imm("idx", 0)
                        .reg("src1", results[index])
                        .constraint("dst", Type::Class(ClassConstraint::new(low))),
                )?
                .result("dst")
            } else if opcode == SHR32ri {
                self.shift_high_byte(block, opcode, results[index])?
            } else {
                self.register_move(block, opcode, results[index])?
            };
        }
        // Python extends, shifts or moves an input as it adds the operand, after making the
        // operation.
        for (&operand, input) in built.empty.iter().zip(deferred) {
            let value = match input {
                Deferred::Boolean(argument, opcode) => {
                    let extended = self.zero_extended_to(block, argument, 1, 64)?;
                    match opcode {
                        Some(opcode) => self.register_move(block, opcode, extended)?,
                        None => extended,
                    }
                }
                Deferred::ThroughZmm(argument, low) => {
                    let mut source = ClassConstraint::new(low);
                    source.outer = Some(CLS_VR512);
                    self.build(
                        MachineBuilder::new(VMOVAPSZrr, block)
                            .reg("src", self.input_of(argument))
                            .constraint("src", Type::Class(source)),
                    )?
                    .result("dst")
                }
                Deferred::Move(opcode, argument) => self.register_move(block, opcode, argument)?,
                Deferred::HighByte(argument) => self.shift_high_byte(block, SHL32ri, argument)?,
                Deferred::Constrained(argument, class) => {
                    self.constrained_register(block, self.input_of(argument), class)?
                }
                Deferred::Extended(argument, from_bits, to_bits, class) => {
                    let value = self.extended(block, argument, from_bits, to_bits, false)?;
                    // Already selected. Only a fixed result outside the class needs a copy.
                    if let Some(class) = class
                        && let Type::Register(fixed) = &self.cx.value(value).ty
                        && !class.contains(fixed.register)
                    {
                        self.constrained_register(block, Input::Now(value), class)?
                    } else {
                        value
                    }
                }
            };
            self.cx.set_operand(operand, Some(value));
        }

        let state = Selected::Value(built.state().expect("an inline asm's state"));
        for (load, _) in folded.loads.into_values() {
            self.map_state(load, state);
        }
        self.map_state(call, state);
        if results.len() > 1 {
            let source = matchers::result_value(self.cx, call);
            self.aggregate_parts.insert(source, results);
            return Ok((state, None));
        }
        if let Some(&result) = results.first() {
            let source = matchers::result_value(self.cx, call);
            self.map_value(source, result);
            return Ok((state, Some(result)));
        }
        Ok((state, None))
    }

    /// A `callbr`: `INLINEASM_BR` with an edge to each destination, in the call's order, all of
    /// them passed the state behind the template.
    pub(super) fn select_asm_goto(&mut self, call: OperationId) -> Result<Selected> {
        if let Some(&known) = self.state_map.get(&call) {
            return Ok(known);
        }
        let (state, _result) = self.select_inline_asm(call, true)?;
        let Selected::Value(state_value) = state else {
            return Err("an asm goto makes a state".into());
        };
        let source_block = self.cx.operation(call).block.expect("a placed call");
        let block = self.parent(call);
        for edge in self.cx.block(source_block).outgoing().to_vec() {
            let dest = self.cx.edge(edge).dest;
            let values = self.edge_values(source_block, dest)?;
            self.jump_target_with(source_block, dest, None, state_value, &values)?;
        }
        crate::mir::copy_successor_probabilities(self.cx, source_block, block);
        let terminator = self
            .cx
            .block(block)
            .terminator()
            .ok_or("an asm goto without its terminator")?;
        self.asm_gotos.push(terminator);
        Ok(state)
    }

    pub(super) fn asm_goto_value(&mut self, call: OperationId) -> Result<Selected> {
        self.select_asm_goto(call)?;
        let result = matchers::result_value(self.cx, call);
        let value = *self
            .value_map
            .get(&result)
            .ok_or("an asm goto made no value")?;
        Ok(Selected::Value(value))
    }

    /// Hand the results of each `INLINEASM_BR` to its successors.
    ///
    /// A successor the terminator alone enters takes each result as an argument, and the reads
    /// past the terminator's own edges read those, through arguments where paths from several
    /// successors meet. The results then live on the edges only: nothing has to store or copy
    /// them in a block of one destination for the others.
    pub(super) fn pass_asm_goto_results(&mut self) {
        for operation in std::mem::take(&mut self.asm_gotos) {
            let results: Vec<ValueId> = self
                .cx
                .operation(operation)
                .results()
                .iter()
                .copied()
                .filter(|&r| matches!(self.cx.value(r).ty, Type::Register(_) | Type::Class(_)))
                .collect();
            if !results.is_empty() {
                let block = self
                    .cx
                    .operation(operation)
                    .block
                    .expect("a placed asm goto");
                crate::isel::inline_asm::pass_results(self.cx, block, &results);
            }
        }
    }
}
