//! Select the SSE and AVX target intrinsics of `simd_intrinsic()` (`x86/simd_intrinsics.rs`),
//! one instruction each (Python's `_isel_simd.py`).
//!
//! `llvm.x86.avx2.packuswb(a, b)` is `vpackuswb b, a, dst`: the 128-bit instruction of the
//! table, or its YMM form for an intrinsic of 256 bits. A load of the second operand that only
//! the call reads is the memory operand where the instruction has one (`PACKED_MEMORY_FORMS`).
//! An i32 shift count that is not a constant moves into an XMM register (`movd`), as in LLVM;
//! PTEST and VTESTPS/PD give the condition of their flags as an i32, whose compare a branch or
//! select reads as those flags.
use super::vectors::{vector_bits, vector_shape};
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, LlvmType};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::{FeatureAVX, FeatureAVXNECONVERT, FeatureAVXVNNI};
use crate::x86::instructions::*;
use crate::x86::simd_intrinsics::{SimdIntrinsic, SimdKind, evex_forms, simd_intrinsic};

/// The VEX form that AVX-NE-CONVERT has of the intrinsic `name`.
fn vex_form(name: &str) -> Option<Opcode> {
    match name {
        "llvm.x86.vcvtneps2bf16128" => Some(VCVTNEPS2BF16rr),
        "llvm.x86.vcvtneps2bf16256" => Some(VCVTNEPS2BF16Yrr),
        _ => None,
    }
}

fn no_rounding(name: &str, mode: Option<i64>) -> String {
    let mode = mode.map_or("None".into(), |mode| mode.to_string());
    format!("{name} has no form of rounding control {mode}")
}

/// Whether a shift by an XMM count is an EVEX instruction itself, not one with a VEX form.
fn evex_shift(op: Opcode) -> bool {
    op.name().contains('Z')
}

/// Rounding controls: the mode of MXCSR, and the bit that suppresses exceptions, which the bits of
/// a rounding come with.
const CURRENT: i64 = 4;
const SUPPRESS: i64 = 8;

/// Whether `op` does what rounding control `mode` says: nothing, to suppress exceptions, with the
/// current mode named beside it or not, or to round as well.
fn rounds(op: Opcode, mode: Option<i64>) -> bool {
    match mode {
        Some(CURRENT) => true,
        Some(mode) if has_rounding(op) => (SUPPRESS..=SUPPRESS + 3).contains(&mode),
        Some(mode) => mode == SUPPRESS || mode == SUPPRESS | CURRENT,
        None => false,
    }
}

fn has_rounding(op: Opcode) -> bool {
    let mut operands = op.info().operands().iter();
    operands.any(|spec| matches!(spec, OperandSpec::Immediate { rounding: true, .. }))
}

/// The operands of `op` that are data, in order, the pass-through `src0` not among them.
fn source_names(op: Opcode) -> Vec<&'static str> {
    ["src", "src1", "src2", "src3"]
        .into_iter()
        .filter(|&wanted| {
            op.info().operands().iter().any(|spec| {
                matches!(spec, OperandSpec::ReadRegister { name, .. }
                    | OperandSpec::Address { name, .. } if *name == wanted)
            })
        })
        .collect()
}

/// The immediate operand of `op`, the rounding aside.
fn immediate_name(op: Opcode) -> Option<&'static str> {
    ["src2", "src3", "src4"].into_iter().find(|&wanted| {
        op.info()
            .operands()
            .iter()
            .any(|spec| matches!(spec, OperandSpec::Immediate { name, .. } if *name == wanted))
    })
}

fn has_passthrough(op: Opcode) -> bool {
    op.info()
        .operands()
        .iter()
        .any(|spec| matches!(spec, OperandSpec::ReadRegister { name: "src0", .. }))
}

/// An EVEX instruction to make: `op`, or its `memory` form where the last source is a load that only
/// the call reads, its immediate and rounding control, the integer of a write mask with its lanes
/// and the pass-through.
struct Evex {
    op: Opcode,
    memory: Option<Opcode>,
    immediate: Option<i128>,
    mode: i64,
    mask: Option<(ValueId, u32)>,
    passthrough: Option<ValueId>,
}

impl Evex {
    fn new(op: Opcode) -> Self {
        Self {
            op,
            memory: None,
            immediate: None,
            mode: CURRENT,
            mask: None,
            passthrough: None,
        }
    }
}

