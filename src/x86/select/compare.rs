//! Integer comparisons, flags and conditions (Python's `_isel_icmp_flags`, `_select_icmp_flags`,
//! `_match_flag_operands`, `_emit_flag_operation`, `_reuse_flags`, `_isel_narrow_test`,
//! `_isel_bit_test`, `_isel_condition`, `_setcc`, `_value_icmp` and the two-way `_isel_br`).
//!
//! Paths of Python's rules this does not select yet (divisibility tests, vector zero tests, BMI
//! idioms, promoted 16-bit compares, odd widths, carry flags of an addition, floating-point
//! comparisons) are detected and reported as unsupported.
use super::address::AddressMatch;
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, LlvmType};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::FeatureBMI2;
use crate::x86::instructions::*;
use crate::x86::operands::{CondCode, ConstantAddress, PropValue};

/// The instructions whose flags say what a `test` of their result would: (logic, width). Logic
/// ones set all flags as `test`; the others only ZF and SF.
const FLAG_PRODUCERS: &[(Opcode, bool, u32)] = &[
    (ADD32ri, false, 32),
    (ADD32rm, false, 32),
    (ADD32rr, false, 32),
    (ADD64ri32, false, 64),
    (ADD64rm, false, 64),
    (ADD64rr, false, 64),
    (AND32ri, true, 32),
    (AND32rm, true, 32),
    (AND32rr, true, 32),
    (AND64ri32, true, 64),
    (AND64rm, true, 64),
    (AND64rr, true, 64),
    (AND8ri, true, 8),
    (AND8rr, true, 8),
    (ANDN32rm, false, 32),
    (ANDN32rr, false, 32),
    (ANDN64rm, false, 64),
    (ANDN64rr, false, 64),
    (BLSI32rm, false, 32),
    (BLSI32rr, false, 32),
    (BLSI64rm, false, 64),
    (BLSI64rr, false, 64),
    (BLSMSK32rm, false, 32),
    (BLSMSK32rr, false, 32),
    (BLSMSK64rm, false, 64),
    (BLSMSK64rr, false, 64),
    (BLSR32rm, false, 32),
    (BLSR32rr, false, 32),
    (BLSR64rm, false, 64),
    (BLSR64rr, false, 64),
    (BZHI32rm, false, 32),
    (BZHI32rr, false, 32),
    (BZHI64rm, false, 64),
    (BZHI64rr, false, 64),
    (DEC32r, false, 32),
    (DEC64r, false, 64),
    (INC32r, false, 32),
    (INC64r, false, 64),
    // Bit-extraction equality reads ZF after SBB $0. A later clobber can recover ZF/SF from the
    // difference, but never CF/OF from TEST.
    (SBB32ri, false, 32),
    (SBB64ri32, false, 64),
    (NEG32r, false, 32),
    (NEG64r, false, 64),
    (OR32ri, true, 32),
    (OR32rm, true, 32),
    (OR32rr, true, 32),
    (OR64ri32, true, 64),
    (OR64rm, true, 64),
    (OR64rr, true, 64),
    (OR8ri, true, 8),
    (OR8rr, true, 8),
    (SUB32ri, false, 32),
    (SUB32rm, false, 32),
    (SUB32rr, false, 32),
    (SUB64ri32, false, 64),
    (SUB64rm, false, 64),
    (SUB64rr, false, 64),
    (XOR32ri, true, 32),
    (XOR32rm, true, 32),
    (XOR32rr, true, 32),
    (XOR64ri32, true, 64),
    (XOR64rm, true, 64),
    (XOR64rr, true, 64),
    (XOR8ri, true, 8),
    (XOR8rr, true, 8),
];

const SHIFT_FLAG_WIDTHS: &[(Opcode, u32)] = &[
    (SHL32ri, 32),
    (SHR32ri, 32),
    (SAR32ri, 32),
    (SHL64ri, 64),
    (SHR64ri, 64),
    (SAR64ri, 64),
];

pub(crate) const ZERO_SIGN: [CondCode; 4] = [
    CondCode::EQUAL,
    CondCode::NOT_EQUAL,
    CondCode::SIGN,
    CondCode::NOT_SIGN,
];
/// The conditions that read SF, whose bit a narrower `test` moves.
pub(super) const SIGN_CONDITIONS: [CondCode; 6] = [
    CondCode::SIGN,
    CondCode::NOT_SIGN,
    CondCode::LESS,
    CondCode::GREATER_EQUAL,
    CondCode::LESS_EQUAL,
    CondCode::GREATER,
];

/// How the two inputs of a `cmp` or `test` are encoded: `form` names the operands in order,
/// `r` a register, `m` memory, `i` an immediate.
#[derive(Clone, Debug, Default)]
pub struct FlagOperands {
    pub form: &'static str,
    pub first: Option<ValueId>,
    pub second: Option<ValueId>,
    pub immediate: Option<PropValue>,
    pub load: Option<OperationId>,
    pub address: Option<AddressMatch>,
}

/// The forms of `cmp` and `test` (Python's `_CMP_FORMS` and `_TEST_FORMS`), by operand width.
/// `rm` reads its second operand from memory, `mr` and `mi` their first; `test` is commutative and
/// has no `rm`.
fn flag_opcode(test: bool, bits: u32, form: &str) -> Result<Opcode> {
    Ok(match (test, bits, form) {
        (false, 8, "rr") => CMP8rr,
        (false, 8, "ri") => CMP8ri,
        (false, 8, "rm") => CMP8rm,
        (false, 8, "mr") => CMP8mr,
        (false, 8, "mi") => CMP8mi,
        (false, 16, "rr") => CMP16rr,
        (false, 16, "ri") => CMP16ri,
        (false, 16, "rm") => CMP16rm,
        (false, 16, "mr") => CMP16mr,
        (false, 16, "mi") => CMP16mi,
        (false, 32, "rr") => CMP32rr,
        (false, 32, "ri") => CMP32ri,
        (false, 32, "rm") => CMP32rm,
        (false, 32, "mr") => CMP32mr,
        (false, 32, "mi") => CMP32mi,
        (false, 64, "rr") => CMP64rr,
        (false, 64, "ri") => CMP64ri32,
        (false, 64, "rm") => CMP64rm,
        (false, 64, "mr") => CMP64mr,
        (false, 64, "mi") => CMP64mi32,
        (true, 8, "rr") => TEST8rr,
        (true, 8, "ri") => TEST8ri,
        (true, 8, "mr") => TEST8mr,
        (true, 8, "mi") => TEST8mi,
        (true, 16, "rr") => TEST16rr,
        (true, 16, "ri") => TEST16ri,
        (true, 16, "mr") => TEST16mr,
        (true, 16, "mi") => TEST16mi,
        (true, 32, "rr") => TEST32rr,
        (true, 32, "ri") => TEST32ri,
        (true, 32, "mr") => TEST32mr,
        (true, 32, "mi") => TEST32mi,
        (true, 64, "rr") => TEST64rr,
        (true, 64, "ri") => TEST64ri32,
        (true, 64, "mr") => TEST64mr,
        (true, 64, "mi") => TEST64mi32,
        _ => {
            let stem = if test { "TEST" } else { "CMP" };
            return Err(format!("no {stem} form {form} of {bits} bits"));
        }
    })
}

/// The flags and width an instruction's result are describing, if its flags can stand in for a
/// `test` of it (Python's `flag_producer_kind`).
pub fn flag_producer_kind(opcode: Opcode, machine: &[PropValue]) -> Option<(bool, u32)> {
    if let Some(&(_, width)) = SHIFT_FLAG_WIDTHS.iter().find(|(n, _)| *n == opcode) {
        let count = machine.first().expect("shift count").immediate_number()?;
        return (count & i128::from(width - 1) != 0).then_some((false, width));
    }
    FLAG_PRODUCERS
        .iter()
        .find(|(n, _, _)| *n == opcode)
        .map(|&(_, logic, width)| (logic, width))
}

