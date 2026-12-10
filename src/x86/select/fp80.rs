//! Extended-precision (x87) values (Python `_isel_fp80.py`, `x86/fp80.py`, `fp80_expression.py`).
//!
//! SSA values keep their 80 significant bits in XMM registers. Arithmetic, comparisons and
//! conversions are pseudo instructions that expand to balanced x87 sequences over private scratch
//! memory in the frame; whole expressions fuse into one `X87_EXPR` pseudo.

use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::generic::Predicate;
use crate::mir::{GenericOp, GenericProps, LlvmType, Type};
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::features::FeatureSSE3;
use crate::x86::instructions::*;

/// The comparison pseudo of a predicate, if there is one.
fn compare_opcode(predicate: Predicate) -> Option<Opcode> {
    Some(match predicate {
        Predicate::Oeq => X87_CMP80_OEQ,
        Predicate::Une => X87_CMP80_UNE,
        Predicate::Ueq => X87_CMP80_UEQ,
        Predicate::One => X87_CMP80_ONE,
        Predicate::Ogt => X87_CMP80_OGT,
        Predicate::Olt => X87_CMP80_OLT,
        Predicate::Oge => X87_CMP80_OGE,
        Predicate::Ole => X87_CMP80_OLE,
        Predicate::Ult => X87_CMP80_ULT,
        Predicate::Ugt => X87_CMP80_UGT,
        Predicate::Ule => X87_CMP80_ULE,
        Predicate::Uge => X87_CMP80_UGE,
        Predicate::Ord => X87_CMP80_ORD,
        Predicate::Uno => X87_CMP80_UNO,
        _ => return None,
    })
}

fn binary_opcode(op: GenericOp) -> Option<Opcode> {
    Some(match op {
        GenericOp::Fadd => X87_FADD80,
        GenericOp::Fsub => X87_FSUB80,
        GenericOp::Fmul => X87_FMUL80,
        GenericOp::Fdiv => X87_FDIV80,
        _ => return None,
    })
}

/// A fused expression under construction: its register inputs, the postfix program, and the
/// bounds that keep it balanced and small.
struct Expression {
    anchor: OperationId,
    inputs: Vec<(ValueId, String)>,
    program: Vec<String>,
    operations: u32,
    depth: u32,
    budget: i32,
}

fn expression_input(expression: &mut Expression, value: ValueId, kind: &str) -> bool {
    let mut index = 1;
    let mut known = false;
    for (source, source_kind) in &expression.inputs {
        if *source == value && source_kind == kind {
            known = true;
            break;
        }
        index += 1;
    }
    if !known {
        if expression.inputs.len() == 8 {
            return false;
        }
        expression.inputs.push((value, kind.to_string()));
    }
    expression.program.push(format!("{kind}:{index}"));
    expression.depth += 1;
    expression.depth <= 8
}

/// The 80-bit pattern of a floating-point literal as LLVM's hexadecimal syntax writes it
/// (`0x1.8p+1`, `-nan(0x7b)`, `inf`), in the low 80 bits.
pub fn x87_bits(text: &str) -> Result<u128> {
    let text = text.trim();
    let (negative, body) = match text.strip_prefix('-') {
        Some(rest) => (true, rest),
        None => (false, text),
    };
    let sign = u128::from(negative) << 79;
    let special = |mantissa: u128| sign | (0x7fffu128 << 64) | mantissa;
    if body == "inf" {
        return Ok(special(1 << 63));
    }
    if let Some(rest) = body
        .strip_prefix("nan")
        .or_else(|| body.strip_prefix("snan"))
    {
        let signaling = body.starts_with("snan");
        let payload = match rest.strip_prefix("(0x").and_then(|r| r.strip_suffix(')')) {
            Some(hex) => u128::from_str_radix(hex, 16).map_err(|_| "a malformed NaN payload")?,
            None => 0,
        };
        let quiet = if signaling { 0 } else { 1u128 << 62 };
        return Ok(special((1 << 63) | quiet | payload));
    }
    let hex = body
        .strip_prefix("0x")
        .ok_or_else(|| format!("an fp80 constant {text} that is not hexadecimal"))?;
    let (mantissa_text, exponent_text) = hex
        .split_once(['p', 'P'])
        .ok_or("a hexadecimal float without exponent")?;
    let exponent: i64 = exponent_text
        .trim_start_matches('+')
        .parse()
        .map_err(|_| "a malformed exponent")?;
    let (whole, fraction) = mantissa_text.split_once('.').unwrap_or((mantissa_text, ""));
    let digits = format!("{whole}{fraction}");
    let mantissa = u128::from_str_radix(if digits.is_empty() { "0" } else { &digits }, 16)
        .map_err(|_| "a malformed mantissa")?;
    if mantissa == 0 {
        return Ok(sign);
    }
    let length = 128 - mantissa.leading_zeros();
    let unbiased = exponent + i64::from(length) - 1 - 4 * fraction.len() as i64;
    // The significand with its explicit integer bit, in 64 bits.
    let significand = if length > 64 {
        if mantissa.trailing_zeros() < length - 64 {
            return Err("an fp80 constant with more than 64 significant bits".into());
        }
        mantissa >> (length - 64)
    } else {
        mantissa << (64 - length)
    };
    let biased = unbiased + 16383;
    if (1..0x7fff).contains(&biased) {
        return Ok(sign | (u128::from(biased as u64) << 64) | significand);
    }
    if biased <= 0 && biased > -64 {
        let shift = (1 - biased) as u32;
        if significand.trailing_zeros() >= shift {
            return Ok(sign | (significand >> shift));
        }
    }
    Err("an fp80 constant outside the normal range".into())
}