/// The forms of the shifts by an XMM count that take an immediate count.
fn immediate_form(opcode: Opcode) -> Opcode {
    match opcode {
        PSLLWrr => PSLLWri,
        PSLLDrr => PSLLDri,
        PSLLQrr => PSLLQri,
        PSRLWrr => PSRLWri,
        PSRLDrr => PSRLDri,
        PSRLQrr => PSRLQri,
        PSRAWrr => PSRAWri,
        PSRADrr => PSRADri,
        _ => unreachable!("a shift by an XMM count"),
    }
}

impl Selector<'_> {
    /// The entry of the intrinsic `name` that `call` calls, and its instruction.
    fn check_simd(
        &self,
        call: OperationId,
        name: &str,
    ) -> Result<(&'static SimdIntrinsic, Opcode)> {
        let intrinsic = simd_intrinsic(name).ok_or("not a SIMD intrinsic")?;
        let features = &self.policy.features;
        let mut op = intrinsic.op;
        let mut supported = intrinsic.supported(features);
        if !supported && let Some(vex) = vex_form(name) {
            op = vex;
            supported = features.contains(FeatureAVXNECONVERT);
        }
        if let Some(vex) = intrinsic.vnni_vex
            && features.contains(FeatureAVXVNNI)
        {
            op = vex;
            supported = true;
        }
        if !supported {
            return Err(format!(
                "{name} requires the {} target feature",
                intrinsic.spelling
            ));
        }
        let function_type = matchers::call_view(self.cx, call).map(|view| view.function_type);
        let signature = match function_type {
            Some(crate::mir::Type::Llvm(text)) => match LlvmType::from_mir_text(text) {
                LlvmType::Function {
                    result, variadic, ..
                } => Some((*result, variadic)),
                _ => None,
            },
            _ => None,
        };
        let arguments: Vec<LlvmType> = matchers::call_arguments(self.cx, call)
            .into_iter()
            .map(|argument| matchers::value_type(self.cx, argument))
            .collect();
        // At the register boundary the LLVM 21 dword spelling is a bitcast to the byte/word
        // spelling. No lane operation or register move is needed.
        if signature != Some((intrinsic.result.clone(), false))
            || (arguments != intrinsic.arguments
                && intrinsic.legacy_arguments.as_ref() != Some(&arguments))
        {
            return Err(format!("Invalid signature for {name}"));
        }
        Ok((intrinsic, op))
    }

    /// `op` of the `sources` in this order, the first of three the one it overwrites. A load of the
    /// last that only `call` reads, maybe as other lanes (`bfloat` ones load as their bits), is the
    /// memory operand.
    fn simd_direct(
        &mut self,
        call: OperationId,
        op: Opcode,
        sources: &[ValueId],
    ) -> Result<ValueId> {
        let block = self.parent(call);
        let (&source, registers) = sources.split_last().expect("sources");
        let mut last = source;
        while matchers::matches(self.cx, last, &[GenericOp::Bitcast])
            && self.cx.value(last).uses().len() == 1
            && !self.value_map.contains_key(&last)
        {
            last = matchers::input_value(self.cx, last, 0);
        }
        let mut inputs = registers.to_vec();
        inputs.push(last);
        let fold = super::fold::Fold {
            hoist_consumer: Some(call),
            hoist_inputs: Some(inputs),
            ..super::fold::Fold::default()
        };
        let memory = memory_form(op);
        let found = match memory {
            Some(_) => self.foldable_vector_load_with(last, &fold)?,
            None => None,
        };
        let (Some(memory), Some((load, address))) = (memory, found) else {
            let mut builder = MachineBuilder::new(op, block);
            let specs = source_names(op);
            assert_eq!(specs.len(), sources.len());
            for (&spec, &value) in specs.iter().zip(sources) {
                builder = builder.reg(spec, self.vector_input(value));
            }
            return Ok(self.build(builder)?.result("dst"));
        };
        let state = self.state_input(load);
        let mut builder = MachineBuilder::new(memory, block).state(Input::Later(state));
        let specs = source_names(memory);
        assert_eq!(specs.len(), sources.len());
        for (&spec, &value) in specs.iter().zip(registers) {
            builder = builder.reg(spec, self.vector_input(value));
        }
        let builder = self.with_address(builder, specs[registers.len()], &address, false)?;
        let built = self.build(builder)?;
        self.map_state(
            load,
            Selected::Value(built.state().expect("the memory form's state")),
        );
        Ok(built.result("dst"))
    }

    fn rounding_control(&self, control: ValueId) -> Option<i64> {
        matchers::int_constant(self.cx, control).and_then(num_traits::ToPrimitive::to_i64)
    }

    /// An EVEX instruction, plain where the mask has all lanes, under the mask otherwise, merging or,
    /// for a pass-through of zeros, zeroing; with suppressed exceptions or a rounding from registers
    /// only. VFIXUPIMM has no pass-through of its own: the source it overwrites is that.
    fn simd_masked_evex(
        &mut self,
        call: OperationId,
        name: &str,
        intrinsic: &SimdIntrinsic,
        arguments: &[ValueId],
    ) -> Result<ValueId> {
        let forms = evex_forms(intrinsic);
        let (sources, tail) = arguments.split_at(source_names(forms.plain).len());
        let mut tail = tail.iter().copied().peekable();
        let mut immediate = None;
        if immediate_name(forms.plain).is_some() {
            let value = tail.next().and_then(|v| matchers::int_constant(self.cx, v));
            let value = value.ok_or_else(|| format!("{name} needs a constant immediate"))?;
            let low = value & num_bigint::BigInt::from(0xFF);
            immediate = Some(i128::try_from(low).expect("a byte"));
        }
        let merges = forms.merge.is_some_and(has_passthrough);
        let is_vector = |&value: &ValueId| {
            matches!(
                matchers::value_type(self.cx, value),
                LlvmType::Vector { .. }
            )
        };
        let passthrough = tail.next_if(is_vector);
        let mask = tail.next().ok_or("a missing mask")?;
        let mode = match tail.next() {
            Some(control) => self.rounding_control(control),
            None => Some(CURRENT),
        };
        let (lanes, _) = vector_shape(&intrinsic.result).ok_or("a vector result")?;
        let (source_lanes, _) = vector_shape(&intrinsic.arguments[0]).ok_or("a vector source")?;
        let lanes = lanes.min(source_lanes);
        let every = (num_bigint::BigInt::from(1) << lanes) - 1;
        let masked =
            matchers::int_constant(self.cx, mask).is_none_or(|bits| (bits & &every) != every);
        let zero = masked
            && merges
            && forms.zero.is_some()
            && passthrough.is_some_and(|value| matchers::is_zeroinitializer(self.cx, value));
        let (op, memory) = match (mode == Some(CURRENT), masked) {
            (false, false) => (forms.sae, None),
            (false, true) if zero => (forms.sae_zero, None),
            (false, true) => (forms.sae_merge, None),
            (true, false) => (Some(forms.plain), forms.memory),
            (true, true) if zero => (forms.zero, forms.zero_memory),
            (true, true) => (forms.merge, forms.merge_memory),
        };
        let (Some(op), Some(mode)) = (op.filter(|&op| rounds(op, mode)), mode) else {
            return Err(no_rounding(name, mode));
        };
        let evex = Evex {
            op,
            memory,
            immediate,
            mode,
            mask: masked.then_some((mask, lanes as u32)),
            passthrough: passthrough.filter(|_| has_passthrough(op)),
        };
        self.evex(call, &evex, sources)
    }

    /// The instruction of `evex` on the `sources` in their order.
    fn evex(&mut self, call: OperationId, evex: &Evex, sources: &[ValueId]) -> Result<ValueId> {
        let block = self.parent(call);
        let mut op = evex.op;
        let mut found = None;
        if let Some(memory) = evex.memory {
            let fold = super::fold::Fold {
                hoist_consumer: Some(call),
                ..super::fold::Fold::default()
            };
            found = self.foldable_vector_load_with(sources[sources.len() - 1], &fold)?;
            if found.is_some() {
                op = memory;
            }
        }
        let mut builder = MachineBuilder::new(op, block);
        if has_rounding(op) {
            builder = builder.imm("rc", i128::from(evex.mode & 3));
        }
        if let Some(name) = immediate_name(op) {
            builder = builder.imm(name, evex.immediate.expect("an immediate"));
        }
        if let Some((load, _)) = &found {
            let state = self.state_input(*load);
            builder = builder.state(Input::Later(state));
        }
        let names = source_names(op);
        assert_eq!(names.len(), sources.len());
        // In the operands' order: the mask comes after the source an instruction overwrites.
        for spec in op.info().operands() {
            let OperandSpec::ReadRegister { name, .. } = spec else {
                continue;
            };
            if *name == "mask" {
                builder = builder.reg(name, Input::Empty);
            } else if *name == "src0" {
                let value = evex.passthrough.expect("a pass-through");
                builder = builder.reg(name, self.vector_input(value));
            } else if let Some(at) = names.iter().position(|source| source == name) {
                builder = builder.reg(name, self.vector_input(sources[at]));
            }
        }
        if let Some((_, address)) = &found {
            builder = self.with_address(builder, names[names.len() - 1], address, false)?;
        }
        let mut built = builder.build(self.cx)?;
        if let Some((mask, lanes)) = evex.mask {
            let mask_operand = built.empty[0];
            let position = |selector: &Self, operand| {
                let operands = selector.cx.operation(built.op).operands();
                operands.iter().position(|&o| o == operand)
            };
            let at = position(self, mask_operand);
            let before = built
                .pending
                .iter()
                .take_while(|pending| position(self, pending.operand) < at)
                .count();
            let rest = built.pending.split_off(before);
            self.resolve(&built)?;
            let register = self.integer_mask(block, mask, lanes)?;
            self.cx.set_operand(mask_operand, Some(register));
            built.pending = rest;
        }
        self.resolve(&built)?;
        if let Some((load, _)) = found {
            let state = built.state().expect("the memory form's state");
            self.map_state(load, Selected::Value(state));
        }
        Ok(built.result("dst"))
    }

    /// CMPSS/CMPSD of lane 0 by `predicate`: the eight of SSE, the 32 of the VEX forms with AVX.
    fn compare_scalar(
        &mut self,
        block: crate::ir::BlockId,
        name: &str,
        mut op: Opcode,
        a: ValueId,
        b: ValueId,
        predicate: i128,
    ) -> Result<ValueId> {
        if predicate > 7 {
            if !self.policy.features.contains(FeatureAVX) {
                return Err(format!("{name} needs AVX for predicate {predicate}"));
            }
            op = if op == CMPSSrri_Int {
                VCMPSSrri_Int
            } else {
                VCMPSDrri_Int
            };
        }
        if predicate > 31 {
            return Err(format!("{name} takes a predicate below 32"));
        }
        let (first, second) = (self.vector_input(a), self.vector_input(b));
        let built = self.build(
            MachineBuilder::new(op, block)
                .imm("cc", predicate)
                .reg("src1", first)
                .reg("src2", second),
        )?;
        Ok(built.result("dst"))
    }

    /// The four-lane conversion reads exactly eight bytes from a padded load.
    fn fold_four_half_load(
        &mut self,
        call: OperationId,
        source: ValueId,
    ) -> Result<Option<(OperationId, super::address::AddressMatch)>> {
        if !matchers::matches(self.cx, source, &[GenericOp::ShuffleVector])
            || self.cx.value(source).uses().len() != 1
        {
            return Ok(None);
        }
        let widen = matchers::defining_op(self.cx, source).expect("a shuffle");
        let inputs = matchers::data_inputs(self.cx, widen);
        let (low, high) = (inputs[0], inputs[1]);
        let four = LlvmType::Vector {
            count: 4,
            scalable: false,
            element: Box::new(LlvmType::Integer(16)),
        };
        if matchers::value_type(self.cx, low) != four
            || !matchers::is_undef_or_poison(self.cx, high)
            || !matchers::vector_mask(self.cx, source)
                .is_some_and(|mask| mask.starts_with(&[Some(0), Some(1), Some(2), Some(3)]))
        {
            return Ok(None);
        }
        let fold = super::fold::Fold {
            hoist_consumer: Some(call),
            hoist_inputs: Some(vec![low]),
            absorbed: vec![widen],
            ..super::fold::Fold::default()
        };
        self.match_load_address_operand(low, &fold)
    }

    /// The instruction of the `simd_intrinsic()` entry `name` for `call`.
    pub(super) fn select_simd_intrinsic(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<ValueId> {
        let (intrinsic, op) = self.check_simd(call, name)?;
        let arguments = matchers::call_arguments(self.cx, call);
        let block = self.parent(call);
        match intrinsic.kind {
            SimdKind::ConvertImmediate => {
                let (source, immediate) = (arguments[0], arguments[1]);
                let value = matchers::int_constant(self.cx, immediate)
                    .ok_or_else(|| format!("{name} needs a constant rounding control"))?;
                let low = i128::try_from(value & num_bigint::BigInt::from(0xFF)).expect("a byte");
                let source = self.vector_input(source);
                let built = self.build(
                    MachineBuilder::new(op, block)
                        .imm("src2", low)
                        .reg("src1", source),
                )?;
                Ok(built.result("dst"))
            }
            SimdKind::Convert => {
                // The masked AVX-512 form converts all lanes in the current rounding mode
                // (`x86/masked_conversions.rs`).
                let source = arguments[0];
                if arguments.len() > 1
                    && !crate::x86::masked_conversions::canonical_conversion(self.cx, call)
                {
                    return Err(format!("{name} must convert all lanes in the current mode"));
                }
                let memory = memory_form(op);
                let fold = super::fold::Fold {
                    hoist_consumer: Some(call),
                    ..super::fold::Fold::default()
                };
                let mut found = match memory {
                    Some(_) => self.foldable_vector_load_with(source, &fold)?,
                    None => None,
                };
                if found.is_none() && op == VCVTPH2PSrr {
                    found = self.fold_four_half_load(call, source)?;
                }
                let (Some(opcode), Some((load, address))) = (memory, found) else {
                    return self.register_move(block, op, source);
                };
                let state = self.state_input(load);
                let builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
                let builder = self.with_address(builder, "src", &address, false)?;
                let built = self.build(builder)?;
                self.map_state(
                    load,
                    Selected::Value(built.state().expect("the memory form's state")),
                );
                Ok(built.result("dst"))
            }
            SimdKind::MaskedEvex => self.simd_masked_evex(call, name, intrinsic, &arguments),
            SimdKind::Rounded => {
                let (&control, sources) = arguments.split_last().expect("a rounding control");
                let mode = self.rounding_control(control);
                if mode == Some(CURRENT) {
                    return self.simd_direct(call, op, sources);
                }
                let op = Opcode::by_name(&format!("{}b", op.name())).expect("the form with SAE");
                let Some(mode) = mode.filter(|&mode| rounds(op, Some(mode))) else {
                    return Err(no_rounding(name, mode));
                };
                let evex = Evex {
                    mode,
                    ..Evex::new(op)
                };
                self.evex(call, &evex, sources)
            }
            SimdKind::Classify => {
                let mask = self.classify_into_mask(call)?;
                self.register_move(block, KMOVWrk, mask)
            }
            SimdKind::Direct => self.simd_direct(call, op, &arguments),
            SimdKind::TwoTables => {
                let (first, indices, second) = (arguments[0], arguments[1], arguments[2]);
                if matchers::data_uses(self.cx, first).len() > 1
                    && matchers::data_uses(self.cx, indices).len() == 1
                {
                    // Only the indices die here: overwrite them, VPERMI2* for VPERMT2*.
                    let name = op.name().replace("VPERMT2", "VPERMI2");
                    let op = Opcode::by_name(&name).expect("a VPERMI2*");
                    return self.simd_direct(call, op, &[indices, first, second]);
                }
                self.simd_direct(call, op, &[first, indices, second])
            }
            SimdKind::ScalarUnary => {
                let a = arguments[0];
                self.vector_binary(block, op, a, a)
            }
            SimdKind::BinaryImmediate => {
                let (a, b, immediate) = (arguments[0], arguments[1], arguments[2]);
                let value = matchers::int_constant(self.cx, immediate)
                    .ok_or_else(|| format!("{name} needs a constant immediate"))?;
                let low = i128::try_from(value & num_bigint::BigInt::from(0xFF)).expect("a byte");
                if op == CMPSSrri_Int || op == CMPSDrri_Int {
                    return self.compare_scalar(block, name, op, a, b, low);
                }
                if [VDBPSADBWZ128rri, VDBPSADBWZ256rri, VDBPSADBWZrri].contains(&op) {
                    let stem = op.name().strip_suffix("rri").expect("of registers");
                    let evex = Evex {
                        memory: Opcode::by_name(&format!("{stem}rmi")),
                        immediate: Some(low),
                        ..Evex::new(op)
                    };
                    return self.evex(call, &evex, &[a, b]);
                }
                self.vector_binary_imm(block, op, a, b, low)
            }
            SimdKind::Binary => {
                let (a, b) = (arguments[0], arguments[1]);
                let bits = vector_bits(&intrinsic.result)?;
                if let Some(Selected::Value(folded)) =
                    self.fold_binary_load_hoisting(block, op, a, b, false, bits, Some(call))?
                {
                    return Ok(folded);
                }
                self.vector_binary(block, op, a, b)
            }
            SimdKind::Permute => {
                // The indices come first: `vpermd table, indices, dst`. A load of the table that
                // only the call reads is the memory operand.
                let (a, indices) = (arguments[0], arguments[1]);
                let fold = super::fold::Fold {
                    hoist_consumer: Some(call),
                    ..super::fold::Fold::default()
                };
                if let Some((load, address)) = self.foldable_vector_load_with(a, &fold)? {
                    let opcode = memory_form(op).expect("a permute of memory");
                    let state = self.state_input(load);
                    let indices = self.vector_input(indices);
                    let builder = MachineBuilder::new(opcode, block)
                        .state(Input::Later(state))
                        .reg("src1", indices);
                    let builder = self.with_address(builder, "src2", &address, false)?;
                    let built = self.build(builder)?;
                    self.map_state(
                        load,
                        Selected::Value(built.state().expect("the memory form's state")),
                    );
                    return Ok(built.result("dst"));
                }
                let (indices, a) = (self.vector_input(indices), self.vector_input(a));
                let built = self.build(
                    MachineBuilder::new(op, block)
                        .reg("src1", indices)
                        .reg("src2", a),
                )?;
                Ok(built.result("dst"))
            }
            SimdKind::Shift if evex_shift(op) => self.simd_direct(call, op, &arguments),
            SimdKind::Shift => self.vector_binary(block, op, arguments[0], arguments[1]),
            SimdKind::ShiftImmediate => {
                let (a, count) = (arguments[0], arguments[1]);
                if let Some(constant) = matchers::int_constant(self.cx, count) {
                    // Counts from the width on shift all bits out, or give the sign, as the
                    // immediate does from the width to 255.
                    let low = constant & num_bigint::BigInt::from(0xFFFF_FFFFu32);
                    let immediate = low.min(num_bigint::BigInt::from(255));
                    let immediate = i128::try_from(immediate).expect("a byte");
                    if evex_shift(op) {
                        let stem = op.name().strip_suffix("rr").expect("a shift by a register");
                        let op = Opcode::by_name(&format!("{stem}ri")).expect("its immediate form");
                        let a = self.vector_input(a);
                        let builder = MachineBuilder::new(op, block)
                            .imm("src2", immediate)
                            .reg("src1", a);
                        return Ok(self.build(builder)?.result("dst"));
                    }
                    return self.vector_unary(block, immediate_form(op), a, Some(immediate));
                }
                let moved = self.register_move(block, MOVDI2PDIrr, count)?;
                if evex_shift(op) {
                    return self.simd_direct(call, op, &[a, moved]);
                }
                self.vector_binary(block, op, a, moved)
            }
            SimdKind::Blend => {
                let (a, b, mask) = (arguments[0], arguments[1], arguments[2]);
                self.simd_blend(call, op, a, b, mask)
            }
            SimdKind::Test => {
                let (a, b) = (arguments[0], arguments[1]);
                let op = self.form(op)?;
                let (a, b) = (self.vector_input(a), self.vector_input(b));
                let built =
                    self.build(MachineBuilder::new(op, block).reg("src1", a).reg("src2", b))?;
                let flags = built.result("eflags");
                self.setcc(
                    block,
                    flags,
                    intrinsic.condition.expect("a test's condition"),
                )
            }
        }
    }

    /// `b` where `mask`'s lane has its sign bit set, `a` elsewhere: the VEX form with AVX, the
    /// legacy one `op` with the mask in XMM0.
    fn simd_blend(
        &mut self,
        call: OperationId,
        op: Opcode,
        a: ValueId,
        b: ValueId,
        mask: ValueId,
    ) -> Result<ValueId> {
        let block = self.parent(call);
        let built = if self.policy.features.contains(FeatureAVX) {
            let vex = match op {
                BLENDVPSrr0 => VBLENDVPSrrr,
                BLENDVPDrr0 => VBLENDVPDrrr,
                _ => unreachable!("a variable blend"),
            };
            let op = self.form(vex)?;
            let (a, b, mask) = (
                self.vector_input(a),
                self.vector_input(b),
                self.vector_input(mask),
            );
            self.build(
                MachineBuilder::new(op, block)
                    .reg("src1", a)
                    .reg("src2", b)
                    .reg("src3", mask),
            )?
        } else {
            let (mask, a, b) = (
                self.vector_input(mask),
                self.vector_input(a),
                self.vector_input(b),
            );
            self.build(
                MachineBuilder::new(op, block)
                    .reg("xmm0", mask)
                    .reg("src1", a)
                    .reg("src2", b),
            )?
        };
        Ok(built.result("dst"))
    }
}