impl Selector<'_> {
    /// An immediate a `cmp` or `test` of `bits` can encode: of its own width for narrow
    /// operands, sign-extended from 32 bits for 64-bit ones.
    fn compare_immediate(&self, value: ValueId, bits: u32) -> Option<i128> {
        if bits == 64 {
            self.arithmetic_immediate(value)
        } else {
            self.immediate(value, bits)
        }
    }

    /// Choose the form for comparing `first` with `second`: an immediate second operand (`mi` or
    /// `ri`), a foldable load as the second (`rm`, or `mr` swapped when commutative), a foldable
    /// load as the first (`mr`), or both in registers.
    pub fn match_flag_operands(
        &mut self,
        first: ValueId,
        second: ValueId,
        bits: u32,
        fold_loads: bool,
        commutative: bool,
    ) -> Result<FlagOperands> {
        let immediate = self
            .compare_immediate(second, bits)
            .map(PropValue::Int)
            .or_else(|| {
                if bits == 64 {
                    self.match_symbol_immediate(second).map(PropValue::Address)
                } else {
                    None
                }
            });
        if let Some(immediate) = immediate {
            if fold_loads
                && let Some((load, address)) =
                    self.match_load_address_operand(first, &Fold::default())?
            {
                return Ok(FlagOperands {
                    form: "mi",
                    immediate: Some(immediate),
                    load: Some(load),
                    address: Some(address),
                    ..Default::default()
                });
            }
            return Ok(FlagOperands {
                form: "ri",
                first: Some(first),
                immediate: Some(immediate),
                ..Default::default()
            });
        }
        if fold_loads
            && let Some((load, address)) =
                self.match_load_address_operand(second, &Fold::default())?
        {
            return Ok(if commutative {
                FlagOperands {
                    form: "mr",
                    second: Some(first),
                    load: Some(load),
                    address: Some(address),
                    ..Default::default()
                }
            } else {
                FlagOperands {
                    form: "rm",
                    first: Some(first),
                    load: Some(load),
                    address: Some(address),
                    ..Default::default()
                }
            });
        }
        if fold_loads
            && let Some((load, address)) =
                self.match_load_address_operand(first, &Fold::default())?
        {
            return Ok(FlagOperands {
                form: "mr",
                second: Some(second),
                load: Some(load),
                address: Some(address),
                ..Default::default()
            });
        }
        Ok(FlagOperands {
            form: "rr",
            first: Some(first),
            second: Some(second),
            ..Default::default()
        })
    }

    /// Create the `cmp` or `test` of `operands`; its flags.
    pub fn emit_flag_operation(
        &mut self,
        block: crate::ir::BlockId,
        test: bool,
        bits: u32,
        operands: FlagOperands,
    ) -> Result<ValueId> {
        let opcode = flag_opcode(test, bits, operands.form)?;
        let mut builder = MachineBuilder::new(opcode, block);
        if let Some(immediate) = operands.immediate {
            builder = builder.value("src2", immediate);
        }
        if let Some(load) = operands.load {
            let state = self.state_input(load);
            builder = builder.state(Input::Later(state));
        }
        if let Some(first) = operands.first {
            builder = builder.reg("src1", Input::Later(first));
        }
        if let Some(second) = operands.second {
            builder = builder.reg("src2", Input::Later(second));
        }
        if let Some(address) = &operands.address {
            let name = if operands.form == "rm" {
                "src2"
            } else {
                "src1"
            };
            builder = self.with_address(builder, name, address, false)?;
        }
        let built = self.build(builder)?;
        if let Some(load) = operands.load {
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
        }
        Ok(built.result("eflags"))
    }

    /// Select `source_value` right now with the worklist's forwarding protocol.
    pub fn select_value_now(&mut self, source_value: ValueId) -> Result<Option<ValueId>> {
        let mut source_value = source_value;
        loop {
            let selected = match self.value_map.get(&source_value) {
                Some(&value) => Selected::Value(value),
                None => self.select_value(source_value)?,
            };
            match selected {
                Selected::Forward(next) => source_value = next,
                Selected::Value(value) => {
                    self.map_value(source_value, value);
                    return Ok(Some(value));
                }
                Selected::Nothing => return Ok(None),
            }
        }
    }

    // Flags of an earlier instruction.

    /// An `add` for a LEA that adds two registers or a register and a displacement, so that its
    /// flags can be had; it takes the LEA's place.
    fn lea_to_add(&mut self, lea: OperationId, bits: u32) -> Result<Option<OperationId>> {
        let opcode = crate::x86::select::memory_opcode(self.cx, lea).ok_or("not a LEA")?;
        let width = if opcode == LEA64r { 64 } else { 32 };
        let properties = self
            .cx
            .properties::<crate::mir::OperationProperties>(lea)
            .cloned()
            .ok_or("no properties")?;
        let Some(PropValue::Mem(address)) = properties.fields().first().cloned() else {
            return Ok(None);
        };
        let operands = self.cx.operation(lea).operands().to_vec();
        let waiting = operands.iter().any(|&o| self.cx.operand(o).value.is_none());
        let Some(constant) = address.address.clone().filter(|a| {
            a.relocation == crate::x86::operands::Relocation::Absolute
                && a.target == crate::x86::operands::AddressTarget::None
        }) else {
            return Ok(None);
        };
        if waiting || width != bits || address.base < 0 {
            return Ok(None);
        }
        let base = self
            .cx
            .operand(operands[address.base as usize])
            .value
            .expect("a resolved base");
        let block = self.cx.operation(lea).block.expect("a placed LEA");
        let builder = if address.index < 0 {
            if constant.offset == 0 {
                return Ok(None);
            }
            let opcode = if bits == 64 { ADD64ri32 } else { ADD32ri };
            MachineBuilder::new(opcode, block)
                .imm("src2", i128::from(constant.offset))
                .reg("src1", base)
        } else {
            if address.scale != 0 || constant.offset != 0 {
                return Ok(None);
            }
            let index = self
                .cx
                .operand(operands[address.index as usize])
                .value
                .expect("a resolved index");
            let opcode = if bits == 64 { ADD64rr } else { ADD32rr };
            MachineBuilder::new(opcode, block)
                .reg("src1", base)
                .reg("src2", index)
        };
        let built = builder.build(self.cx)?;
        let result = built.result("dst");
        let old = self.cx.operation(lea).results()[0];
        self.cx.replace_uses_with(old, Some(result));
        self.cx.invalidate_operation(lea);
        Ok(Some(built.op))
    }

    /// The flags of the instruction computing `source_value`, if they can stand in for a `test`
    /// of it on `ccode`; with `carry`, those of the `add` computing it.
    pub fn reuse_flags(
        &mut self,
        source_value: ValueId,
        bits: u32,
        ccode: CondCode,
        carry: bool,
    ) -> Result<Option<ValueId>> {
        let mut value = self.value_map.get(&source_value).copied();
        let is_add_sub =
            matchers::matches(self.cx, source_value, &[GenericOp::Add, GenericOp::Sub]);
        if value.is_none() && is_add_sub {
            // Not selected yet: select the form that sets flags right away.
            let operation = matchers::defining_op(self.cx, source_value).expect("an add or sub");
            let subtract = matchers::matches(self.cx, source_value, &[GenericOp::Sub]);
            let Selected::Value(selected) = self.add_sub(operation, subtract, false)? else {
                return Ok(None);
            };
            self.map_value(source_value, selected);
            value = Some(selected);
        } else if value.is_none() {
            value = self.select_value_now(source_value)?;
        }
        let Some(mut value) = value else {
            return Ok(None);
        };
        let ValueProducer::Operation(mut producer) = self.cx.value(value).owner else {
            return Ok(None);
        };
        let opcode = crate::x86::select::memory_opcode(self.cx, producer);
        if matches!(opcode, Some(LEA64r | LEA64_32r)) {
            let Some(converted) = self.lea_to_add(producer, bits)? else {
                return Ok(None);
            };
            let replaced = value;
            producer = converted;
            value = self.cx.operation(producer).results()[0];
            // Uses selected later look the LLVM value up: they have to find the `add`.
            for mapped in self.value_map.values_mut() {
                if *mapped == replaced {
                    *mapped = value;
                }
            }
        }
        let Some(opcode) = crate::x86::select::memory_opcode(self.cx, producer) else {
            return Ok(None);
        };
        let machine = self
            .cx
            .properties::<crate::mir::OperationProperties>(producer)
            .map(|p| p.fields().to_vec())
            .unwrap_or_default();
        let Some((logic, width)) = flag_producer_kind(opcode, &machine) else {
            return Ok(None);
        };
        // The result its flags describe: the destination, behind the state of a memory form.
        let results = self.cx.operation(producer).results().to_vec();
        let destination = opcode
            .info()
            .operands()
            .iter()
            .find_map(|spec| match spec {
                OperandSpec::WriteRegister {
                    name: "dst",
                    result,
                    ..
                } => Some(*result as usize),
                _ => None,
            })
            .and_then(|index| results.get(index).copied());
        if destination != Some(value) {
            return Ok(None);
        }
        let flags = *results.last().expect("a flags result");
        if carry {
            // Python's `_ADDS`.
            let adds = matches!(
                opcode,
                ADD32rr | ADD32rm | ADD32ri | ADD64rr | ADD64rm | ADD64ri32
            );
            return Ok((adds && width == bits).then_some(flags));
        }
        if width != bits || (!logic && !ZERO_SIGN.contains(&ccode)) {
            return Ok(None);
        }
        Ok(Some(flags))
    }

    /// The flags of the instruction on memory that computes `value`, making it if a store of
    /// `value` allows.
    pub fn read_modify_write_flags(&mut self, value: ValueId) -> Result<Option<ValueId>> {
        if let Some(&flags) = self.memory_flags.get(&value) {
            return Ok(Some(flags));
        }
        for use_ in self.cx.value(value).uses().to_vec() {
            let OperandOwner::Operation(user) = self.cx.operand(use_).owner else {
                continue;
            };
            let number = self
                .cx
                .operation(user)
                .operands()
                .iter()
                .position(|&o| o == use_);
            if GenericOp::from_id(self.cx.opcode(user)) == Some(GenericOp::Store)
                && number == Some(0)
                && let Some(found) = self.match_read_modify_write(user)?
            {
                self.select_read_modify_write(found)?;
                return Ok(self.memory_flags.get(&value).copied());
            }
        }
        Ok(None)
    }

    // Bit tests.

    /// `(value, bit)` if `and` isolates one bit of `value`: `x & (1 << n)`, `(x >> n) & 1`, or at
    /// 64 bits `x & 2^k` with `k >= 31`.
    fn match_bit_test(&self, and: OperationId, bits: u32) -> Option<(ValueId, BitIndex)> {
        let inputs = matchers::data_inputs(self.cx, and);
        let (first, second) = (inputs[0], inputs[1]);
        for (value, other) in [(first, second), (second, first)] {
            if matchers::matches(self.cx, other, &[GenericOp::Shl])
                && self.immediate_simple(matchers::input_value(self.cx, other, 0)) == Some(1)
            {
                return Some((
                    value,
                    BitIndex::Value(matchers::input_value(self.cx, other, 1)),
                ));
            }
            if matchers::matches(self.cx, value, &[GenericOp::Lshr])
                && self.immediate_simple(other) == Some(1)
            {
                return Some((
                    matchers::input_value(self.cx, value, 0),
                    BitIndex::Value(matchers::input_value(self.cx, value, 1)),
                ));
            }
        }
        if bits == 64 {
            for (value, other) in [(first, second), (second, first)] {
                if let Some(constant) = self.immediate_simple(other) {
                    let constant = constant & ((1i128 << 64) - 1);
                    if constant.count_ones() == 1 && constant >= 1i128 << 31 {
                        return Some((value, BitIndex::Constant(constant.trailing_zeros())));
                    }
                }
            }
        }
        None
    }

    /// The encoding of a floating-point constant, or of a whole load of a constant-pool entry,
    /// which scalar legalization made of a nonzero one (Python `_known_float_bits`).
    fn known_float_bits(&self, value: ValueId) -> Option<u128> {
        let ty = matchers::value_type(self.cx, value);
        if let Some(text) = matchers::float_constant(self.cx, value) {
            return crate::llvm_text::floating::parse_value_literal(ty.to_llvm()?.get(), text);
        }
        if !matchers::matches(self.cx, value, &[GenericOp::Load]) {
            return None;
        }
        let load = matchers::defining_op(self.cx, value)?;
        match matchers::generic(self.cx, load) {
            crate::mir::GenericProps::Load(access)
                if !access.volatile && access.ordering.is_none() => {}
            _ => return None,
        }
        let name = matchers::global_symbol(self.cx, matchers::data_inputs(self.cx, load)[0])?;
        if !name.starts_with(crate::isel::pool_entries::pool_name_prefix(
            &self.source.name,
        )) {
            return None;
        }
        let type_text = match ty {
            LlvmType::Float => "float",
            LlvmType::Double => "double",
            _ => return None,
        };
        let pool = self.source.constant_pool.as_deref()?;
        // The pool is LLVM IR, which spells the name as the printer does.
        let prefix = format!("@{} = ", crate::mir_print::format_name(name));
        let line = pool
            .lines()
            .find_map(|line| line.trim_start().strip_prefix(&prefix))?;
        let rest = line
            .split_whitespace()
            .skip_while(|word| *word != "constant")
            .skip(1)
            .collect::<Vec<_>>();
        if rest.first() != Some(&type_text) {
            return None;
        }
        // The pool spells the constant as LLVM IR does (`0x7FF0000000000000`).
        let literal = rest.get(1)?.trim_end_matches(',');
        crate::llvm_text::floating::parse_floating_bits(ty.to_llvm()?.get(), literal)
    }

    /// The bits of a float in a general register: an immediate for a known constant, which needs
    /// no memory and which allocation rematerializes where a register moved from XMM would be
    /// spilled; else the move `opcode` (Python `_float_in_gpr`).
    fn float_in_gpr(
        &mut self,
        block: crate::ir::BlockId,
        opcode: crate::x86::instructions::Opcode,
        value: ValueId,
        bits: u32,
    ) -> Result<ValueId> {
        if let Some(known) = self.known_float_bits(value) {
            return self.int_constant(&num_bigint::BigInt::from(known), bits);
        }
        self.register_move(block, opcode, value)
    }

    /// The plain load that `value` is, or a freeze of, read only there (Python `_half_load`).
    fn half_load(&self, value: ValueId) -> Option<OperationId> {
        let mut value = value;
        if matchers::matches(self.cx, value, &[GenericOp::Freeze]) {
            if self.cx.value(value).uses().len() != 1 {
                return None;
            }
            value = matchers::input_value(self.cx, value, 0);
        }
        if !matchers::matches(self.cx, value, &[GenericOp::Load])
            || self.cx.value(value).uses().len() != 1
        {
            return None;
        }
        let load = matchers::defining_op(self.cx, value)?;
        match matchers::generic(self.cx, load) {
            crate::mir::GenericProps::Load(access)
                if !access.volatile && access.ordering.is_none() && access.extension.is_none() =>
            {
                Some(load)
            }
            _ => None,
        }
    }

    /// `(a | b) == 0` or `(a & b) == -1` where `a` and `b` are the two halves of a word in memory:
    /// `cmp $0` or `cmp $-1` of the word (Python `_isel_halves_test`).
    ///
    /// Either half may be frozen, as the merge of bit tests leaves the select form
    /// `a != 0 || b != 0`; generic MIR cannot load the word for that, as the word is poison where
    /// either half is. The bits an instruction reads from memory are no poison, and for each half
    /// they are a value its load or freeze may give, so the word's test answers as the halves'
    /// does. Which half lies lower does not matter. Both loads read one state, and fold into the
    /// `cmp` as each would alone.
    fn halves_test(
        &mut self,
        block: crate::ir::BlockId,
        comparison: OperationId,
        value: ValueId,
        bits: u32,
    ) -> Result<Option<ValueId>> {
        let ones = matchers::matches(self.cx, value, &[GenericOp::And]);
        if !matches!(bits, 8 | 16 | 32)
            || !(ones || matchers::matches(self.cx, value, &[GenericOp::Or]))
            || self.cx.value(value).uses().len() != 1
            || self.cx.value_block(value) != self.cx.operation(comparison).block
            || self.value_map.contains_key(&value)
        {
            return Ok(None);
        }
        let inputs = matchers::data_inputs(
            self.cx,
            matchers::defining_op(self.cx, value).expect("an or"),
        );
        let (first, second) = (inputs[0], inputs[1]);
        let (Some(first_load), Some(second_load)) = (self.half_load(first), self.half_load(second))
        else {
            return Ok(None);
        };
        if crate::mir::state::optional_input_state(self.cx, first_load)
            != crate::mir::state::optional_input_state(self.cx, second_load)
        {
            return Ok(None);
        }
        let low = {
            let view = crate::isel::memory_disambiguate::MemoryView {
                context: self.cx,
                function: self.source,
                data: self.data,
                layout: &self.layout,
                policy: self.policy.disambiguation,
            };
            let address = |load: OperationId| {
                crate::isel::memory_disambiguate::memory_address(
                    &view,
                    matchers::data_inputs(self.cx, load)[0],
                )
            };
            let (Some(a), Some(b)) = (address(first_load), address(second_load)) else {
                return Ok(None);
            };
            let half = Some(num_bigint::BigInt::from(bits / 8));
            if crate::isel::memory_disambiguate::address_difference(&view, &a, &b) == half {
                0
            } else if crate::isel::memory_disambiguate::address_difference(&view, &b, &a) == half {
                1
            } else {
                return Ok(None);
            }
        };
        let first_match = self.match_load_address_operand(first, &Fold::default())?;
        let second_match = self.match_load_address_operand(second, &Fold::default())?;
        let (Some(first_match), Some(second_match)) = (first_match, second_match) else {
            return Ok(None);
        };
        // Folding may have moved a load to a later state.
        if self.state_input(first_load) != self.state_input(second_load) {
            return Ok(None);
        }
        let word = 2 * bits;
        let immediate: i128 = if ones {
            if word == 64 { -1 } else { (1i128 << word) - 1 }
        } else {
            0
        };
        let (load, address) = if low == 1 { second_match } else { first_match };
        let operands = FlagOperands {
            form: "mi",
            immediate: Some(PropValue::Int(immediate)),
            load: Some(load),
            address: Some(address),
            ..Default::default()
        };
        let flags = self.emit_flag_operation(block, false, word, operands)?;
        let cmp = crate::x86::access::owner_of(self.cx, flags).expect("a cmp");
        let state = crate::mir::state::state_result(self.cx, cmp);
        let other = if low == 1 { first_load } else { second_load };
        self.map_state(other, Selected::Value(state));
        Ok(Some(flags))
    }

    /// An unselected private `(x >> n) & 1` with a proven in-range count, as its source and bit
    /// (Python `_private_extracted_bit`).
    ///
    /// A shared shift or extraction is not duplicated. A register BT wraps its index, so a mask is
    /// only removed after proving the original count in range. Narrow values retain their existing
    /// low-register comparison path.
    fn private_extracted_bit(
        &self,
        value: ValueId,
        consumer: OperationId,
        bits: u32,
    ) -> Option<(ValueId, BitIndex)> {
        let consumer_block = self.cx.operation(consumer).block;
        let private = |v: ValueId| {
            matchers::data_uses(self.cx, v).len() == 1
                && !self.value_map.contains_key(&v)
                && self.cx.value_block(v) == consumer_block
        };
        if !(bits == 32 || bits == 64)
            || !matchers::matches(self.cx, value, &[GenericOp::And])
            || !private(value)
        {
            return None;
        }
        let immediate = |v: ValueId| -> Option<num_bigint::BigInt> {
            if matchers::is_undef_or_poison(self.cx, v) {
                return Some(num_bigint::BigInt::from(0));
            }
            matchers::int_constant(self.cx, v).cloned()
        };
        let first = matchers::input_value(self.cx, value, 0);
        let second = matchers::input_value(self.cx, value, 1);
        for (shifted, mask) in [(first, second), (second, first)] {
            if immediate(mask) != Some(num_bigint::BigInt::from(1))
                || !matchers::matches(self.cx, shifted, &[GenericOp::Lshr])
                || !private(shifted)
            {
                continue;
            }
            let source = matchers::input_value(self.cx, shifted, 0);
            let count = matchers::input_value(self.cx, shifted, 1);
            if crate::isel::generic_analysis::bounds::unsigned_upper_bound(self.cx, count)
                >= u128::from(bits)
            {
                continue;
            }
            let bit = match immediate(count) {
                Some(index) => BitIndex::Constant(index.try_into().ok()?),
                None => BitIndex::Value(count),
            };
            return Some((source, bit));
        }
        None
    }

    /// `(x, n)` where the i1 `condition` is a `trunc (x >> n)` of a 32- or 64-bit x that nothing
    /// else reads, n a constant below the width: the shift and the test of its low bit are one
    /// `bt` (Python `_private_shifted_bit`). The pair may stand in a block before the branch, as
    /// the lane tests of a packed mask do, and be selected already: nothing reads that shift
    /// then, and placement removes it.
    fn private_shifted_bit(&self, condition: ValueId) -> Option<(ValueId, u32, u32)> {
        if !matchers::matches(self.cx, condition, &[GenericOp::Trunc])
            || matchers::data_uses(self.cx, condition).len() != 1
        {
            return None;
        }
        let shifted = matchers::input_value(self.cx, condition, 0);
        if !matchers::matches(self.cx, shifted, &[GenericOp::Lshr])
            || matchers::data_uses(self.cx, shifted).len() != 1
        {
            return None;
        }
        let source = matchers::input_value(self.cx, shifted, 0);
        let count = matchers::input_value(self.cx, shifted, 1);
        let bit = self.immediate_simple(count)?;
        let LlvmType::Integer(bits) = matchers::value_type(self.cx, source) else {
            return None;
        };
        if !(bits == 32 || bits == 64) || !(0 < bit && bit < i128::from(bits)) {
            return None;
        }
        Some((source, bit as u32, bits))
    }

    /// `(x, n, width)` where the i1 `condition` is a `trunc (x >> n)` of an integer x of 8 to 64
    /// bits, n not a constant, and nothing else reads the shift: bit n of x, one register `bt`. A
    /// count of the width or more makes the shift poison, so the index `bt` wraps modulo 32 or 64
    /// may read any bit, and the bits of a narrow x's register above its width too (Python
    /// `_shifted_bit_by_count`).
    pub(super) fn shifted_bit_by_count(
        &self,
        condition: ValueId,
    ) -> Option<(ValueId, ValueId, u32)> {
        if !matchers::matches(self.cx, condition, &[GenericOp::Trunc]) {
            return None;
        }
        let shifted = matchers::input_value(self.cx, condition, 0);
        if !matchers::matches(self.cx, shifted, &[GenericOp::Lshr])
            || matchers::data_uses(self.cx, shifted).len() != 1
        {
            return None;
        }
        let source = matchers::input_value(self.cx, shifted, 0);
        let count = matchers::input_value(self.cx, shifted, 1);
        if self.immediate_simple(count).is_some() {
            return None;
        }
        match matchers::value_type(self.cx, source) {
            LlvmType::Integer(bits @ (8 | 16 | 32 | 64)) => Some((source, count, bits)),
            _ => None,
        }
    }

    /// Whether the only reader of the i1 bit test `value` is an i1 `and`, `or` or `xor`, and BMI2
    /// shifts a 32- or 64-bit x: there `shrx`, which leaves bit n at bit 0, is one instruction
    /// where `bt; setb` are two, and the logic does not care about the bits above. A shift by CL
    /// needs the count in `ecx` and a narrow x its zero extension, as `bt` does not (Python
    /// `_bit_read_by_logic`).
    pub(super) fn bit_read_by_logic(&self, value: ValueId) -> bool {
        let uses = matchers::data_uses(self.cx, value);
        let &[use_] = &uses[..] else {
            return false;
        };
        let source = matchers::input_value(self.cx, value, 0);
        if !self.policy.features.contains(FeatureBMI2)
            || !matches!(matchers::integer_bits(self.cx, source), 32 | 64)
        {
            return false;
        }
        let crate::ir::OperandOwner::Operation(reader) = self.cx.operand(use_).owner else {
            return false;
        };
        matches!(
            GenericOp::from_id(self.cx.opcode(reader)),
            Some(GenericOp::And | GenericOp::Or | GenericOp::Xor)
        ) && matchers::value_type(self.cx, matchers::result_value(self.cx, reader))
            == LlvmType::Integer(1)
    }

    /// The flags of the `bt` that tests what `shifted_bit_by_count()` found; the bit is in CF.
    pub(super) fn bit_test_by_count(
        &mut self,
        block: crate::ir::BlockId,
        (source, count, bits): (ValueId, ValueId, u32),
    ) -> Result<ValueId> {
        self.bit_test(block, source, BitIndex::Value(count), bits)
    }

    /// Equality flags for a word compared with an extracted bit: BT; SBB $0 (Python
    /// `_isel_bit_equality`).
    ///
    /// BT puts the selected bit in CF. Subtracting that carry from the other word sets ZF exactly
    /// when they are equal, including words beyond 0/1. Its destructive result is dead; the
    /// ordinary tied operand models the needed copy when the original word remains live. Never
    /// memory BT: its register index addresses a bit string rather than wrapping in a word.
    fn bit_equality(
        &mut self,
        comparison: OperationId,
        first: ValueId,
        second: ValueId,
        bits: u32,
    ) -> Result<Option<ValueId>> {
        for (word, extracted) in [(first, second), (second, first)] {
            let Some((source, bit)) = self.private_extracted_bit(extracted, comparison, bits)
            else {
                continue;
            };
            if !self.flags_stay_in_block(comparison) {
                return Ok(None);
            }
            let block = self.parent(comparison);
            let carry = self.bit_test(block, source, bit, bits)?;
            let opcode = if bits == 32 { SBB32ri } else { SBB64ri32 };
            let builder = MachineBuilder::new(opcode, block)
                .reg("eflags", Input::Now(carry))
                .reg("src1", self.input_of(word))
                .imm("src2", 0);
            return Ok(Some(self.build(builder)?.result("eflags")));
        }
        Ok(None)
    }

    /// `bt` of the bit in `value`, which leaves it in CF. Always on a register.
    fn bit_test(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
        bit: BitIndex,
        bits: u32,
    ) -> Result<ValueId> {
        let register_bits = if bits <= 32 { 32 } else { 64 };
        let builder = match bit {
            BitIndex::Constant(index) => MachineBuilder::new(
                if register_bits == 64 {
                    BT64ri8
                } else {
                    BT32ri8
                },
                block,
            )
            .imm("src2", i128::from(index))
            .reg("src1", Input::Later(value)),
            BitIndex::Value(index) => {
                let index = self.strip_count_mask(index, bits, register_bits);
                MachineBuilder::new(if register_bits == 64 { BT64rr } else { BT32rr }, block)
                    .reg("src1", Input::Later(value))
                    .reg("src2", Input::Later(index))
            }
        };
        let built = self.build(builder)?;
        Ok(built.result("eflags"))
    }

    /// Drop count masks preserving all bits read by a full-width shift or `bt`.
    pub fn strip_count_mask(&self, count: ValueId, bits: u32, register_bits: u32) -> ValueId {
        if bits != register_bits {
            return count;
        }
        let mut count = count;
        loop {
            if matchers::matches(self.cx, count, &[GenericOp::Zext]) {
                let source = matchers::input_value(self.cx, count, 0);
                if self
                    .gpr_bits(source)
                    .map_or(true, |b| b < u32::BITS - (bits - 1).leading_zeros())
                {
                    break;
                }
                count = source;
                continue;
            }
            if !matchers::matches(self.cx, count, &[GenericOp::And]) {
                break;
            }
            let and = matchers::defining_op(self.cx, count).expect("an and");
            let inputs = matchers::data_inputs(self.cx, and);
            for (value, mask) in [(inputs[0], inputs[1]), (inputs[1], inputs[0])] {
                if let Some(constant) = self.immediate_simple(mask)
                    && constant & i128::from(bits - 1) == i128::from(bits - 1)
                {
                    return value;
                }
            }
            break;
        }
        count
    }

    /// The flags of `test value, mask` at `bits` from a narrower `test` that says the same.
    fn narrow_test(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
        mask: i128,
        bits: u32,
        ccode: CondCode,
        fold_loads: bool,
    ) -> Result<Option<ValueId>> {
        let mask = mask & ((1i128 << bits) - 1);
        if mask == 0 {
            return Ok(None);
        }
        let sign_used = SIGN_CONDITIONS.contains(&ccode);
        let (mut tested, mut tested_bits) = (value, bits);
        // The extension's load folds where the extension is, so it has to be in the block of
        // the `and`, which is the comparison's.
        if matchers::matches(self.cx, value, &[GenericOp::Zext])
            && self.cx.value(value).uses().len() == 1
        {
            let user = match self.cx.operand(self.cx.value(value).uses()[0]).owner {
                OperandOwner::Operation(user) => Some(user),
                OperandOwner::Edge(_) => None,
            };
            if let Some(user) = user
                && self.cx.value_block(value) == self.cx.operation(user).block
                && !self.value_map.contains_key(&value)
            {
                let source = matchers::input_value(self.cx, value, 0);
                let source_bits = self.gpr_bits(source)?;
                if matches!(source_bits, 8 | 16 | 32 | 64)
                    && mask >> source_bits == 0
                    && !(sign_used && (mask >> (source_bits - 1)) != 0)
                {
                    tested = source;
                    tested_bits = source_bits;
                }
            }
        }
        let matched = if fold_loads {
            self.match_load_address_operand(tested, &Fold::default())?
        } else {
            None
        };
        let low_byte = (mask & -mask).trailing_zeros() >> 3;
        let (width, low) = if (mask >> (8 * low_byte)) < 1 << 8
            && (low_byte == 0 || matched.is_some())
        {
            (8u32, 8 * low_byte)
        } else if mask >> 32 == 0 && (tested_bits == 64 || (tested_bits == 16 && matched.is_none()))
        {
            // Memory of 16 bits has no 32 to read, and loading it into a register would cost an
            // instruction for the prefix.
            (32, 0)
        } else {
            return Ok(None);
        };
        let top = low + width - 1;
        let keeps_sign = !sign_used
            || top == tested_bits - 1
            || (mask & (1i128 << top | 1i128 << (tested_bits - 1))) == 0;
        if (tested == value && width == bits) || !keeps_sign {
            return Ok(None);
        }
        let immediate = mask >> low;
        let operands = match matched {
            None if immediate == (1i128 << width) - 1 => FlagOperands {
                form: "rr",
                first: Some(tested),
                second: Some(tested),
                ..Default::default()
            },
            None => FlagOperands {
                form: "ri",
                first: Some(tested),
                immediate: Some(PropValue::Int(immediate)),
                ..Default::default()
            },
            Some((load, mut address)) => {
                let offset = i64::from(low >> 3);
                if offset != 0 {
                    let mut constant = address
                        .address
                        .take()
                        .unwrap_or_else(|| ConstantAddress::offset(0));
                    constant.offset += offset;
                    address.address = Some(constant);
                }
                FlagOperands {
                    form: "mi",
                    immediate: Some(PropValue::Int(immediate)),
                    load: Some(load),
                    address: Some(address),
                    ..Default::default()
                }
            }
        };
        Ok(Some(
            self.emit_flag_operation(block, true, width, operands)?,
        ))
    }

    // Comparisons.

    /// Whether every user of `comparison` is an instruction of its block.
    fn flags_stay_in_block(&self, comparison: OperationId) -> bool {
        let result = matchers::result_value(self.cx, comparison);
        let block = self.cx.operation(comparison).block;
        self.cx.value(result).uses().iter().all(|&u| {
            matches!(self.cx.operand(u).owner, OperandOwner::Operation(user) if self.cx.operation(user).block == block)
        })
    }

    /// Whether `use_` is a `zext` or `sext` that an addition or subtraction alone reads.
    fn carry_term_use(&self, use_: crate::ir::OperandId) -> bool {
        let OperandOwner::Operation(user) = self.cx.operand(use_).owner else {
            return false;
        };
        if !matches!(
            GenericOp::from_id(self.cx.opcode(user)),
            Some(GenericOp::Zext | GenericOp::Sext)
        ) {
            return false;
        }
        let result = matchers::result_value(self.cx, user);
        let uses = self.cx.value(result).uses();
        uses.len() == 1
            && matches!(self.cx.operand(uses[0]).owner, OperandOwner::Operation(consumer)
                if matches!(GenericOp::from_id(self.cx.opcode(consumer)), Some(GenericOp::Add | GenericOp::Sub | GenericOp::PtrAdd)))
    }

    /// Whether several users in its block read `comparison`: they share one selection of it.
    pub(super) fn shares_flags(&self, comparison: OperationId) -> bool {
        let result = matchers::result_value(self.cx, comparison);
        let uses = self.cx.value(result).uses();
        uses.len() > 1
            && self.flags_stay_in_block(comparison)
            && !uses.iter().any(|&u| self.carry_term_use(u))
    }

    /// The flags of an integer comparison and the condition to test them for.
    pub fn icmp_flags(
        &mut self,
        icmp: OperationId,
        local_flags: bool,
    ) -> Result<(CondCode, ValueId)> {
        if !self.shares_flags(icmp) {
            return self.select_icmp_flags(icmp, local_flags);
        }
        if let Some(&shared) = self.shared_flags.get(&icmp) {
            return Ok(shared);
        }
        let shared = self.select_icmp_flags(icmp, true)?;
        self.shared_flags.insert(icmp, shared);
        Ok(shared)
    }

    fn select_icmp_flags(
        &mut self,
        icmp: OperationId,
        local_flags: bool,
    ) -> Result<(CondCode, ValueId)> {
        let GenericProps::Compare(compare) = matchers::generic(self.cx, icmp).clone() else {
            return Err("a comparison without its predicate".into());
        };
        let inputs = matchers::data_inputs(self.cx, icmp);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        let bits = self.gpr_bits(lhs)?;
        if !(1..=64).contains(&bits) {
            return Err("Comparison width not supported".into());
        }
        let block = self.parent(icmp);
        let predicate =
            super::rmw::predicate_condition(compare.pred).ok_or("not an integer predicate")?;
        if !matches!(bits, 8 | 16 | 32 | 64) {
            // Odd-width values may contain arbitrary high bits. Extend both operands according
            // to the predicate before comparing registers.
            let comparison_bits = if bits <= 32 { 32 } else { 64 };
            let signed = matches!(
                compare.pred,
                crate::mir::generic::Predicate::Slt
                    | crate::mir::generic::Predicate::Sle
                    | crate::mir::generic::Predicate::Sgt
                    | crate::mir::generic::Predicate::Sge
            );
            let first = self.extended(block, lhs, bits, comparison_bits, signed)?;
            let second = self.extended(block, rhs, bits, comparison_bits, signed)?;
            let opcode = flag_opcode(false, comparison_bits, "rr")?;
            let builder = MachineBuilder::new(opcode, block)
                .reg("src1", Input::Now(first))
                .reg("src2", Input::Now(second));
            let built = self.build(builder)?;
            return Ok((predicate, built.result("eflags")));
        }
        // A constant on the left is not canonical LLVM, but legal: turn around.
        let mut ccode =
            if self.immediate_simple(lhs).is_some() && self.immediate_simple(rhs).is_none() {
                std::mem::swap(&mut lhs, &mut rhs);
                predicate.swapped().ok_or("no swapped condition")?
            } else {
                predicate
            };
        let mut compare_zero = self.is_zero(rhs);
        // `x > -1` is how LLVM spells `x >= 0`, which is a sign test.
        if ccode == CondCode::GREATER && self.is_all_ones(rhs, bits) {
            ccode = CondCode::GREATER_EQUAL;
            compare_zero = true;
        }
        let result = matchers::result_value(self.cx, icmp);
        let users = self.cx.value(result).uses().to_vec();
        let fold_loads = local_flags
            || (users.len() == 1
                && matches!(self.cx.operand(users[0]).owner, OperandOwner::Operation(user)
                    if self.cx.operation(user).block == self.cx.operation(icmp).block));

        if compare_zero {
            // Against zero, `test` and `cmp` leave the same flags, with OF clear.
            if ccode == CondCode::LESS {
                ccode = CondCode::SIGN;
            } else if ccode == CondCode::GREATER_EQUAL {
                ccode = CondCode::NOT_SIGN;
            }
            // A target intrinsic's boolean that is a SETcc of its flags, such as an SSE4.2 string
            // comparison's flag projection: those flags, with its condition or the opposite one.
            if (ccode == CondCode::EQUAL || ccode == CondCode::NOT_EQUAL)
                && matchers::matches(self.cx, lhs, &[GenericOp::BuiltinCall])
            {
                let selected = self.select_value_now(lhs)?;
                if let Some((mut condition, flags)) = setcc_source(self.cx, selected)
                    && !self.flags_pin_into_loop(lhs, block)
                {
                    if ccode == CondCode::EQUAL {
                        condition = CondCode(condition.0 ^ CondCode::NEGATED);
                    }
                    return Ok((condition, flags));
                }
            }
            if (ccode == CondCode::EQUAL || ccode == CondCode::NOT_EQUAL)
                && let Some(flags) = self.zero_test_flags(block, lhs)?
            {
                return Ok((ccode, flags));
            }
            // A value computed in memory only has no register to test.
            if let Some(flags) = self.read_modify_write_flags(lhs)? {
                return Ok((ccode, flags));
            }
            if (ccode == CondCode::EQUAL || ccode == CondCode::NOT_EQUAL)
                && fold_loads
                && matchers::matches(self.cx, lhs, &[GenericOp::Or])
                && let Some(flags) = self.halves_test(block, icmp, lhs, bits)?
            {
                return Ok((ccode, flags));
            }
            let lhs_and = matchers::matches(self.cx, lhs, &[GenericOp::And])
                && self.cx.value(lhs).uses().len() == 1
                && self.cx.value_block(lhs) == self.cx.value_block(result)
                && !self.value_map.contains_key(&lhs);
            if lhs_and && ZERO_SIGN.contains(&ccode) {
                let and = matchers::defining_op(self.cx, lhs).expect("an and");
                if self.policy.reuse_flags
                    && self.bmi_and_idiom(and, bits)
                    && let Some(flags) = self.reuse_flags(lhs, bits, ccode, false)?
                {
                    // ANDN, BLSR or BLSI sets ZF and SF as the TEST of the AND's operands would,
                    // in one instruction instead of two.
                    return Ok((ccode, flags));
                }
            }
            if lhs_and {
                let and = matchers::defining_op(self.cx, lhs).expect("an and");
                let bit_test = if ccode == CondCode::EQUAL || ccode == CondCode::NOT_EQUAL {
                    self.match_bit_test(and, bits)
                } else {
                    None
                };
                if let Some((value, bit)) = bit_test {
                    // The bit lands in CF: clear for equal to zero, set otherwise.
                    let ccode = if ccode == CondCode::EQUAL {
                        CondCode::ABOVE_EQUAL
                    } else {
                        CondCode::BELOW
                    };
                    return Ok((ccode, self.bit_test(block, value, bit, bits)?));
                }
                let and_inputs = matchers::data_inputs(self.cx, and);
                let (mut first, mut second) = (and_inputs[0], and_inputs[1]);
                if self.immediate_simple(first).is_some() {
                    std::mem::swap(&mut first, &mut second);
                }
                if let Some(mask) = self.immediate_simple(second)
                    && let Some(flags) =
                        self.narrow_test(block, first, mask, bits, ccode, fold_loads)?
                {
                    return Ok((ccode, flags));
                }
                let operands = self.match_flag_operands(first, second, bits, fold_loads, true)?;
                return Ok((
                    ccode,
                    self.emit_flag_operation(block, true, bits, operands)?,
                ));
            }
            if self.policy.reuse_flags
                && (bits == 32 || bits == 64)
                && matchers::matches(
                    self.cx,
                    lhs,
                    &[
                        GenericOp::Add,
                        GenericOp::Sub,
                        GenericOp::And,
                        GenericOp::Or,
                        GenericOp::Xor,
                        GenericOp::Shl,
                        GenericOp::Lshr,
                        GenericOp::Ashr,
                    ],
                )
                && let Some(flags) = self.reuse_flags(lhs, bits, ccode, false)?
            {
                return Ok((ccode, flags));
            }
            if fold_loads
                && let Some((load, address)) =
                    self.match_load_address_operand(lhs, &Fold::default())?
            {
                let operands = FlagOperands {
                    form: "mi",
                    immediate: Some(PropValue::Int(0)),
                    load: Some(load),
                    address: Some(address),
                    ..Default::default()
                };
                return Ok((
                    ccode,
                    self.emit_flag_operation(block, false, bits, operands)?,
                ));
            }
            let operands = FlagOperands {
                form: "rr",
                first: Some(lhs),
                second: Some(lhs),
                ..Default::default()
            };
            return Ok((
                ccode,
                self.emit_flag_operation(block, true, bits, operands)?,
            ));
        }

        if bits == 16
            && self.policy.promote_imm16_compares
            && let Some(flags) = {
                let immediate = self.immediate(rhs, 16);
                self.promoted_compare(block, lhs, immediate, ccode, fold_loads)?
            }
        {
            return Ok((ccode, flags));
        }
        if self.policy.reuse_flags
            && (bits == 32 || bits == 64)
            && let Some(carried) = self.add_carry_flags(lhs, rhs, ccode, bits)?
        {
            return Ok(carried);
        }
        if (ccode == CondCode::EQUAL || ccode == CondCode::NOT_EQUAL)
            && fold_loads
            && self.is_all_ones(rhs, bits)
            && matchers::matches(self.cx, lhs, &[GenericOp::And])
            && let Some(flags) = self.halves_test(block, icmp, lhs, bits)?
        {
            return Ok((ccode, flags));
        }
        if (ccode == CondCode::EQUAL || ccode == CondCode::NOT_EQUAL)
            && let Some(flags) = self.bit_equality(icmp, lhs, rhs, bits)?
        {
            return Ok((ccode, flags));
        }
        if (ccode == CondCode::EQUAL || ccode == CondCode::NOT_EQUAL)
            && let Some(flags) = self.subset_test(block, icmp, lhs, rhs, bits)?
        {
            return Ok((ccode, flags));
        }
        if bits == 64
            && (ccode == CondCode::BELOW || ccode == CondCode::ABOVE_EQUAL)
            && let [user] = users[..]
            && let OperandOwner::Operation(user) = self.cx.operand(user).owner
            && self.cx.opcode(user) == GenericOp::Br.id()
            && self.cx.operation(user).block == self.cx.operation(icmp).block
            && let Some(flags) = self.shifted_threshold(block, lhs, rhs)?
        {
            return Ok((ccode, flags));
        }
        let operands = self.match_flag_operands(lhs, rhs, bits, fold_loads, false)?;
        Ok((
            ccode,
            self.emit_flag_operation(block, false, bits, operands)?,
        ))
    }

    /// For a strict unsigned threshold C divisible by 2**s, compare x >> s against C >> s (Python
    /// `_isel_shifted_threshold`). Bits below s cannot change which side of the threshold x is
    /// on. Keep the immediate form instead of materializing a large constant, as LLVM does for
    /// aligned radix thresholds.
    fn shifted_threshold(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
        threshold: ValueId,
    ) -> Result<Option<ValueId>> {
        let Some(constant) = matchers::int_constant(self.cx, threshold).cloned() else {
            return Ok(None);
        };
        if self.compare_immediate(threshold, 64).is_some()
            || self.cx.value(threshold).uses().len() != 1
        {
            return Ok(None);
        }
        let unsigned: num_bigint::BigInt = constant & ((num_bigint::BigInt::from(1) << 64) - 1);
        let unsigned = num_traits::ToPrimitive::to_u64(&unsigned).expect("64 bits");
        let shift = unsigned.trailing_zeros();
        let scaled = unsigned >> shift;
        if scaled >= 1 << 31
            || self
                .match_load_address_operand(value, &super::fold::Fold::default())?
                .is_some()
        {
            // A register shift would lose an otherwise folded memory compare.
            return Ok(None);
        }
        let input = self.input_of(value);
        let shifted = self
            .build(
                MachineBuilder::new(SHR64ri, block)
                    .reg("src1", input)
                    .imm("src2", i128::from(shift)),
            )?
            .result("dst");
        let compare = self.build(
            MachineBuilder::new(flag_opcode(false, 64, "ri")?, block)
                .reg("src1", Input::Now(shifted))
                .imm("src2", i128::from(scaled)),
        )?;
        Ok(Some(compare.result("eflags")))
    }

    // Conditions, branches and booleans.

    /// Whether the register of the i1 `value` holds 0 or 1 in its low byte: a compare's `setcc`,
    /// a constant, a load, and logic and selects of such values.
    pub fn zero_or_one(&self, value: ValueId, depth: u32) -> bool {
        if matchers::int_constant(self.cx, value).is_some() {
            return true;
        }
        let Some(owner) = matchers::defining_op(self.cx, value) else {
            return false;
        };
        if depth > 4 {
            return false;
        }
        match GenericOp::from_id(self.cx.opcode(owner)) {
            Some(GenericOp::Icmp | GenericOp::Fcmp | GenericOp::Load) => true,
            Some(GenericOp::Trunc) => {
                // `trunc nuw` promises a source of 0 or 1, and a source known to be one (a bool
                // loaded with range [0,2), a zext of i1) keeps the bits above bit 0 clear too:
                // `test r, r` as LLVM, not `test $1`. Only for a source of a byte or more: the
                // carrier of a narrower one may hold other bits in the rest of its low byte.
                if matchers::value_type(self.cx, value) == LlvmType::Integer(1)
                    && self.shifted_bit_by_count(value).is_some()
                    && !self.bit_read_by_logic(value)
                {
                    return true; // `bt; setb` (`select_trunc()`)
                }
                let source = matchers::data_inputs(self.cx, owner)[0];
                let nuw = match matchers::generic(self.cx, owner) {
                    GenericProps::Cast(record) => {
                        record.flags.0 & crate::isel::simplify::context::FLAG_NUW != 0
                    }
                    _ => false,
                };
                matchers::integer_bits(self.cx, source) >= 8
                    && (nuw || self.integer_zero_or_one(source, depth + 1))
            }
            // One clean operand clears the bits above bit 0.
            Some(GenericOp::And) => matchers::data_inputs(self.cx, owner)
                .into_iter()
                .any(|v| self.zero_or_one(v, depth + 1)),
            Some(GenericOp::Freeze | GenericOp::Or | GenericOp::Xor) => {
                matchers::data_inputs(self.cx, owner)
                    .into_iter()
                    .all(|v| self.zero_or_one(v, depth + 1))
            }
            Some(GenericOp::Select) => {
                let inputs = if let Some((_, first, second)) =
                    crate::isel::branch_conditions::logical_parts(self.cx, value)
                {
                    vec![first, second]
                } else {
                    matchers::data_inputs(self.cx, owner)[1..].to_vec()
                };
                inputs.into_iter().all(|v| self.zero_or_one(v, depth + 1))
            }
            _ => false,
        }
    }

    /// Whether the integer `value` is 0 or 1: a load or result with range metadata within [0,2),
    /// a zext of such a value or of a 0/1 boolean, or an integer whose bounds say so.
    fn integer_zero_or_one(&self, value: ValueId, depth: u32) -> bool {
        let Some(owner) = matchers::defining_op(self.cx, value) else {
            return false;
        };
        if depth > 4 {
            return false;
        }
        if let Some(ranges) = matchers::range_bounds(self.cx, owner)
            && !ranges.is_empty()
            && ranges
                .chunks(2)
                .all(|pair| 0 <= pair[0] && pair[0] < pair[1] && pair[1] <= 2)
        {
            return true;
        }
        if GenericOp::from_id(self.cx.opcode(owner)) == Some(GenericOp::Zext) {
            let source = matchers::data_inputs(self.cx, owner)[0];
            if matchers::value_type(self.cx, source) == LlvmType::Integer(1) {
                return self.zero_or_one(source, depth + 1);
            }
            return self.integer_zero_or_one(source, depth + 1);
        }
        crate::isel::generic_analysis::bounds::unsigned_upper_bound(self.cx, value) <= 1
    }

    /// The flags of `bt`: the carry flag holds the tested bit.
    pub(super) fn bit_test_flags(
        &mut self,
        test: OperationId,
        block: crate::ir::BlockId,
    ) -> Result<ValueId> {
        let inputs = matchers::data_inputs(self.cx, test);
        if inputs.len() != 2 {
            return Err("a bit test of two operands".into());
        }
        let bits = self.gpr_bits(inputs[0])?;
        let opcode = match bits {
            32 => BT32rr,
            64 => BT64rr,
            _ => return Err("a bit test of 32 or 64 bits".into()),
        };
        let (first, second) = (self.input_of(inputs[0]), self.input_of(inputs[1]));
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .reg("src1", first)
                .reg("src2", second),
        )?;
        Ok(built.result("eflags"))
    }

    pub(super) fn select_bit_test(&mut self, test: OperationId) -> Result<Selected> {
        let block = self.parent(test);
        let flags = self.bit_test_flags(test, block)?;
        Ok(Selected::Value(self.setcc(
            block,
            flags,
            CondCode::BELOW,
        )?))
    }

    /// The condition and flags that decide an i1 `value` (Python's `_isel_condition`).
    pub fn condition(
        &mut self,
        value: ValueId,
        block: crate::ir::BlockId,
    ) -> Result<(CondCode, ValueId)> {
        let mut value = value;
        // A private freeze of a comparison needs no boolean materialization: the machine
        // comparison chooses concrete flags even for a poison input. The comparison may have other
        // users: they need not see the frozen bits. A byte `and`/`or`/`xor` of booleans (the branch
        // split's conditions) likewise leaves concrete flags for the branch below.
        if matchers::matches(self.cx, value, &[GenericOp::Freeze])
            && self.cx.value(value).uses().len() == 1
        {
            let inner = matchers::input_value(self.cx, value, 0);
            if matchers::matches(self.cx, inner, &[GenericOp::Icmp, GenericOp::Fcmp])
                || matchers::matches(
                    self.cx,
                    inner,
                    &[GenericOp::And, GenericOp::Or, GenericOp::Xor],
                )
                || crate::isel::branch_conditions::logical_parts(self.cx, inner).is_some()
                || self.private_shifted_bit(inner).is_some()
                || self.shifted_bit_by_count(inner).is_some()
            {
                value = inner;
            }
        }
        let value_block = |cx: &crate::mir::Context, value: ValueId| match cx.value(value).owner {
            ValueProducer::Operation(op) => cx.operation(op).block,
            ValueProducer::Block(block) => Some(block),
        };
        if matchers::value_type(self.cx, value) == LlvmType::Integer(1)
            && let Some(comparison) = self.complement(value, 1)
            && matchers::matches(self.cx, comparison, &[GenericOp::Icmp, GenericOp::Fcmp])
            && value_block(self.cx, comparison) == value_block(self.cx, value)
            && let Some(compare) = matchers::defining_op(self.cx, comparison)
            && self.parent(compare) == block
        {
            // Keep a private inverted comparison on flags. A split condition can leave this XOR
            // in front of a branch, even when the original comparison alone would select directly
            // to a Jcc.
            let (condition, flags) = self.condition(comparison, block)?;
            return Ok((CondCode(condition.0 ^ CondCode::NEGATED), flags));
        }
        if matchers::matches(self.cx, value, &[GenericOp::BitTest]) {
            let test = matchers::defining_op(self.cx, value).expect("a bit test");
            return Ok((CondCode::BELOW, self.bit_test_flags(test, block)?));
        }
        if matchers::matches(self.cx, value, &[GenericOp::WideCompare])
            && let Some(compare) = matchers::defining_op(self.cx, value)
            && self.flags_stay_in_block(compare)
        {
            return self.wide_compare_flags(compare, block);
        }
        if matchers::matches(self.cx, value, &[GenericOp::Icmp]) {
            let icmp = matchers::defining_op(self.cx, value).expect("a comparison");
            return self.icmp_flags(icmp, false);
        }
        if matchers::matches(self.cx, value, &[GenericOp::Fcmp]) {
            let fcmp = matchers::defining_op(self.cx, value).expect("a comparison");
            if self.fcmp_uses_flags(fcmp) {
                // Branch or move on the flags rather than on a byte made of them; a condition
                // that also needs the parity flag becomes two instructions.
                return self.fcmp_condition_flags(fcmp);
            }
        }
        if matchers::value_type(self.cx, value) != LlvmType::Integer(1) {
            return Err("Expected a scalar i1 condition".into());
        }
        if matchers::matches(self.cx, value, &[GenericOp::ExtractValue]) {
            // The overflow bit of `with.overflow` arithmetic is a SETcc of its flags: read those
            // with its condition, `cmovo` on the `add` rather than `seto`, `test` and `cmovne`.
            let selected = self.select_value_now(value)?;
            if let Some(setcc) = setcc_source(self.cx, selected)
                && !self.flags_pin_into_loop(value, block)
            {
                return Ok(setcc);
            }
        }
        if matchers::data_uses(self.cx, value).len() == 1
            && let Some(by_count) = self.shifted_bit_by_count(value)
        {
            // `trunc i1 (x >> n)` is bit n of x, in CF after `bt` as for the spelling
            // `(x >> n) & 1 != 0`, also where `trunc nuw` says the shift is 0 or 1.
            return Ok((CondCode::BELOW, self.bit_test_by_count(block, by_count)?));
        }
        if !self.zero_or_one(value, 0) {
            if let Some((source, bit, bits)) = self.private_shifted_bit(value) {
                // `trunc i1 (x >> n)` is bit n of x: a `test` of its mask where an immediate
                // holds that, which fuses with the branch, and `bt` otherwise, which leaves the
                // bit in CF (LowerAndToBT).
                if bit < 32 {
                    let mut flags = self.narrow_test(
                        block,
                        source,
                        1i128 << bit,
                        bits,
                        CondCode::NOT_EQUAL,
                        false,
                    )?;
                    if flags.is_none() && bits == 32 {
                        let operands = FlagOperands {
                            form: "ri",
                            first: Some(source),
                            immediate: Some(PropValue::Int(1i128 << bit)),
                            ..Default::default()
                        };
                        flags = Some(self.emit_flag_operation(block, true, bits, operands)?);
                    }
                    if let Some(flags) = flags {
                        return Ok((CondCode::NOT_EQUAL, flags));
                    }
                }
                return Ok((
                    CondCode::BELOW,
                    self.bit_test(block, source, BitIndex::Constant(bit), bits)?,
                ));
            }
            // Only bit 0 holds the boolean.
            let operands = FlagOperands {
                form: "ri",
                first: Some(value),
                immediate: Some(PropValue::Int(1)),
                ..Default::default()
            };
            return Ok((
                CondCode::NOT_EQUAL,
                self.emit_flag_operation(block, true, 8, operands)?,
            ));
        }
        if matchers::matches(
            self.cx,
            value,
            &[GenericOp::And, GenericOp::Or, GenericOp::Xor],
        ) || crate::isel::branch_conditions::logical_parts(self.cx, value).is_some()
        {
            // A byte `and`/`or`/`xor` leaves the flags `test` would.
            if let Some(selected) = self.select_value_now(value)?
                && let crate::ir::ValueProducer::Operation(producer) = self.cx.value(selected).owner
                && let Some(opcode) = crate::x86::select::memory_opcode(self.cx, producer)
                && matches!(opcode, AND8rr | AND8ri | OR8rr | OR8ri | XOR8rr | XOR8ri)
                && self.cx.operation(producer).results().first() == Some(&selected)
                && !self.flags_pin_into_loop(value, block)
            {
                let flags = *self
                    .cx
                    .operation(producer)
                    .results()
                    .last()
                    .expect("a result");
                return Ok((CondCode::NOT_EQUAL, flags));
            }
        }
        let built = self.build(
            MachineBuilder::new(TEST8rr, block)
                .reg("src1", Input::Later(value))
                .reg("src2", Input::Later(value)),
        )?;
        Ok((CondCode::NOT_EQUAL, built.result("eflags")))
    }

    /// The `setcc` alone: 0 or 1 in the low byte, the rest unspecified.
    pub fn setcc_byte(
        &mut self,
        block: crate::ir::BlockId,
        flags: ValueId,
        condition: CondCode,
    ) -> Result<ValueId> {
        let builder = MachineBuilder::new(SETCCr, block)
            .cond("cond", condition)
            .reg("eflags", flags);
        Ok(self.build(builder)?.result("dst"))
    }

    /// A boolean register: `setcc`, zero-extended.
    pub fn setcc(
        &mut self,
        block: crate::ir::BlockId,
        flags: ValueId,
        condition: CondCode,
    ) -> Result<ValueId> {
        if condition.needs_parity() {
            let (rest, parity, both) = super::fcmp::parity_parts(condition);
            let first = self.setcc(block, flags, rest)?;
            let second = self.setcc(block, flags, parity)?;
            let opcode = if both { AND32rr } else { OR32rr };
            let built = self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", Input::Now(first))
                    .reg("src2", Input::Now(second)),
            )?;
            return Ok(built.result("dst"));
        }
        let byte = self.setcc_byte(block, flags, condition)?;
        let built = self.build(MachineBuilder::new(MOVZX32rr8, block).reg("src", byte))?;
        Ok(built.result("dst"))
    }

    /// Whether every reader of boolean `value` looks at its low byte only.
    pub fn byte_boolean(&self, value: ValueId, depth: u32) -> bool {
        if matchers::value_type(self.cx, value) != LlvmType::Integer(1) {
            return false;
        }
        let uses = self.cx.value(value).uses();
        for &use_ in uses {
            let OperandOwner::Operation(user) = self.cx.operand(use_).owner else {
                return false;
            };
            let number = self
                .cx
                .operation(user)
                .operands()
                .iter()
                .position(|&o| o == use_);
            let op = GenericOp::from_id(self.cx.opcode(user));
            let result = self.cx.operation(user).results().first().copied();
            if op == Some(GenericOp::Br) {
                continue;
            }
            if op == Some(GenericOp::Select)
                && number == Some(0)
                && result.is_some_and(|r| matchers::value_type(self.cx, r) != LlvmType::Integer(1))
            {
                continue;
            }
            // A freeze selects to its operand, so its readers are this value's: the branch split
            // freezes each condition it tests.
            let boolean_logic = matches!(
                op,
                Some(GenericOp::And | GenericOp::Or | GenericOp::Xor | GenericOp::Freeze)
            );
            let logical_select = op == Some(GenericOp::Select)
                && result.is_some_and(|r| {
                    crate::isel::branch_conditions::logical_parts(self.cx, r).is_some()
                });
            if (boolean_logic || logical_select)
                && depth > 0
                && result.is_some_and(|r| self.byte_boolean(r, depth - 1))
            {
                continue;
            }
            return false;
        }
        !uses.is_empty()
    }

    /// A select of integers: logic on booleans, else a conditional move (Python's
    /// `_isel_select`). Floating-point selects have a rule of their own, not selected yet.
    pub(super) fn select_select(&mut self, operation: OperationId) -> Result<Selected> {
        self.refuse_special_types(operation)?;
        let result = matchers::result_value(self.cx, operation);
        let floating = matches!(
            matchers::value_type(self.cx, result),
            LlvmType::Float | LlvmType::Double
        );
        if floating && let Some(selected) = self.select_fp_select(operation)? {
            return Ok(selected);
        }
        let block = self.parent(operation);
        if let Some((is_and, first, second)) =
            crate::isel::branch_conditions::logical_parts(self.cx, result)
        {
            // `select a, b, false` and `select a, true, b` differ from `and`/`or` only where b
            // is poison, which machine code does not have.
            let byte = self.byte_boolean(result, 8);
            let opcode = match (is_and, byte) {
                (true, false) => AND32rr,
                (false, false) => OR32rr,
                (true, true) => AND8rr,
                (false, true) => OR8rr,
            };
            let built = self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", Input::Later(first))
                    .reg("src2", Input::Later(second)),
            )?;
            return Ok(Selected::Value(built.result("dst")));
        }
        let inputs = matchers::data_inputs(self.cx, operation);
        let (condition, true_value, false_value) = (inputs[0], inputs[1], inputs[2]);
        let (ccode, eflags) = self.condition(condition, block)?;
        let bits = if floating {
            if matchers::value_type(self.cx, result) == LlvmType::Float {
                32
            } else {
                64
            }
        } else {
            self.gpr_bits(result)?
        };
        if bits > 64 {
            return Err("Unsupported select width".into());
        }
        let opcode = if bits > 32 { CMOV64rr } else { CMOV32rr };
        let (mut false_bits, mut true_bits) = (None, None);
        if floating {
            let to_int = if bits == 32 {
                MOVPDI2DIrr
            } else {
                MOVPQIto64rr
            };
            // Each arm's bits; a constant's as an immediate.
            false_bits = Some(self.float_in_gpr(block, to_int, false_value, bits)?);
            true_bits = Some(self.float_in_gpr(block, to_int, true_value, bits)?);
        }
        let selected = if ccode.needs_parity() {
            // Move on the other flags, then once more for an unordered pair: to the false value
            // where the condition wants PF=0, to the true one where PF=1 is enough.
            let (false_now, true_now) = if floating {
                (false_bits.expect("bits"), true_bits.expect("bits"))
            } else {
                (
                    self.select_value_now(false_value)?
                        .ok_or("cannot select the false value")?,
                    self.select_value_now(true_value)?
                        .ok_or("cannot select the true value")?,
                )
            };
            let (rest, _parity, both) = super::fcmp::parity_parts(ccode);
            let first = self.cmov(opcode, block, eflags, rest, false_now, true_now)?;
            let unordered = if both { false_now } else { true_now };
            self.cmov(opcode, block, eflags, CondCode(0x1A), first, unordered)?
        } else {
            let mut builder = MachineBuilder::new(opcode, block)
                .cond("cond", ccode)
                .reg("eflags", eflags);
            builder = if floating {
                builder
                    .reg("src1", Input::Now(false_bits.expect("bits")))
                    .reg("src2", Input::Now(true_bits.expect("bits")))
            } else {
                builder
                    .reg("src1", Input::Later(false_value))
                    .reg("src2", Input::Later(true_value))
            };
            let built = self.build(builder)?;
            // What the select knew of its condition goes with the move, for the branch cmov
            // conversion may make of it.
            if let GenericProps::Select(hints) = matchers::generic(self.cx, operation).clone() {
                let move_ = built.op;
                let properties = self
                    .cx
                    .properties_mut::<crate::mir::OperationProperties>(move_)
                    .expect("MIR properties");
                let (probabilities, profiled) =
                    crate::x86::operands::select_hints_mut(properties.fields_mut())
                        .expect("a conditional move has select hints");
                *profiled = hints.profiled && hints.probabilities.is_some();
                *probabilities = hints
                    .probabilities
                    .map(|p| p.iter().map(|&x| x as u32).collect());
                *crate::x86::operands::unpredictable_mut(properties.fields_mut())
                    .expect("a conditional move has select hints") = hints.unpredictable;
            }
            built.result("dst")
        };
        if floating {
            let to_fp = if bits == 32 {
                MOVDI2PDIrr
            } else {
                MOV64toPQIrr
            };
            return Ok(Selected::Value(self.register_move(block, to_fp, selected)?));
        }
        Ok(Selected::Value(selected))
    }

    pub(super) fn select_icmp(&mut self, icmp: OperationId) -> Result<Selected> {
        self.refuse_special_types(icmp)?;
        let (condition, flags) = self.icmp_flags(icmp, true)?;
        let block = self.parent(icmp);
        let result = matchers::result_value(self.cx, icmp);
        if self.byte_boolean(result, 8) {
            return Ok(Selected::Value(self.setcc_byte(block, flags, condition)?));
        }
        Ok(Selected::Value(self.setcc(block, flags, condition)?))
    }
}

/// The index of a bit to test: a constant or a value.
#[derive(Clone, Copy, Debug)]
pub enum BitIndex {
    Constant(u32),
    Value(ValueId),
}

/// The condition and flags of the SETcc that `value`, a selected boolean, zero-extends
/// (`setcc`), or none (Python `_setcc_source`).
fn setcc_source(cx: &crate::mir::Context, value: Option<ValueId>) -> Option<(CondCode, ValueId)> {
    use crate::x86::extension_analysis::{opcode_of, property};
    let crate::ir::ValueProducer::Operation(extend) = cx.value(value?).owner else {
        return None;
    };
    if opcode_of(cx, extend) != Some(MOVZX32rr8) {
        return None;
    }
    let byte = crate::x86::access::operand_value(cx, extend, 0);
    let crate::ir::ValueProducer::Operation(setcc) = cx.value(byte).owner else {
        return None;
    };
    if opcode_of(cx, setcc) != Some(SETCCr) {
        return None;
    }
    let Some(crate::x86::operands::PropValue::Cond(condition)) = property(cx, setcc, "cond") else {
        return None;
    };
    Some((*condition, crate::x86::access::operand_value(cx, setcc, 0)))
}