impl Selector<'_> {
    /// The frame slot of the private scratch memory of the pseudo instructions.
    fn fp80_scratch_slot(&mut self) -> usize {
        if let Some(slot) = self.fp80_scratch {
            return slot;
        }
        let slot = self.argument_slot(None, None);
        self.slots[slot].base_name = "fp80.scratch".into();
        self.slots[slot].size = 48;
        self.slots[slot].alignment = 16;
        self.slots[slot].does_not_escape = true;
        self.fp80_scratch = Some(slot);
        slot
    }

    /// Add the scratch addresses `a`, `b`, `cw` and `trunc_cw` of a pseudo to `builder`; `late`
    /// puts their operands after the extra operands.
    pub(super) fn with_scratch(
        &mut self,
        mut builder: MachineBuilder,
        late: bool,
    ) -> MachineBuilder {
        let slot = self.fp80_scratch_slot();
        let frame = self.frame_setup();
        for (name, offset) in [("a", 0), ("b", 16), ("cw", 32), ("trunc_cw", 34)] {
            let address = Address::constant(self.stack_address(slot, offset));
            builder = if late {
                builder.late_address(name, address)
            } else {
                builder.address(name, address)
            };
        }
        builder.frame_state(frame)
    }

    /// A pseudo of one or two XMM (or integer) sources.
    fn fp80_pseudo(
        &mut self,
        anchor: OperationId,
        opcode: Opcode,
        operands: &[ValueId],
    ) -> Result<ValueId> {
        let block = self.parent(anchor);
        let frame = self.frame_setup();
        let mut builder = MachineBuilder::new(opcode, block)
            .state(Input::Now(frame))
            .reg("src1", self.input_of(operands[0]));
        if let Some(&second) = operands.get(1) {
            builder = builder.reg("src2", self.input_of(second));
        }
        let builder = self.with_scratch(builder, false);
        Ok(self.build(builder)?.result("dst"))
    }

    fn append_expression(&self, expression: &mut Expression, value: ValueId) -> bool {
        let anchor = expression.anchor;
        let owner = match self.cx.value(value).owner {
            crate::ir::ValueProducer::Operation(owner) => Some(owner),
            _ => None,
        };
        let covered = owner.is_some_and(|owner| {
            self.cx.operation(owner).block == self.cx.operation(anchor).block
                && expression.budget > 0
                && (owner == anchor
                    || ((matchers::data_uses(self.cx, value).len() == 1
                        || self.cx.opcode(owner) == GenericOp::Fpext.id())
                        && !self.value_map.contains_key(&value)
                        && self.standing.get(&owner).copied().flatten()
                            == self.standing.get(&anchor).copied().flatten()))
        });
        if let (true, Some(owner)) = (covered, owner) {
            expression.budget -= 1;
            let op = GenericOp::from_id(self.cx.opcode(owner));
            if let Some(op) = op.filter(|&op| binary_opcode(op).is_some()) {
                let inputs = matchers::data_inputs(self.cx, owner);
                if !self.append_expression(expression, inputs[1])
                    || !self.append_expression(expression, inputs[0])
                {
                    return false;
                }
                expression.program.push(
                    match op {
                        GenericOp::Fadd => "add",
                        GenericOp::Fsub => "sub",
                        GenericOp::Fmul => "mul",
                        _ => "div",
                    }
                    .to_string(),
                );
                expression.depth -= 1;
                expression.operations += 1;
                return true;
            }
            if matches!(op, Some(GenericOp::Fneg | GenericOp::Freeze)) {
                let source =
                    matchers::operand_value(self.cx, self.cx.operation(owner).operands()[0]);
                if !self.append_expression(expression, source) {
                    return false;
                }
                if op == Some(GenericOp::Fneg) {
                    expression.program.push("neg".to_string());
                    expression.operations += 1;
                }
                return true;
            }
            let source = self
                .cx
                .operation(owner)
                .operands()
                .first()
                .map(|&o| matchers::operand_value(self.cx, o));
            if let Some(source) = source {
                let source_type = matchers::value_type(self.cx, source);
                if op == Some(GenericOp::Fpext)
                    && matches!(source_type, LlvmType::Float | LlvmType::Double)
                {
                    let kind = if source_type == LlvmType::Float {
                        "f32"
                    } else {
                        "f64"
                    };
                    expression.operations += 1;
                    return expression_input(expression, source, kind);
                }
                if op == Some(GenericOp::Uitofp) && source_type == LlvmType::Integer(64) {
                    expression.operations += 1;
                    return expression_input(expression, source, "u64");
                }
                if op == Some(GenericOp::Sitofp)
                    && matches!(source_type, LlvmType::Integer(32 | 64))
                {
                    expression.operations += 1;
                    let LlvmType::Integer(bits) = source_type else {
                        unreachable!()
                    };
                    return expression_input(expression, source, &format!("s{bits}"));
                }
            }
        }
        expression_input(expression, value, "f80")
    }

    /// A fused expression of several operations in one pseudo, if the operation heads one.
    fn select_fp80_expression(&mut self, operation: OperationId) -> Result<Option<ValueId>> {
        let Some(op) = GenericOp::from_id(self.cx.opcode(operation)) else {
            return Ok(None);
        };
        let result = matchers::result_value(self.cx, operation);
        let result_type = matchers::value_type(self.cx, result);
        let first_type = || {
            self.cx
                .operation(operation)
                .operands()
                .first()
                .map(|&o| matchers::value_type(self.cx, matchers::operand_value(self.cx, o)))
        };
        if result_type == LlvmType::X86Fp80 {
            if binary_opcode(op).is_none() && op != GenericOp::Fneg {
                return Ok(None);
            }
        } else if !matches!(op, GenericOp::Fptrunc | GenericOp::Fptosi | GenericOp::Fcmp)
            || first_type() != Some(LlvmType::X86Fp80)
        {
            return Ok(None);
        }
        let mut expression = Expression {
            anchor: operation,
            inputs: Vec::new(),
            program: Vec::new(),
            operations: 0,
            depth: 0,
            budget: 24,
        };
        let mut kind = "80";
        if result_type == LlvmType::X86Fp80
            && (binary_opcode(op).is_some() || op == GenericOp::Fneg)
        {
            if !self.append_expression(&mut expression, result) {
                return Ok(None);
            }
            expression.program.push("out80".to_string());
        } else if matches!(op, GenericOp::Fptrunc | GenericOp::Fptosi)
            && first_type() == Some(LlvmType::X86Fp80)
        {
            let source = matchers::data_inputs(self.cx, operation)[0];
            if !self.append_expression(&mut expression, source) {
                return Ok(None);
            }
            expression.operations += 1;
            match (op, &result_type) {
                (GenericOp::Fptrunc, LlvmType::Float | LlvmType::Double) => {
                    expression.program.push(
                        if result_type == LlvmType::Float {
                            "outf32"
                        } else {
                            "outf64"
                        }
                        .to_string(),
                    )
                }
                (GenericOp::Fptosi, LlvmType::Integer(bits)) => {
                    kind = if *bits <= 32 { "32" } else { "64" };
                    let truncate = if self.policy.features.contains(FeatureSSE3) {
                        "t"
                    } else {
                        ""
                    };
                    expression.program.push(format!("outi{kind}{truncate}"));
                }
                _ => return Ok(None),
            }
        } else if op == GenericOp::Fcmp
            && first_type() == Some(LlvmType::X86Fp80)
            && let GenericProps::Compare(props) = matchers::generic(self.cx, operation).clone()
            && compare_opcode(props.pred).is_some()
        {
            let inputs = matchers::data_inputs(self.cx, operation);
            let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
            if super::fcmp::swapped(props.pred) {
                std::mem::swap(&mut lhs, &mut rhs);
            }
            if !self.append_expression(&mut expression, rhs)
                || !self.append_expression(&mut expression, lhs)
            {
                return Ok(None);
            }
            expression.operations += 1;
            expression.program.push(format!(
                "cmp.{}",
                format!("{:?}", props.pred).to_uppercase()
            ));
            kind = "32";
        } else {
            return Ok(None);
        }
        if expression.operations < 2 {
            return Ok(None);
        }
        let opcode = match kind {
            "80" => X87_EXPR80,
            "32" => X87_EXPR32,
            _ => X87_EXPR64,
        };
        let block = self.parent(operation);
        let frame = self.frame_setup();
        let mut builder = MachineBuilder::new(opcode, block)
            .state(Input::Now(frame))
            .value(
                "program",
                crate::x86::operands::PropValue::Template(expression.program.join(" ").into()),
            );
        for (value, source_kind) in &expression.inputs {
            let class = match source_kind.as_str() {
                "s32" => crate::x86::registers::CLS_GR32,
                "s64" | "u64" => crate::x86::registers::CLS_GR64,
                _ => crate::x86::registers::CLS_VR128,
            };
            builder = builder.extra_operand(
                crate::x86::builder::operand_constraint(
                    crate::x86::instructions::Constraint::Class(class),
                ),
                self.input_of(*value),
            );
        }
        let builder = self.with_scratch(builder, true);
        Ok(Some(self.build(builder)?.result("dst")))
    }

    /// The values of the operations on extended precision that need no ABI: arithmetic through
    /// the pseudos, comparisons and conversions; none for an operation not on extended precision.
    pub(super) fn select_fp80_value(
        &mut self,
        operation: OperationId,
        op: GenericOp,
    ) -> Result<Option<Selected>> {
        if let Some(expression) = self.select_fp80_expression(operation)? {
            return Ok(Some(Selected::Value(expression)));
        }
        let result = matchers::result_value(self.cx, operation);
        let result_type = matchers::value_type(self.cx, result);
        let inputs = matchers::data_inputs(self.cx, operation);
        let first_type = inputs.first().map(|&i| matchers::value_type(self.cx, i));
        if op == GenericOp::Fcmp && first_type == Some(LlvmType::X86Fp80) {
            let GenericProps::Compare(props) = matchers::generic(self.cx, operation).clone() else {
                return Err("a comparison without its record".into());
            };
            if matches!(props.pred, Predicate::FcmpFalse | Predicate::FcmpTrue) {
                let value = self.int_constant(
                    &num_bigint::BigInt::from(u32::from(props.pred == Predicate::FcmpTrue)),
                    32,
                )?;
                return Ok(Some(Selected::Value(value)));
            }
            let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
            if super::fcmp::swapped(props.pred) {
                std::mem::swap(&mut lhs, &mut rhs);
            }
            let opcode =
                compare_opcode(props.pred).ok_or("a comparison the x87 pseudos do not have")?;
            return Ok(Some(Selected::Value(self.fp80_pseudo(
                operation,
                opcode,
                &[lhs, rhs],
            )?)));
        }
        if result_type == LlvmType::X86Fp80 {
            if matchers::is_undef_or_poison(self.cx, result) {
                return Ok(Some(Selected::Value(self.bits128(0)?)));
            }
            if op == GenericOp::Freeze {
                return Ok(Some(Selected::Forward(inputs[0])));
            }
            if let Some(opcode) = binary_opcode(op) {
                return Ok(Some(Selected::Value(
                    self.fp80_pseudo(operation, opcode, &inputs)?,
                )));
            }
            if op == GenericOp::Fpext
                && matches!(first_type, Some(LlvmType::Float | LlvmType::Double))
            {
                let opcode = if first_type == Some(LlvmType::Float) {
                    X87_EXT3280
                } else {
                    X87_EXT6480
                };
                return Ok(Some(Selected::Value(
                    self.fp80_pseudo(operation, opcode, &inputs)?,
                )));
            }
            if matches!(op, GenericOp::Sitofp | GenericOp::Uitofp)
                && let Some(LlvmType::Integer(bits)) = first_type
                && (1..=64).contains(&bits)
            {
                let unsigned = op == GenericOp::Uitofp;
                let mut operand = inputs[0];
                let carrier = if bits < 32 { 32 } else { 64 };
                let block = self.parent(operation);
                if bits != 32 && bits < carrier {
                    operand = self.extended(block, operand, bits, carrier, !unsigned)?;
                } else if unsigned && bits == 32 {
                    operand = self.register_move(block, MOV32rr, operand)?;
                }
                let opcode = if unsigned && bits == 64 {
                    X87_UI64TO80
                } else if bits > 32 || (unsigned && bits == 32) {
                    X87_SI64TO80
                } else {
                    X87_SI32TO80
                };
                return Ok(Some(Selected::Value(self.fp80_pseudo(
                    operation,
                    opcode,
                    &[operand],
                )?)));
            }
            if op == GenericOp::Fneg {
                let block = self.parent(operation);
                let sign = self.bits128(1 << 79)?;
                return Ok(Some(Selected::Value(
                    self.vector_binary(block, XORPSrr, inputs[0], sign)?,
                )));
            }
            if op == GenericOp::Select {
                let block = self.parent(operation);
                let (code, flags) = self.condition(inputs[0], block)?;
                let bit = self.setcc(block, flags, code)?;
                let negation =
                    self.build(MachineBuilder::new(NEG32r, block).reg("src1", Input::Now(bit)))?;
                let mask = negation.result("dst");
                let mask = self.register_move(block, MOVDI2PDIrr, mask)?;
                let mask = self.vector_unary(block, PSHUFDri, "src1", mask, Some(0))?;
                let yes = self.vector_binary(block, ANDPSrr, mask, inputs[1])?;
                let no = self.vector_binary(block, ANDNPSrr, mask, inputs[2])?;
                return Ok(Some(Selected::Value(
                    self.vector_binary(block, ORPSrr, yes, no)?,
                )));
            }
            return Err(format!(
                "Unsupported internal fp80 operation: g.{}",
                op.spelling()
            ));
        }
        if matches!(
            op,
            GenericOp::Fptrunc | GenericOp::Fptosi | GenericOp::Fptoui
        ) && first_type == Some(LlvmType::X86Fp80)
        {
            if op == GenericOp::Fptrunc && matches!(result_type, LlvmType::Float | LlvmType::Double)
            {
                let opcode = if result_type == LlvmType::Float {
                    X87_TRUNC8032
                } else {
                    X87_TRUNC8064
                };
                return Ok(Some(Selected::Value(
                    self.fp80_pseudo(operation, opcode, &inputs)?,
                )));
            }
            if let LlvmType::Integer(bits) = result_type
                && (1..=64).contains(&bits)
            {
                let truncate = self.policy.features.contains(FeatureSSE3);
                let unsigned = op == GenericOp::Fptoui;
                let opcode = if unsigned && bits == 64 {
                    if truncate {
                        X87_80TOUI64_TRUNCATE
                    } else {
                        X87_80TOUI64
                    }
                } else {
                    let wide = bits > 32 || (unsigned && bits == 32);
                    match (wide, truncate) {
                        (true, true) => X87_80TOSI64_TRUNCATE,
                        (true, false) => X87_80TOSI64,
                        (false, true) => X87_80TOSI32_TRUNCATE,
                        (false, false) => X87_80TOSI32,
                    }
                };
                return Ok(Some(Selected::Value(
                    self.fp80_pseudo(operation, opcode, &inputs)?,
                )));
            }
            return Err("Unsupported fp80 conversion".into());
        }
        Ok(None)
    }

    /// Pure extended-precision intrinsics that do not need the external ABI.
    pub(super) fn fp80_intrinsic(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<Option<ValueId>> {
        if !matches!(
            name,
            "llvm.fabs.f80" | "llvm.copysign.f80" | "llvm.sqrt.f80"
        ) {
            return Ok(None);
        }
        let arguments = matchers::call_arguments(self.cx, call);
        let count = if name == "llvm.copysign.f80" { 2 } else { 1 };
        let view = matchers::call_view(self.cx, call).ok_or("a call without its record")?;
        let Type::Llvm(text) = view.function_type else {
            return Err("a call without its function type".into());
        };
        let LlvmType::Function {
            result, variadic, ..
        } = LlvmType::from_mir_text(text)
        else {
            return Err("a call without its function type".into());
        };
        if *result != LlvmType::X86Fp80
            || arguments.len() != count
            || arguments
                .iter()
                .any(|&a| matchers::value_type(self.cx, a) != LlvmType::X86Fp80)
            || variadic
        {
            return Err(format!("Invalid extended-precision intrinsic {name}"));
        }
        if name == "llvm.sqrt.f80" {
            return Ok(Some(self.fp80_pseudo(call, X87_SQRT80, &arguments)?));
        }
        let block = self.parent(call);
        let mask = self.bits128(u128::MAX ^ (1 << 79))?;
        let magnitude = self.vector_binary(block, ANDPSrr, arguments[0], mask)?;
        if name == "llvm.fabs.f80" {
            return Ok(Some(magnitude));
        }
        let sign_bit = self.bits128(1 << 79)?;
        let sign = self.vector_binary(block, ANDPSrr, arguments[1], sign_bit)?;
        Ok(Some(self.vector_binary(block, ORPSrr, magnitude, sign)?))
    }

    /// A load of extended precision.
    pub(super) fn select_fp80_load(
        &mut self,
        load: OperationId,
        found: &super::address::AddressMatch,
    ) -> Result<(ValueId, ValueId)> {
        let block = self.parent(load);
        let state = self.state_input(load);
        let builder = MachineBuilder::new(X87_LOAD80, block).state(Input::Later(state));
        let builder = self.with_address(builder, "mem", found, false)?;
        let builder = self.with_scratch(builder, false);
        let built = self.build(builder)?;
        let (new_state, value) = (built.state().expect("a load's state"), built.result("dst"));
        let result = self
            .cx
            .operation(load)
            .results()
            .iter()
            .copied()
            .find(|&r| self.cx.value(r).ty != Type::State)
            .expect("a loaded value");
        self.map_state(load, Selected::Value(new_state));
        self.map_value(result, value);
        Ok((new_state, value))
    }

    /// A store of extended precision.
    pub(super) fn select_fp80_store(
        &mut self,
        store: OperationId,
        stored: ValueId,
        found: &super::address::AddressMatch,
    ) -> Result<Selected> {
        let block = self.parent(store);
        let state = self.state_input(store);
        let builder = MachineBuilder::new(X87_STORE80, block)
            .state(Input::Later(state))
            .reg("src1", self.input_of(stored));
        let builder = self.with_address(builder, "mem", found, false)?;
        let builder = self.with_scratch(builder, false);
        let built = self.build(builder)?;
        Ok(Selected::Value(built.state().expect("a store's state")))
    }

    /// Move values between XMM registers and the x87 stack at an ABI boundary: the values in
    /// `registers` ST0 and ST1 are converted, the others stay. The state after the pseudo, and
    /// the values.
    pub(super) fn bridge_abi(
        &mut self,
        block: crate::ir::BlockId,
        state: ValueId,
        values: &[ValueId],
        types: &[LlvmType],
        registers: &[String],
        returning: bool,
    ) -> Result<(ValueId, Vec<ValueId>)> {
        let positions: Vec<usize> = registers
            .iter()
            .enumerate()
            .filter(|(_, r)| matches!(r.as_str(), "st0" | "st1"))
            .map(|(i, _)| i)
            .collect();
        if positions.is_empty() {
            return Ok((state, values.to_vec()));
        }
        {
            use crate::x86::features::{FeatureSSE1, FeatureSSE2, FeatureX87};
            let features = &self.policy.features;
            if !(features.contains(FeatureX87)
                && features.contains(FeatureSSE1)
                && features.contains(FeatureSSE2))
            {
                return Err("The x87 result ABI requires x87 and SSE2".into());
            }
        }
        let kinds: Vec<u32> = positions
            .iter()
            .map(|&i| match types.get(i) {
                Some(LlvmType::X86Fp80) => 80,
                Some(LlvmType::Float) => 32,
                _ => 64,
            })
            .collect();
        let (to, from) = crate::x86::gen_tables::folds::x87_abi_forms(&kinds)
            .ok_or_else(|| format!("no x87 ABI form of {kinds:?}"))?;
        let opcode = if returning { to } else { from };
        let mut builder = MachineBuilder::new(opcode, block).state(self.input_of(state));
        for (number, &position) in positions.iter().enumerate() {
            builder = builder.reg(
                &format!("src{}", number + 1),
                self.input_of(values[position]),
            );
        }
        if returning {
            // Finish every other return computation before filling ST0 and ST1. These read-only
            // dependencies also establish its ABI registers.
            for (source, register) in values.iter().zip(registers) {
                if matches!(register.as_str(), "st0" | "st1") {
                    continue;
                }
                let register = crate::x86::registers::Register::by_text_name(register)
                    .ok_or("unknown register")?;
                builder = builder.extra_operand(
                    Type::Register(crate::mir::FixedRegister {
                        register,
                        subregister: None,
                        early_clobber: false,
                    }),
                    self.input_of(*source),
                );
            }
        }
        let builder = self.with_scratch(builder, true);
        let built = self.build(builder)?;
        let mut converted = values.to_vec();
        for (number, &position) in positions.iter().enumerate() {
            converted[position] = built.result(&format!("dst{}", number + 1));
        }
        Ok((built.state().expect("a bridge's state"), converted))
    }
}

