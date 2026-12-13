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
use crate::x86::simd_intrinsics::{SimdIntrinsic, SimdKind, masked_evex_forms, simd_intrinsic};

/// The VEX form that AVX-NE-CONVERT has of the intrinsic `name`.
fn vex_form(name: &str) -> Option<Opcode> {
    match name {
        "llvm.x86.vcvtneps2bf16128" => Some(VCVTNEPS2BF16rr),
        "llvm.x86.vcvtneps2bf16256" => Some(VCVTNEPS2BF16Yrr),
        _ => None,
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
        const SPECS: [&str; 3] = ["src1", "src2", "src3"];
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
            for (&spec, &value) in SPECS.iter().zip(sources) {
                builder = builder.reg(spec, self.vector_input(value));
            }
            return Ok(self.build(builder)?.result("dst"));
        };
        let state = self.state_input(load);
        let mut builder = MachineBuilder::new(memory, block).state(Input::Later(state));
        for (&spec, &value) in SPECS.iter().zip(registers) {
            builder = builder.reg(spec, self.vector_input(value));
        }
        let builder = self.with_address(builder, SPECS[registers.len()], &address, false)?;
        let built = self.build(builder)?;
        self.map_state(
            load,
            Selected::Value(built.state().expect("the memory form's state")),
        );
        Ok(built.result("dst"))
    }

    /// A merging or unmasked EVEX instruction and its optional SAE or rounding mode.
    fn simd_masked_evex(
        &mut self,
        call: OperationId,
        intrinsic: &SimdIntrinsic,
        arguments: &[ValueId],
    ) -> Result<ValueId> {
        let block = self.parent(call);
        let forms = masked_evex_forms(intrinsic.op);
        let mut tail = arguments.iter().copied();
        let mut next = || tail.next().ok_or("a missing argument");
        let mut source = next()?;
        let mut other = None;
        let mut immediate = None;
        let second = forms.plain.info().operands().iter().find(|spec| {
            matches!(
                spec,
                OperandSpec::ReadRegister { name: "src2", .. }
                    | OperandSpec::Immediate { name: "src2", .. }
            )
        });
        match second {
            Some(OperandSpec::ReadRegister { .. }) => {
                other = Some(std::mem::replace(&mut source, next()?))
            }
            Some(_) => {
                let value = matchers::int_constant(self.cx, next()?)
                    .ok_or("Expected a constant AVX-512 immediate")?;
                let low = value & num_bigint::BigInt::from(0xFF);
                immediate = Some(i128::try_from(low).expect("a byte"));
            }
            None => {}
        }
        let (passthrough, mask) = (next()?, next()?);
        let mode = match tail.next() {
            None => Some(4),
            Some(control) => {
                matchers::int_constant(self.cx, control).and_then(|mode| u8::try_from(mode).ok())
            }
        };
        let mode = mode
            .filter(|mode| [4, 8, 9, 10, 11].contains(mode))
            .ok_or("Invalid AVX-512 rounding control")?;
        let (lanes, _) = vector_shape(&intrinsic.result).ok_or("a vector result")?;
        let every = (num_bigint::BigInt::from(1) << lanes) - 1;
        let masked =
            matchers::int_constant(self.cx, mask).is_none_or(|bits| (bits & &every) != every);
        let (opcode, memory) = match (mode != 4, masked) {
            (true, true) => (forms.sae_merge, None),
            (true, false) => (forms.sae, None),
            (false, true) => (Some(forms.merge), forms.merge_memory),
            (false, false) => (Some(forms.plain), forms.memory),
        };
        let rounds = |opcode: Opcode| {
            opcode
                .info()
                .operands()
                .iter()
                .any(|spec| matches!(spec, OperandSpec::Immediate { rounding: true, .. }))
        };
        let mut opcode = opcode
            .filter(|&opcode| [4, 8].contains(&mode) || rounds(opcode))
            .ok_or("AVX-512 instruction has no requested rounding form")?;
        let fold = super::fold::Fold {
            hoist_consumer: Some(call),
            ..super::fold::Fold::default()
        };
        let mut found = None;
        if let Some(memory) = memory {
            found = self.foldable_vector_load_with(source, &fold)?;
            if found.is_some() {
                opcode = memory;
            }
        }
        let mut builder = MachineBuilder::new(opcode, block);
        if rounds(opcode) {
            builder = builder.imm("rc", i128::from(mode & 3));
        } else if let Some(immediate) = immediate {
            builder = builder.imm("src2", immediate);
        }
        if let Some((load, _)) = &found {
            let state = self.state_input(*load);
            builder = builder.state(Input::Later(state));
        }
        if masked {
            builder = builder
                .reg("src0", self.vector_input(passthrough))
                .reg("mask", Input::Empty);
        }
        // The last source: `src` of an instruction that has no other operand, else `src1`.
        let name = if let Some(other) = other {
            builder = builder.reg("src1", self.vector_input(other));
            "src2"
        } else if opcode.info().operands().iter().any(|spec| {
            matches!(
                spec,
                OperandSpec::ReadRegister { name: "src", .. }
                    | OperandSpec::Address { name: "src", .. }
            )
        }) {
            "src"
        } else {
            "src1"
        };
        builder = match &found {
            None => builder.reg(name, self.vector_input(source)),
            Some((_, address)) => self.with_address(builder, name, address, false)?,
        };
        let mut built = builder.build(self.cx)?;
        if masked {
            // In the operands' order: the state and the pass-through, the mask, the sources.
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
            let register = self.integer_mask(block, mask, lanes as u32)?;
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
                let found = match memory {
                    Some(_) => self.foldable_vector_load_with(source, &fold)?,
                    None => None,
                };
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
            SimdKind::MaskedEvex => self.simd_masked_evex(call, intrinsic, &arguments),
            SimdKind::BinarySae => {
                let (a, b, control) = (arguments[0], arguments[1], arguments[2]);
                let mode = matchers::int_constant(self.cx, control);
                match mode.and_then(|mode| u8::try_from(mode).ok()) {
                    Some(4) => self.simd_direct(call, op, &[a, b]),
                    Some(8) => {
                        let name = format!("{}b", op.name());
                        let op = Opcode::by_name(&name).expect("the form with SAE");
                        let (a, b) = (self.vector_input(a), self.vector_input(b));
                        let builder = MachineBuilder::new(op, block).reg("src1", a).reg("src2", b);
                        Ok(self.build(builder)?.result("dst"))
                    }
                    _ => Err(format!("{name} needs rounding control 4 or 8")),
                }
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
            SimdKind::Shift if intrinsic.bits == 512 => self.simd_direct(call, op, &arguments),
            SimdKind::Shift => self.vector_binary(block, op, arguments[0], arguments[1]),
            SimdKind::ShiftImmediate => {
                let (a, count) = (arguments[0], arguments[1]);
                if let Some(constant) = matchers::int_constant(self.cx, count) {
                    // Counts from the width on shift all bits out, or give the sign, as the
                    // immediate does from the width to 255.
                    let low = constant & num_bigint::BigInt::from(0xFFFF_FFFFu32);
                    let immediate = low.min(num_bigint::BigInt::from(255));
                    let immediate = i128::try_from(immediate).expect("a byte");
                    if intrinsic.bits == 512 {
                        let stem = op.name().strip_suffix("rr").expect("a shift by a register");
                        let op = Opcode::by_name(&format!("{stem}ri")).expect("its immediate form");
                        let a = self.vector_input(a);
                        let builder = MachineBuilder::new(op, block)
                            .imm("src2", immediate)
                            .reg("src1", a);
                        return Ok(self.build(builder)?.result("dst"));
                    }
                    return self.vector_unary(
                        block,
                        immediate_form(op),
                        "src1",
                        a,
                        Some(immediate),
                    );
                }
                let moved = self.register_move(block, MOVDI2PDIrr, count)?;
                if intrinsic.bits == 512 {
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