/// The form of the conversion `op` that reads its source from memory (Python's `_memory_form`):
/// `rr` becomes `rm`, `r` becomes `m`. VCVTPH2PS reads only the half of the source register it
/// converts, which the load of a whole one holds. The scalar `_Int` conversions have none.
fn memory_form(op: Opcode) -> Option<Opcode> {
    let name = op.name();
    if name.ends_with("_Int") {
        return None;
    }
    let memory = match name.strip_suffix("rr") {
        Some(stem) => format!("{stem}rm"),
        None => format!("{}m", &name[..name.len() - 1]),
    };
    Opcode::by_name(&memory)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::x86::instructions::OperandSpec;
    use crate::x86::simd_intrinsics::{SimdKind, simd_intrinsics};

    #[test]
    fn direct_sources_follow_the_selected_form() {
        for intrinsic in simd_intrinsics() {
            let count = match intrinsic.kind {
                SimdKind::Direct => intrinsic.arguments.len(),
                SimdKind::Rounded => intrinsic.arguments.len() - 1,
                _ => continue,
            };
            let op = intrinsic.op;
            assert_eq!(source_names(op).len(), count, "{}", op.name());
            if let Some(memory) = memory_form(op) {
                let names = source_names(memory);
                assert_eq!(names.len(), count, "{}", memory.name());
                assert!(memory.info().operands().iter().any(|spec|
                    matches!(spec, OperandSpec::Address { name, .. } if *name == names[count - 1])
                ), "{}", memory.name());
            }
            if intrinsic.kind == SimdKind::Rounded {
                let rounded = Opcode::by_name(&format!("{}b", op.name())).unwrap();
                assert_eq!(source_names(rounded).len(), count, "{}", rounded.name());
                assert!(!rounds(rounded, Some(0)));
            }
        }
    }

    /// A load folded into a conversion makes an operation with the memory form's operands: the
    /// address and state, as the register form has only its source. An implicit register use
    /// there (MXCSR) is one the fold does not build (Python's `test_isel_convert_memory.py`).
    #[test]
    fn memory_forms_take_only_address_and_state() {
        let mut checked = 0;
        for intrinsic in simd_intrinsics().filter(|i| i.kind == SimdKind::Convert) {
            let Some(memory) = memory_form(intrinsic.op) else {
                continue;
            };
            let operands = |op: Opcode| -> Vec<OperandSpec> {
                op.info()
                    .operands()
                    .iter()
                    .copied()
                    .filter(|spec| !spec.is_result())
                    .collect()
            };
            let register = operands(intrinsic.op);
            assert!(
                matches!(
                    register[..],
                    [OperandSpec::ReadRegister { name: "src", .. }]
                ),
                "{}: {register:?}",
                intrinsic.op.name()
            );
            let memory_operands = operands(memory);
            assert!(
                matches!(
                    memory_operands[..],
                    [
                        OperandSpec::Address { name: "src", .. },
                        OperandSpec::ReadState { .. }
                    ] | [
                        OperandSpec::ReadState { .. },
                        OperandSpec::Address { name: "src", .. }
                    ]
                ),
                "{}: {memory_operands:?}",
                memory.name()
            );
            checked += 1;
        }
        assert!(checked > 0);
    }
}