/// An x87 input a reader loads itself (Python `_DirectInput`): the state ordering the load, the
/// load's suffix (`s`, `l`, `t`, or `z` and `1` for `fldz` and `fld1`) and its memory.
#[derive(Clone)]
struct DirectInput {
    state: ValueId,
    suffix: char,
    address: Option<crate::x86::operands::ConstantAddress>,
}

/// The single or double bits of an extended value they hold exactly as a normal number or zero
/// (Python's exact `convert` to `fmt` whose result is not subnormal).
fn exact_narrowing(bits: u128, width: u32, fraction: u32) -> Option<u128> {
    let sign = (bits >> 79) & 1;
    let exponent = ((bits >> 64) & 0x7FFF) as i64;
    let mantissa = bits & ((1u128 << 64) - 1);
    if exponent == 0 && mantissa == 0 {
        return Some(sign << (width - 1));
    }
    let bias = (1i64 << (width - fraction - 2)) - 1;
    let unbiased = exponent - 16383;
    if unbiased < 1 - bias || unbiased > bias || mantissa & ((1u128 << (63 - fraction)) - 1) != 0 {
        return None;
    }
    Some(
        (sign << (width - 1))
            | (((unbiased + bias) as u128) << fraction)
            | ((mantissa >> (63 - fraction)) & ((1u128 << fraction) - 1)),
    )
}

impl Selector<'_> {
    /// `float_pool_entry` of the legalization: the exact `width` bits in the MIR pool.
    fn float_pool_entry(&mut self, width: u32, bits: u128) -> crate::bytes::ByteString {
        let data = self.data;
        let name = crate::x86::legalize::pool_entry_name(
            &self.source.name,
            &format!("f{width}.{bits:0w$x}", w = (width / 4) as usize),
            |name| data.is_some_and(|d| d.named_global(name).is_some()),
        );
        // The pool is LLVM IR, which spells the name as the printer does.
        let spelled = crate::mir_print::format_name(&name);
        let prefix = format!("@{spelled} =");
        let known = self
            .pool_entries
            .iter()
            .any(|l| l.trim_start().starts_with(&prefix))
            || self
                .source
                .constant_pool
                .as_deref()
                .is_some_and(|p| p.lines().any(|l| l.trim_start().starts_with(&prefix)));
        if !known {
            let llvm = if width == 32 {
                LlvmType::Float
            } else {
                LlvmType::Double
            }
            .to_llvm()
            .expect("a float type");
            let literal = crate::llvm_text::floating::format_floating_bits(llvm.get(), bits)
                .expect("a float literal");
            let type_text = if width == 32 { "float" } else { "double" };
            self.pool_entries.push(format!(
                "@{spelled} = private unnamed_addr constant {type_text} {literal}, align {}",
                width / 8
            ));
        }
        name
    }

    /// How a reader loads the constant `bits` (Python `_constant_input`).
    fn constant_input(&mut self, bits: u128) -> DirectInput {
        use crate::x86::operands::{AddressTarget, ConstantAddress, Relocation};
        let state = self.frame_setup();
        if bits == 0 {
            return DirectInput {
                state,
                suffix: 'z',
                address: None,
            };
        }
        if bits == 0x3FFF_8000_0000_0000_0000 {
            return DirectInput {
                state,
                suffix: '1',
                address: None,
            };
        }
        // Narrow only canonical finite encodings. A narrower subnormal could raise the
        // denormal-operand exception even when the extended value was normal, so use the
        // full-width pool for those values.
        let exponent = (bits >> 64) & 0x7FFF;
        let mut entry = None;
        let mut suffix = 't';
        if (0 < exponent && exponent < 0x7FFF && bits & (1 << 63) != 0) || bits == 1 << 79 {
            for (width, fraction, narrower) in [(32, 23, 's'), (64, 52, 'l')] {
                if let Some(narrow) = exact_narrowing(bits, width, fraction) {
                    entry = Some(self.float_pool_entry(width, narrow));
                    suffix = narrower;
                    break;
                }
            }
        }
        let entry = entry.unwrap_or_else(|| self.vector_pool_entry_public(bits, 0, 128));
        DirectInput {
            state,
            suffix,
            address: Some(ConstantAddress {
                offset: 0,
                relocation: Relocation::RipRel,
                target: AddressTarget::Symbol(entry),
            }),
        }
    }

    /// A copy of `source` as `opcode` with these properties, in `source`'s block (Python
    /// `_clone`): the same operands and constraints, except the `dependencies` by operand
    /// number, which become state operands.
    fn clone_as(
        &mut self,
        source: OperationId,
        opcode: Opcode,
        machine: Vec<crate::x86::operands::PropValue>,
        dependencies: &[(usize, ValueId)],
    ) -> OperationId {
        let block = self.cx.operation(source).block.expect("a placed operation");
        let constraints = self
            .cx
            .operation(source)
            .properties::<crate::mir::OperationProperties>()
            .expect("MIR properties")
            .operand_constraints
            .clone();
        let mut properties = crate::mir::OperationProperties::machine(opcode);
        properties.machine = machine;
        let id = crate::mir::x86_instructions::instruction_op(self.cx, opcode);
        let operation = self.cx.add_operation(block, id, properties);
        // `new_mi_operation`: in front of the block's terminator.
        if !opcode.info().has_trait(traits::TERMINATOR) {
            let operations = self.cx.block(block).operations();
            if operations.len() >= 2
                && self.cx.has_trait(
                    operations[operations.len() - 2],
                    &crate::ir::Trait::Terminator,
                )
            {
                let index = operations.len() - 2;
                self.cx.move_operation(operation, block, index);
            }
        }
        let operands = self.cx.operation(source).operands().to_vec();
        for (number, (operand, constraint)) in operands.into_iter().zip(constraints).enumerate() {
            match dependencies.iter().find(|(n, _)| *n == number) {
                Some(&(_, state)) => {
                    crate::mir::add_mi_operand(self.cx, operation, Some(state), Some(Type::State));
                }
                None => {
                    let value = self.cx.operand(operand).value;
                    crate::mir::add_mi_operand(self.cx, operation, value, constraint);
                }
            }
        }
        operation
    }

    /// `operation` reading the `inputs` directly (Python `_direct_reader`).
    fn direct_reader(
        &mut self,
        operation: OperationId,
        program: &str,
        inputs: &[(usize, DirectInput)],
    ) {
        use crate::x86::operands::{AddressProps, PropValue, Relocation};
        let original =
            crate::x86::extension_analysis::opcode_of(self.cx, operation).expect("an x87 reader");
        let mut sorted = inputs.to_vec();
        sorted.sort_by_key(|(index, _)| *index);
        let loads: Vec<(usize, char)> = sorted
            .iter()
            .map(|(index, input)| (*index, input.suffix))
            .collect();
        let opcode = crate::x86::fp80_opcodes::direct_input_opcode(original, &loads);
        let code: Vec<String> = program
            .split_whitespace()
            .map(|word| {
                sorted
                    .iter()
                    .find(|(index, _)| word == format!("f80:{index}"))
                    .map_or_else(
                        || word.to_string(),
                        |(index, input)| format!("fld{}:{index}", input.suffix),
                    )
            })
            .collect();
        let old_fields = original.info().properties();
        let old_values = self
            .cx
            .operation(operation)
            .properties::<crate::mir::OperationProperties>()
            .expect("MIR properties")
            .machine
            .clone();
        let layout = opcode.info().properties();
        let mut machine = crate::x86::operands::default_properties(layout);
        for (field, slot) in layout.iter().zip(machine.iter_mut()) {
            if field.name == "program" {
                *slot = PropValue::Template(code.join(" ").into());
            } else if let Some(position) = old_fields.iter().position(|f| f.name == field.name) {
                *slot = old_values[position].clone();
            }
        }
        let dependencies: Vec<(usize, ValueId)> = sorted
            .iter()
            .map(|(index, input)| (*index, input.state))
            .collect();
        let reader = self.clone_as(operation, opcode, machine, &dependencies);
        for (index, input) in &sorted {
            let Some(address) = &input.address else {
                continue;
            };
            let name = format!("fp80_in{index}");
            let position = layout
                .iter()
                .position(|field| field.name == name)
                .expect("a direct input's address");
            let mut props = AddressProps::new(AddressKind::Plain);
            props.address = Some(address.clone());
            props.scale = 0;
            self.cx
                .properties_mut::<crate::mir::OperationProperties>(reader)
                .expect("MIR properties")
                .machine[position] = PropValue::Mem(props);
            if address.relocation == Relocation::StackAddress {
                let frame = self.frame_setup();
                crate::mir::add_mi_operand(self.cx, reader, Some(frame), Some(Type::State));
            }
        }
        for result in self.cx.operation(operation).results().to_vec() {
            let ty = self.cx.value(result).ty.clone();
            let new = self.cx.add_result(reader, ty);
            self.cx.replace_uses_with(result, Some(new));
        }
        self.cx.invalidate_operation(operation);
    }

    /// Fold literals and private scalar x87 return homes into their readers (Python
    /// `fold_direct_inputs`).
    ///
    /// An ordinary call's state orders each home read, even across later calls. Restrict the
    /// fold to readers in the call's block. An edge use or opaque register reader still needs
    /// the usual XMM representation.
    pub(super) fn fold_direct_inputs(&mut self) -> Result<()> {
        use crate::ir::OperandOwner;
        use crate::x86::emit::fp80::program_of;
        use crate::x86::extension_analysis::opcode_of;
        use crate::x86::operands::{AddressProps, PropValue};
        if self.fp80_scratch.is_none() {
            return Ok(());
        }
        let mut readers: Vec<(OperationId, Vec<(usize, DirectInput)>)> = Vec::new();
        let mut programs: crate::hash::HashMap<OperationId, String> = Default::default();
        let mut old_calls = Vec::new();
        fn reader_inputs(
            readers: &mut Vec<(OperationId, Vec<(usize, DirectInput)>)>,
            reader: OperationId,
            number: usize,
            input: DirectInput,
        ) {
            let position = match readers.iter().position(|(r, _)| *r == reader) {
                Some(position) => position,
                None => {
                    readers.push((reader, Vec::new()));
                    readers.len() - 1
                }
            };
            let inputs = &mut readers[position].1;
            match inputs.iter_mut().find(|(n, _)| *n == number) {
                Some(entry) => entry.1 = input,
                None => inputs.push((number, input)),
            }
        }
        for block in self.function.blocks(self.cx).to_vec() {
            for call in self.cx.block(block).operations().to_vec() {
                let Some(name) = opcode_of(self.cx, call) else {
                    continue;
                };
                if !crate::x86::fp80_opcodes::is_call(name) {
                    continue;
                }
                let Some(opcode) = crate::x86::fp80_opcodes::home_opcode(name) else {
                    continue;
                };
                let results = self.cx.operation(call).results().to_vec();
                let [state, result] = results[..] else {
                    continue;
                };
                let uses = self.cx.value(result).uses().to_vec();
                let mut taken = Vec::new();
                for &operand in &uses {
                    let operand = self.cx.operand(operand);
                    let OperandOwner::Operation(owner) = operand.owner else {
                        break;
                    };
                    if self.cx.operation(owner).block != Some(block) {
                        break;
                    }
                    let Some(program) = program_of(self.cx, owner) else {
                        break;
                    };
                    let word = format!("f80:{}", operand.number);
                    if !program.split_whitespace().any(|w| w == word) {
                        break;
                    }
                    taken.push((owner, operand.number));
                    programs.insert(owner, program);
                }
                if taken.is_empty() || taken.len() != uses.len() {
                    continue;
                }
                let slot = self.argument_slot(None, None);
                self.slots[slot].base_name = "fp80.call".into();
                self.slots[slot].size = 16;
                self.slots[slot].alignment = 16;
                self.slots[slot].does_not_escape = true;
                let address = self.stack_address(slot, 0);
                let fields = name.info().properties();
                let mut machine = self
                    .cx
                    .operation(call)
                    .properties::<crate::mir::OperationProperties>()
                    .expect("MIR properties")
                    .machine
                    .clone();
                let a = fields
                    .iter()
                    .position(|field| field.name == "a")
                    .expect("a call's home");
                let mut home = AddressProps::new(AddressKind::Plain);
                home.address = Some(address.clone());
                machine[a] = PropValue::Mem(home);
                let new_call = self.clone_as(call, opcode, machine, &[]);
                let new_state = self.cx.add_result(new_call, Type::State);
                self.cx.replace_uses_with(state, Some(new_state));
                for (owner, number) in taken {
                    reader_inputs(
                        &mut readers,
                        owner,
                        number,
                        DirectInput {
                            state: new_state,
                            suffix: 't',
                            address: Some(address.clone()),
                        },
                    );
                }
                old_calls.push(call);
            }
        }

        for (value, bits) in self.fp80_constants.clone() {
            let mut source = None;
            for operand in self.cx.value(value).uses().to_vec() {
                let operand = self.cx.operand(operand);
                let OperandOwner::Operation(reader) = operand.owner else {
                    continue;
                };
                let number = operand.number;
                let mut program = program_of(self.cx, reader);
                if opcode_of(self.cx, reader) == Some(X87_TO_ABI80) {
                    program = Some("f80:1 outst0".to_string());
                }
                let Some(program) = program else {
                    continue;
                };
                let word = format!("f80:{number}");
                if !program.split_whitespace().any(|w| w == word) {
                    continue;
                }
                if source.is_none() {
                    source = Some(self.constant_input(bits));
                }
                reader_inputs(&mut readers, reader, number, source.clone().expect("made"));
                programs.insert(reader, program);
            }
        }

        // Use lists need not be in definition order. Visit the readers in the selected block
        // order so the transformation is deterministic.
        for block in self.function.blocks(self.cx).to_vec() {
            for operation in self.cx.block(block).operations().to_vec() {
                if let Some((_, inputs)) = readers.iter().find(|(r, _)| *r == operation) {
                    let inputs = inputs.clone();
                    let program = programs[&operation].clone();
                    self.direct_reader(operation, &program, &inputs);
                }
            }
        }
        for call in old_calls {
            self.cx.invalidate_operation(call);
        }
        for (value, _) in self.fp80_constants.clone() {
            let ValueProducer::Operation(owner) = self.cx.value(value).owner else {
                continue;
            };
            if self.cx.operation(owner).block.is_none() {
                continue;
            }
            let used = self
                .cx
                .operation(owner)
                .results()
                .iter()
                .any(|&result| !self.cx.value(result).uses().is_empty());
            if !used {
                self.cx.invalidate_operation(owner);
            }
        }
        Ok(())
    }
}
