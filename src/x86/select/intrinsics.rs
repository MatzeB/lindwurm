//! Intrinsics that are one or two instructions (Python's `_isel_intrinsics.py`), and the generic
//! byte swap (`_isel_bswap.py`).
//!
//! Bit counting uses LZCNT, TZCNT (BMI) and POPCNT where the policy's features have them, and
//! the baseline ISA otherwise: `ctlz` is LZCNT, or BSR (which leaves its destination alone for
//! a zero source, the tied `fallback` operand) and an XOR with width-1; `cttz` is TZCNT, or BSF
//! with the width as fallback. Where zero is poison, the fallback is an ARBITRARY value.
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::state::is_arbitrary;
use crate::mir::{GenericOp, GenericProps, LlvmType};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::*;
use crate::x86::instructions::*;
use crate::x86::registers::CLS_GR64;

/// The `roundss`/`roundsd` immediate of each rounding intrinsic, as LLVM's x86 lowering sets it:
/// bits 1:0 the direction, bit 2 the direction of MXCSR instead, bit 3 no precision exception.
fn rounding_immediate(base: &str) -> Option<i128> {
    Some(match base {
        "roundeven" => 0x8,
        "floor" => 0x9,
        "ceil" => 0xA,
        "trunc" => 0xB,
        "rint" => 0x4,
        "nearbyint" => 0xC,
        _ => return None,
    })
}

impl Selector<'_> {
    fn unsupported_intrinsic(&self, name: &str) -> ! {
        crate::raise::raise(crate::raise::Raised::RefusedInput(format!(
            "@{}: unsupported x86 intrinsic {name}",
            self.source.name.escaped()
        )))
    }

    fn call_bits(&self, call: OperationId, name: &str) -> Result<u32> {
        let result = matchers::result_value(self.cx, call);
        match matchers::value_type(self.cx, result) {
            LlvmType::Integer(bits @ (8 | 16 | 32 | 64)) => Ok(bits),
            other => Err(format!("Unsupported type in {name}: {other:?}")),
        }
    }

    pub(super) fn zero_is_poison_public(&self, call: OperationId, name: &str) -> Result<bool> {
        self.zero_is_poison(call, name)
    }

    pub(super) fn bit_scan_public(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        source: ValueId,
        fallback: Option<i128>,
    ) -> Result<ValueId> {
        self.bit_scan(block, opcode, source, fallback)
    }

    fn zero_is_poison(&self, call: OperationId, name: &str) -> Result<bool> {
        let flag = matchers::call_arguments(self.cx, call)[1];
        let constant = matchers::int_constant(self.cx, flag)
            .ok_or_else(|| format!("Invalid {name}: the zero flag is not a constant"))?;
        Ok(*constant != num_bigint::BigInt::from(0))
    }

    /// An instruction of one register and an immediate that also writes the flags.
    pub(super) fn binary_immediate(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        value: ValueId,
        immediate: i128,
    ) -> Result<ValueId> {
        let input = self.input_of(value);
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .reg("src1", input)
                .imm("src2", immediate),
        )?;
        Ok(built.result("dst"))
    }

    fn combine(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        first: ValueId,
        second: ValueId,
    ) -> Result<ValueId> {
        let (a, b) = (self.input_of(first), self.input_of(second));
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .reg("src1", a)
                .reg("src2", b),
        )?;
        Ok(built.result("dst"))
    }

    /// BSR or BSF of `source`, giving `fallback` for zero: an ARBITRARY value when none.
    fn bit_scan(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        source: ValueId,
        fallback: Option<i128>,
    ) -> Result<ValueId> {
        let input = self.input_of(source);
        // The fallback is made after the instruction that reads it.
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .reg("fallback", Input::Empty)
                .reg("src", input),
        )?;
        let fallback = match fallback {
            None => self.undef_value(CLS_GR64, block),
            Some(value) => self.int_constant(&num_bigint::BigInt::from(value), 32)?,
        };
        self.cx.set_operand(built.empty[0], Some(fallback));
        Ok(built.result("dst"))
    }

    /// `source`, selected now.
    fn selected(&mut self, source: ValueId) -> Result<ValueId> {
        self.select_value_now(source)?
            .ok_or_else(|| "cannot select a value now".to_string())
    }

    /// LZCNT, TZCNT or POPCNT.
    fn count(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        source: ValueId,
    ) -> Result<ValueId> {
        let input = self.input_of(source);
        Ok(self
            .build(MachineBuilder::new(opcode, block).reg("src1", input))?
            .result("dst"))
    }

    /// LZCNT, TZCNT or POPCNT of the call's argument `source`, which has the instruction's
    /// width, reading a load it alone uses from memory. A call in the state chain is left to
    /// its register form.
    fn count_value(
        &mut self,
        call: OperationId,
        opcode: Opcode,
        memory: Opcode,
        source: ValueId,
    ) -> Result<ValueId> {
        let block = self.parent(call);
        let state = self.state_input(call);
        if is_arbitrary(self.cx, state) {
            let fold = Fold {
                hoist_consumer: Some(call),
                ..Fold::default()
            };
            if let Some((load, address)) = self.match_load_address_operand(source, &fold)? {
                let bits = matchers::integer_bits(self.cx, source);
                let memory_bits = match matchers::generic(self.cx, load) {
                    GenericProps::Load(l) => l.memory_bits.map_or(bits, |m| m as u32),
                    _ => bits,
                };
                if memory_bits == bits {
                    let load_state = self.state_input(load);
                    let builder =
                        MachineBuilder::new(memory, block).state(Input::Later(load_state));
                    let builder = self.with_address(builder, "src1", &address, false)?;
                    let built = self.build(builder)?;
                    self.map_state(
                        load,
                        Selected::Value(built.state().expect("the memory form's state")),
                    );
                    return Ok(built.result("dst"));
                }
            }
        }
        let source = self.selected(source)?;
        self.count(block, opcode, source)
    }

    fn select_ctlz(&mut self, call: OperationId, name: &str) -> Result<ValueId> {
        let bits = self.call_bits(call, name)?;
        let block = self.parent(call);
        let mut source = matchers::call_arguments(self.cx, call)[0];
        if bits == 8 {
            source = self.extended(block, source, 8, 32, false)?;
        }
        if self.policy.features.contains(FeatureLZCNT) {
            if bits != 8 {
                let (register, memory) = match bits {
                    16 => (LZCNT16rr, LZCNT16rm),
                    32 => (LZCNT32rr, LZCNT32rm),
                    _ => (LZCNT64rr, LZCNT64rm),
                };
                return self.count_value(call, register, memory, source);
            }
            let count = self.count(block, LZCNT32rr, source)?;
            return self.binary_immediate(block, SUB32ri, count, 24);
        }
        let fallback = if self.zero_is_poison(call, name)? {
            None
        } else {
            Some(2 * i128::from(bits) - 1)
        };
        let scan = match bits {
            64 => BSR64rr,
            16 => BSR16rr,
            _ => BSR32rr,
        };
        let scan = if bits == 8 { BSR32rr } else { scan };
        let index = self.bit_scan(block, scan, source, fallback)?;
        let xor = if bits == 64 { XOR64ri32 } else { XOR32ri };
        self.binary_immediate(block, xor, index, i128::from(bits) - 1)
    }

    fn select_cttz(&mut self, call: OperationId, name: &str) -> Result<ValueId> {
        let bits = self.call_bits(call, name)?;
        let zero_is_poison = self.zero_is_poison(call, name)?;
        let tzcnt = self.policy.features.contains(FeatureBMI);
        let block = self.parent(call);
        let source = matchers::call_arguments(self.cx, call)[0];
        if bits >= 32 {
            if tzcnt {
                let (register, memory) = if bits == 32 {
                    (TZCNT32rr, TZCNT32rm)
                } else {
                    (TZCNT64rr, TZCNT64rm)
                };
                return self.count_value(call, register, memory, source);
            }
            let fallback = if zero_is_poison {
                None
            } else {
                Some(i128::from(bits))
            };
            return self.bit_scan(
                block,
                if bits == 32 { BSF32rr } else { BSF64rr },
                source,
                fallback,
            );
        }
        // Whatever the register holds above the width lies above the lowest set bit of a value
        // that is not zero.
        let mut source = self.selected(source)?;
        if !zero_is_poison {
            source = self.binary_immediate(block, OR32ri, source, 1i128 << bits)?;
        }
        if tzcnt {
            return self.count(block, TZCNT32rr, source);
        }
        self.bit_scan(block, BSF32rr, source, None)
    }

    fn select_ctpop(&mut self, call: OperationId, name: &str) -> Result<ValueId> {
        let bits = self.call_bits(call, name)?;
        if !self.policy.features.contains(FeaturePOPCNT) {
            return Err(format!("{name} without POPCNT has not been expanded"));
        }
        let source = matchers::call_arguments(self.cx, call)[0];
        if bits >= 32 {
            let (register, memory) = if bits == 32 {
                (POPCNT32rr, POPCNT32rm)
            } else {
                (POPCNT64rr, POPCNT64rm)
            };
            return self.count_value(call, register, memory, source);
        }
        let block = self.parent(call);
        let source = self.extended(block, source, bits, 32, false)?;
        self.count(block, POPCNT32rr, source)
    }

    /// Swap the logical width; high bits of a narrow carrier remain unspecified.
    pub fn byte_swap(
        &mut self,
        anchor: OperationId,
        source: ValueId,
        bits: u32,
    ) -> Result<ValueId> {
        let block = self.parent(anchor);
        if self.policy.features.contains(FeatureMOVBE)
            && let Some((load, address)) =
                self.match_load_address_operand(source, &Fold::default())?
            && self.gpr_bits(source)? == bits
        {
            let opcode = match bits {
                16 => MOVBE16rm,
                32 => MOVBE32rm,
                _ => MOVBE64rm,
            };
            let load_state = self.state_input(load);
            let builder = MachineBuilder::new(opcode, block).state(Input::Later(load_state));
            let builder = self.with_address(builder, "src1", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
            return Ok(built.result("dst"));
        }
        let input = self.input_of(source);
        if bits == 16 {
            let built = self.build(
                MachineBuilder::new(ROL16ri, block)
                    .reg("src1", input)
                    .imm("src2", 8),
            )?;
            return Ok(built.result("dst"));
        }
        let opcode = if bits == 64 { BSWAP64r } else { BSWAP32r };
        Ok(self
            .build(MachineBuilder::new(opcode, block).reg("src", input))?
            .result("dst"))
    }

    /// A store of a byte swap used only by it is a MOVBE store where the target has MOVBE.
    pub(super) fn select_bswap_store(&mut self, store: OperationId) -> Result<Option<Selected>> {
        use crate::mir::generic::GenericProps;
        if !self.policy.features.contains(FeatureMOVBE) {
            return Ok(None);
        }
        let GenericProps::Store(props) = matchers::generic(self.cx, store).clone() else {
            return Ok(None);
        };
        if props.volatile || props.ordering.is_some() {
            return Ok(None);
        }
        let operands = self.cx.operation(store).operands().to_vec();
        let value = matchers::operand_value(self.cx, operands[0]);
        let pointer = matchers::operand_value(self.cx, operands[1]);
        if !matchers::matches(self.cx, value, &[GenericOp::Bswap])
            || self.cx.value(value).uses().len() != 1
        {
            return Ok(None);
        }
        let bits = self.gpr_bits(value)?;
        let memory_bits = props.memory_bits.filter(|&b| b != 0).unwrap_or(bits as i64);
        if !matches!(bits, 16 | 32 | 64) || memory_bits != bits as i64 {
            return Ok(None);
        }
        let opcode = match bits {
            16 => MOVBE16mr,
            32 => MOVBE32mr,
            _ => MOVBE64mr,
        };
        let block = self.parent(store);
        let state = self.state_input(store);
        let swapped = matchers::input_value(self.cx, value, 0);
        let input = self.input_of(swapped);
        let found = self.match_address(pointer, 64, false, false)?;
        let builder = MachineBuilder::new(opcode, block)
            .state(Input::Later(state))
            .reg("src1", input);
        let builder = self.with_address(builder, "dst", &found, false)?;
        let built = self.build(builder)?;
        Ok(Some(Selected::Value(
            built.state().expect("a store's state"),
        )))
    }

    /// The generic byte swap.
    pub(super) fn select_bswap(&mut self, operation: OperationId) -> Result<Selected> {
        let result = matchers::result_value(self.cx, operation);
        let source = matchers::data_inputs(self.cx, operation)[0];
        let bits = self.gpr_bits(result)?;
        if !matches!(bits, 16 | 32 | 64) {
            return Err("byte swap of an unsupported width".into());
        }
        Ok(Selected::Value(self.byte_swap(operation, source, bits)?))
    }

    /// A compress or expand (`select_compress_expand()`) with its state: the memory form's, else
    /// the call's.
    fn compress_expand_call(
        &mut self,
        call: OperationId,
        parts: &crate::x86::compress_expand::CompressExpand,
        result: Option<ValueId>,
    ) -> Result<(Selected, Option<ValueId>)> {
        let (state, value) = self.select_compress_expand(call, parts)?;
        if let (Some(result), Some(value)) = (result, value) {
            self.map_value(result, value);
        }
        let state = match state {
            Some(state) => state,
            None => self.builtin_state(call)?,
        };
        Ok((state, value))
    }

    /// The state and value of the intrinsic call `call`, selected once.
    pub(super) fn builtin(&mut self, call: OperationId) -> Result<(Selected, Option<ValueId>)> {
        let Some(result) = self
            .cx
            .operation(call)
            .results()
            .iter()
            .copied()
            .find(|&r| self.cx.value(r).ty != crate::mir::Type::State)
        else {
            // An intrinsic without a value: only the discarded ones are selected.
            if let Some(&state) = self.state_map.get(&call) {
                return Ok((state, None));
            }
            if let Some(parts) = crate::x86::compress_expand::compress_expand(self.cx, call) {
                return self.compress_expand_call(call, &parts, None);
            }
            let name = matchers::callee_name(self.cx, call).unwrap_or_default();
            if let Some(scatter) = crate::x86::scatter_intrinsics::scatter_intrinsic(self.cx, call)
            {
                return Ok((self.select_scatter_intrinsic(call, &scatter)?, None));
            }
            if crate::x86::vector_policy::truncating_store(&name).is_some() {
                return Ok((self.select_truncating_store(call, &name)?, None));
            }
            if name.starts_with("llvm.lifetime.start") || name.starts_with("llvm.lifetime.end") {
                return self.lifetime_marker(call, &name);
            }
            if name == "llvm.va_start"
                || name == "llvm.va_copy"
                || name.starts_with("llvm.va_start.")
                || name.starts_with("llvm.va_copy.")
            {
                return self.select_va_builtin(call, &name);
            }
            if name == "llvm.va_end" || name.starts_with("llvm.va_end.") {
                // X86 va_end needs no cleanup: forward the state.
                return Ok((self.builtin_state(call)?, None));
            }
            if crate::isel::dynamic_stack::stack_intrinsic(self.cx, call) == Some("stackrestore") {
                // Selected up front with the dynamic allocas.
                let state = self
                    .thread_stack_state(call)?
                    .ok_or("a stackrestore without its copy")?;
                self.map_state(call, state);
                return Ok((state, None));
            }
            if name == "llvm.x86.sse2.maskmov.dqu" {
                return self.select_sse2_maskmov_dqu(call);
            }
            if name.starts_with("llvm.memcpy.")
                && crate::isel::lower_memops::is_volatile_memcpy(self.cx, call, 64)?
            {
                return self.select_volatile_memcpy(call);
            }
            if name.starts_with("llvm.masked.store.") {
                return self.select_masked_memory(call, &name);
            }
            if name == "llvm.trap" {
                let block = self.cx.operation(call).block.expect("a placed call");
                let terminator = self.cx.block(block).terminator();
                let consumed = terminator.is_some_and(|t| {
                    GenericOp::from_id(self.cx.opcode(t)) == Some(GenericOp::Unreachable)
                        && crate::mir::state::optional_input_state(self.cx, t)
                            == self.cx.operation(call).results().last().copied()
                });
                if !consumed {
                    return Err("llvm.trap requires unreachable consuming its state".into());
                }
                return Ok((self.builtin_state(call)?, None));
            }
            if name == "llvm.set.rounding" {
                return self.select_rounding(call, &name);
            }
            if name == "llvm.prefetch.p0" || name.starts_with("llvm.prefetch.") {
                return self.select_prefetch(call, &name);
            }
            if name == "llvm.stackprotector" {
                return self.select_stack_protector(call);
            }
            if super::cache_state::is_cache_state_intrinsic(&name) {
                return self.select_cache_state(call, &name);
            }
            if super::system::is_system_intrinsic(&name) {
                return self.select_system(call, &name);
            }
            if crate::isel::discarded_intrinsics::is_discarded_intrinsic(&name) {
                return Ok((self.builtin_state(call)?, None));
            }
            self.unsupported_intrinsic(&name);
        };
        if let Some(&state) = self.state_map.get(&call) {
            return Ok((state, self.value_map.get(&result).copied()));
        }
        if let Some(parts) = crate::x86::compress_expand::compress_expand(self.cx, call) {
            return self.compress_expand_call(call, &parts, Some(result));
        }
        let name = matchers::callee_name(self.cx, call).unwrap_or_default();
        if name.starts_with("llvm.arithmetic.fence.") {
            let value = self.selected(matchers::call_arguments(self.cx, call)[0])?;
            self.map_value(result, value);
            return Ok((self.builtin_state(call)?, Some(value)));
        }
        if crate::isel::dynamic_stack::stack_intrinsic(self.cx, call) == Some("stacksave") {
            let state = self
                .thread_stack_state(call)?
                .ok_or("a stacksave without its copy")?;
            self.map_state(call, state);
            let saved = *self
                .value_map
                .get(&result)
                .ok_or("a stacksave without its value")?;
            return Ok((state, Some(saved)));
        }
        if crate::isel::discarded_intrinsics::is_discarded_intrinsic(&name) {
            return Ok((self.builtin_state(call)?, None));
        }
        if let Some(selected) = self.counter_intrinsic(call, &name)? {
            return Ok(selected);
        }
        if super::cache_state::is_cache_state_intrinsic(&name) {
            return self.select_cache_state(call, &name);
        }
        if super::system::is_system_intrinsic(&name) {
            return self.select_system(call, &name);
        }
        if super::atomics::parse_bit_test(&name).is_some() {
            return self.select_atomic_bit_test(call, &name);
        }
        if super::atomics::parse_flag_test(&name).is_some() {
            return self.select_atomic_flag_test(call, &name);
        }
        if let Some(opcode) = rdrand_form(&name) {
            return self.select_rdrand(call, &name, opcode);
        }
        if name.starts_with("llvm.masked.load.") || name.starts_with("llvm.masked.store.") {
            let (state, value) = self.select_masked_memory(call, &name)?;
            if let Some(value) = value {
                self.map_value(result, value);
            }
            return Ok((state, value));
        }
        if let Some(value) = self.fp80_intrinsic(call, &name)? {
            self.map_value(result, value);
            return Ok((self.builtin_state(call)?, Some(value)));
        }
        if let Some(value) = self.vector_intrinsic(call, &name)? {
            self.map_value(result, value);
            let state = self.builtin_state(call)?;
            return Ok((state, Some(value)));
        }
        if name.starts_with("llvm.lrint.") || name.starts_with("llvm.llrint.") {
            return self.round_to_integer(call);
        }
        if name == "llvm.get.rounding" {
            return self.select_rounding(call, &name);
        }
        if super::frame_intrinsics::FRAME_INTRINSICS.contains(&name.as_str()) {
            let (state, address) = self.select_frame_intrinsic(call, &name)?;
            self.map_state(call, state);
            self.map_value(result, address);
            return Ok((state, Some(address)));
        }
        let parts: Vec<&str> = name.split('.').collect();
        let base = parts.get(1).copied().unwrap_or("");
        let block = self.parent(call);
        if parts.get(2..4) == Some(&["with", "overflow"])
            && matches!(base, "sadd" | "uadd" | "ssub" | "usub" | "smul" | "umul")
        {
            if !self.aggregate_parts.contains_key(&result) {
                let produced = self.with_overflow(call, &name, base)?;
                self.aggregate_parts
                    .insert(result, vec![produced.0, produced.1]);
            }
            return Ok((self.builtin_state(call)?, None));
        }
        let value = match base {
            "ctlz" => self.select_ctlz(call, &name)?,
            "cttz" => self.select_cttz(call, &name)?,
            "ctpop" => self.select_ctpop(call, &name)?,
            "bswap" => {
                let bits = self.call_bits(call, &name)?;
                if bits == 8 {
                    return Err(format!("Invalid {name}"));
                }
                let source = matchers::call_arguments(self.cx, call)[0];
                self.byte_swap(call, source, bits)?
            }
            "fshl" | "fshr" if parts.len() >= 3 => {
                let arguments = matchers::call_arguments(self.cx, call);
                if arguments.len() != 3 {
                    return Err(format!("Invalid funnel shift intrinsic {name}"));
                }
                self.funnel_shift(
                    call,
                    arguments[0],
                    arguments[1],
                    arguments[2],
                    base == "fshl",
                )?
            }
            "pdep" | "pext" => self.select_deposit_extract(call, &name, base)?,
            _ if crc32_forms(&name).is_some() => self.select_crc32(call, &name)?,
            _ if super::string_compare::is_string_compare(&name) => {
                self.select_pcmpstr(call, &name)?
            }
            _ if matches!(
                name.as_str(),
                "llvm.x86.bmi.bzhi.32" | "llvm.x86.bmi.bzhi.64"
            ) =>
            {
                let bits = self.call_bits(call, &name)?;
                let arguments = matchers::call_arguments(self.cx, call);
                let source = self.selected(arguments[0])?;
                let index = self.selected(arguments[1])?;
                self.combine(
                    block,
                    if bits == 64 { BZHI64rr } else { BZHI32rr },
                    source,
                    index,
                )?
            }
            _ if matches!(
                name.as_str(),
                "llvm.x86.bmi.bextr.32" | "llvm.x86.bmi.bextr.64"
            ) =>
            {
                let bits = self.call_bits(call, &name)?;
                let arguments = matchers::call_arguments(self.cx, call);
                let source = self.selected(arguments[0])?;
                let control = self.selected(arguments[1])?;
                self.combine(
                    block,
                    if bits == 64 { BEXTR64rr } else { BEXTR32rr },
                    source,
                    control,
                )?
            }
            "bitreverse" => self.select_bitreverse(call, &name)?,
            "sqrt" if matches!(parts.get(2), Some(&"f32" | &"f64")) => {
                let opcode = if parts[2] == "f32" { SQRTSSr } else { SQRTSDr };
                let source = matchers::call_arguments(self.cx, call)[0];
                let input = self.input_of(source);
                self.build(MachineBuilder::new(opcode, block).reg("src1", input))?
                    .result("dst")
            }
            _ if rounding_immediate(base).is_some()
                && parts.len() == 3
                && matches!(parts[2], "f32" | "f64")
                && self.policy.features.contains(FeatureSSE41) =>
            {
                let opcode = if parts[2] == "f32" {
                    ROUNDSSri
                } else {
                    ROUNDSDri
                };
                let source = matchers::call_arguments(self.cx, call)[0];
                let input = self.input_of(source);
                let immediate = rounding_immediate(base).expect("a rounding immediate");
                self.build(
                    MachineBuilder::new(opcode, block)
                        .reg("src1", input)
                        .imm("src2", immediate),
                )?
                .result("dst")
            }
            _ if name.starts_with("llvm.invariant.start.") => {
                let block = self.parent(call);
                self.undef_value(CLS_GR64, block)
            }
            _ => self.unsupported_intrinsic(&name),
        };
        self.map_value(result, value);
        let state = self.builtin_state(call)?;
        Ok((state, Some(value)))
    }

    /// `fence`: `mfence` for a sequentially consistent one; the rest passes the state on.
    pub(super) fn select_fence(&mut self, fence: OperationId) -> Result<Selected> {
        let GenericProps::Fence(props) = matchers::generic(self.cx, fence).clone() else {
            return Err("a fence without its record".into());
        };
        let single_thread = props.sync_scope.as_deref() == Some(b"singlethread".as_slice());
        let seq_cst = props.ordering == crate::mir::generic::AtomicOrdering::SequentiallyConsistent;
        if !seq_cst || single_thread {
            return self.builtin_state(fence);
        }
        let block = self.parent(fence);
        let state = self.state_input(fence);
        let built = self.build(MachineBuilder::new(MFENCE, block).state(Input::Later(state)))?;
        let result = Selected::Value(built.state().expect("a fence's state"));
        self.map_state(fence, result);
        Ok(result)
    }

    /// `bitreverse`: a GFNI byte matrix or SSSE3 nibble lookups, with BSWAP for wider scalars;
    /// without those features swaps of nibbles, pairs and bits with masks, shifts and OR.
    fn select_bitreverse(&mut self, call: OperationId, name: &str) -> Result<ValueId> {
        use crate::x86::features::{FeatureGFNI, FeatureSSSE3};
        let bits = self.call_bits(call, name)?;
        let block = self.parent(call);
        let source_value = matchers::call_arguments(self.cx, call)[0];
        if self.policy.features.contains(FeatureGFNI) || self.policy.features.contains(FeatureSSSE3)
        {
            // Move only the logical scalar bits; the rest of the XMM carrier does not contribute
            // to any observed byte.
            let source = if bits > 8 {
                self.byte_swap(call, source_value, bits)?
            } else {
                source_value
            };
            let value = self.register_move(
                block,
                if bits == 64 {
                    MOV64toPQIrr
                } else {
                    MOVDI2PDIrr
                },
                source,
            )?;
            let value = self.reverse_bits(block, value, 8)?;
            return self.register_move(
                block,
                if bits == 64 {
                    MOVPQIto64rr
                } else {
                    MOVPDI2DIrr
                },
                value,
            );
        }
        let mut value = if bits == 8 {
            self.select_value_now(source_value)?
                .ok_or("cannot select the source")?
        } else {
            self.select_builtin_bswap(call, name)?
        };
        let wide = bits == 64;
        // Swap nibbles, then pairs of bits, then bits: ((v & m) << s) | ((v >> s) & m). The
        // masks keep what the register holds above a narrow value out of it.
        for (shift, pattern) in [(4i128, 0x0Fu8), (2, 0x33), (1, 0x55)] {
            let mask = u64::from_le_bytes([pattern; 8])
                & if bits >= 64 {
                    u64::MAX
                } else {
                    (1u64 << bits) - 1
                };
            let mask_value = if wide {
                Some(self.int_constant(&num_bigint::BigInt::from(mask), 64)?)
            } else {
                None
            };
            let mut low = if let Some(mask_value) = mask_value {
                self.combine(block, AND64rr, value, mask_value)?
            } else {
                self.binary_immediate(block, AND32ri, value, i128::from(mask))?
            };
            low = self.binary_immediate(block, if wide { SHL64ri } else { SHL32ri }, low, shift)?;
            let mut high =
                self.binary_immediate(block, if wide { SHR64ri } else { SHR32ri }, value, shift)?;
            high = if let Some(mask_value) = mask_value {
                self.combine(block, AND64rr, high, mask_value)?
            } else {
                self.binary_immediate(block, AND32ri, high, i128::from(mask))?
            };
            value = self.combine(block, if wide { OR64rr } else { OR32rr }, low, high)?;
        }
        Ok(value)
    }

    /// Read one hardware random value or seed and return success as a zero-extended CF.
    fn select_rdrand(
        &mut self,
        call: OperationId,
        name: &str,
        opcode: Opcode,
    ) -> Result<(Selected, Option<ValueId>)> {
        let (feature, spelling) = if name.starts_with("llvm.x86.rdseed.") {
            (FeatureRDSEED, "rdseed")
        } else {
            (FeatureRDRAND, "rdrnd")
        };
        if !self.policy.features.contains(feature) {
            return Err(format!("{name} requires {spelling}"));
        }
        let block = self.parent(call);
        let input = self.state_input(call);
        let built = self.build(MachineBuilder::new(opcode, block).state(Input::Later(input)))?;
        let state = built.state().expect("an rdrand's state");
        let value = built.result("dst");
        let flags = built.result("eflags");
        let success = self.setcc(block, flags, crate::x86::operands::CondCode::BELOW)?;
        let result = matchers::result_value(self.cx, call);
        self.aggregate_parts.insert(result, vec![value, success]);
        self.map_state(call, Selected::Value(state));
        Ok((Selected::Value(state), None))
    }

    /// `lrint` and `llrint` use MXCSR rounding, unlike truncating floating-point casts.
    fn round_to_integer(&mut self, call: OperationId) -> Result<(Selected, Option<ValueId>)> {
        let source = matchers::call_arguments(self.cx, call)[0];
        let result = matchers::result_value(self.cx, call);
        let (legacy, vex) = match (
            matchers::value_type(self.cx, source),
            matchers::value_type(self.cx, result),
        ) {
            (LlvmType::Float, LlvmType::Integer(32)) => (CVTSS2SIrr, VCVTSS2SIrr),
            (LlvmType::Float, LlvmType::Integer(64)) => (CVTSS2SI64rr, VCVTSS2SI64rr),
            (LlvmType::Double, LlvmType::Integer(32)) => (CVTSD2SIrr, VCVTSD2SIrr),
            (LlvmType::Double, LlvmType::Integer(64)) => (CVTSD2SI64rr, VCVTSD2SI64rr),
            _ => return Err("Unsupported scalar lrint/llrint type".into()),
        };
        let opcode = if self.policy.features.contains(FeatureAVX) {
            vex
        } else {
            legacy
        };
        let block = self.parent(call);
        let state = self.state_input(call);
        let input = self.input_of(source);
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .state(Input::Later(state))
                .reg("src", input),
        )?;
        let state = Selected::Value(built.state().expect("a conversion's state"));
        let value = built.result("dst");
        self.map_state(call, state);
        self.map_value(result, value);
        Ok((state, Some(value)))
    }

    /// Store the enabled bytes, with the destination in RDI.
    fn select_sse2_maskmov_dqu(
        &mut self,
        call: OperationId,
    ) -> Result<(Selected, Option<ValueId>)> {
        if !self.policy.features.contains(FeatureSSE2) {
            return Err("llvm.x86.sse2.maskmov.dqu requires sse2".into());
        }
        let opcode = if self.policy.features.contains(FeatureAVX) {
            VMASKMOVDQU64
        } else {
            MASKMOVDQU64
        };
        let arguments = matchers::call_arguments(self.cx, call);
        let (source, mask, address) = (arguments[0], arguments[1], arguments[2]);
        let block = self.parent(call);
        let input = self.state_input(call);
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .state(Input::Later(input))
                .reg("rdi", Input::Later(address))
                .reg("src", Input::Later(source))
                .reg("mask", Input::Later(mask)),
        )?;
        let state = built.state().expect("a masked store's state");
        self.map_state(call, Selected::Value(state));
        Ok((Selected::Value(state), None))
    }

    /// Keep the byte reads and writes in the state chain, even for a variable size.
    fn select_volatile_memcpy(&mut self, call: OperationId) -> Result<(Selected, Option<ValueId>)> {
        let arguments = matchers::call_arguments(self.cx, call);
        let (destination, source, length) = (arguments[0], arguments[1], arguments[2]);
        let block = self.parent(call);
        let bits = self.gpr_bits(length)?;
        let count = if bits < 64 {
            self.extended(block, length, bits, 64, false)?
        } else {
            self.selected(length)?
        };
        let input = self.state_input(call);
        let built = self.build(
            MachineBuilder::new(REP_MOVSB_64, block)
                .state(Input::Later(input))
                .reg("rcx", Input::Now(count))
                .reg("rdi", Input::Later(destination))
                .reg("rsi", Input::Later(source)),
        )?;
        let state = built.state().expect("a copy's state");
        self.map_state(call, Selected::Value(state));
        Ok((Selected::Value(state), None))
    }

    /// `llvm.x86.sse42.crc32.N.M(crc, data)`: CRC32, the CRC-32C of `data` continuing `crc`,
    /// with a load of the data that only the call reads as the memory operand. LLVM selects it
    /// with the `crc32` feature only, which `-msse4.2` brings; without it there is no fallback.
    fn select_crc32(&mut self, call: OperationId, name: &str) -> Result<ValueId> {
        let (register, memory, bits) = crc32_forms(name).expect("a CRC32 intrinsic");
        if !self
            .policy
            .features
            .contains(crate::x86::features::FeatureCRC32)
        {
            return Err(format!("{name} requires the crc32 target feature"));
        }
        let block = self.parent(call);
        let arguments = matchers::call_arguments(self.cx, call);
        let (crc, data) = (arguments[0], arguments[1]);
        // LLVM's x86 intrinsics are not `speculatable`, so llvm2mir keeps the call in the state
        // chain; CRC32 has no effects, so it moves to the load's state as the hoisted consumer,
        // and the call passes its state on.
        let fold = Fold {
            hoist_consumer: Some(call),
            ..Fold::default()
        };
        if let Some((load, address)) = self.match_load_address_operand(data, &fold)? {
            let memory_bits = match matchers::generic(self.cx, load) {
                GenericProps::Load(l) => l.memory_bits.map_or(bits, |m| m as u32),
                _ => bits,
            };
            if memory_bits == bits {
                let load_state = self.state_input(load);
                let builder = MachineBuilder::new(memory, block)
                    .state(Input::Later(load_state))
                    .reg("src1", self.input_of(crc));
                let builder = self.with_address(builder, "src2", &address, false)?;
                let built = self.build(builder)?;
                self.map_state(
                    load,
                    Selected::Value(built.state().expect("the memory form's state")),
                );
                return Ok(built.result("dst"));
            }
        }
        // The operands are selected after the instruction that reads them is made.
        let built = self.build(
            MachineBuilder::new(register, block)
                .reg("src1", Input::Empty)
                .reg("src2", Input::Empty),
        )?;
        let crc = self.selected(crc)?;
        self.cx.set_operand(built.empty[0], Some(crc));
        let data = self.selected(data)?;
        self.cx.set_operand(built.empty[1], Some(data));
        Ok(built.result("dst"))
    }

    /// `llvm.pdep.iN(src, mask)` or `llvm.pext.iN(src, mask)`.
    fn select_deposit_extract(
        &mut self,
        call: OperationId,
        name: &str,
        base: &str,
    ) -> Result<ValueId> {
        use crate::x86::features::FeatureBMI2;
        let bits = self.call_bits(call, name)?;
        if name != format!("llvm.{base}.i{bits}") || !self.policy.features.contains(FeatureBMI2) {
            return Err(format!("Invalid {base} intrinsic {name}"));
        }
        let block = self.parent(call);
        let arguments = matchers::call_arguments(self.cx, call);
        let (source, mask) = (arguments[0], arguments[1]);
        let (register, memory) = match (base, bits.max(32)) {
            ("pdep", 32) => (PDEP32rr, PDEP32rm),
            ("pdep", _) => (PDEP64rr, PDEP64rm),
            ("pext", 32) => (PEXT32rr, PEXT32rm),
            _ => (PEXT64rr, PEXT64rm),
        };
        let state = self.state_input(call);
        let mut matched = None;
        if (bits == 32 || bits == 64) && is_arbitrary(self.cx, state) {
            let fold = Fold {
                hoist_consumer: Some(call),
                ..Fold::default()
            };
            matched = self.match_load_address_operand(mask, &fold)?;
        }
        if let Some((load, address)) = matched {
            let memory_bits = match matchers::generic(self.cx, load) {
                GenericProps::Load(l) => l.memory_bits.map_or(bits, |m| m as u32),
                _ => bits,
            };
            if memory_bits == bits {
                let load_state = self.state_input(load);
                let builder = MachineBuilder::new(memory, block)
                    .state(Input::Later(load_state))
                    .reg("src1", self.input_of(source));
                let builder = self.with_address(builder, "src2", &address, false)?;
                let built = self.build(builder)?;
                self.map_state(
                    load,
                    Selected::Value(built.state().expect("the memory form's state")),
                );
                return Ok(built.result("dst"));
            }
        }
        let selected_mask = if base == "pext" && bits < 32 {
            self.extended(block, mask, bits, 32, false)?
        } else {
            self.selected(mask)?
        };
        // The source is selected after the instruction that reads it is made.
        let built = self.build(
            MachineBuilder::new(register, block)
                .reg("src1", Input::Empty)
                .reg("src2", Input::Now(selected_mask)),
        )?;
        let source = self.selected(source)?;
        self.cx.set_operand(built.empty[0], Some(source));
        Ok(built.result("dst"))
    }

    /// `{s,u}{add,sub,mul}.with.overflow`: the arithmetic instruction with SETO, or SETB for an
    /// unsigned sum or difference. The `{iN, i1}` result goes to `aggregate_parts`.
    fn with_overflow(
        &mut self,
        call: OperationId,
        name: &str,
        kind: &str,
    ) -> Result<(ValueId, ValueId)> {
        use crate::x86::operands::CondCode;
        let result = matchers::result_value(self.cx, call);
        let LlvmType::Struct { fields, .. } = matchers::value_type(self.cx, result) else {
            return Err(format!("Invalid {name}"));
        };
        let (Some(LlvmType::Integer(bits)), 2) = (fields.first(), fields.len()) else {
            return Err(format!("Invalid {name}"));
        };
        let bits = *bits;
        let (opcode, condition) = match (kind, bits) {
            ("sadd", 8) => (ADD8rr, CondCode::OVERFLOW),
            ("sadd", 16) => (ADD16rr, CondCode::OVERFLOW),
            ("sadd", 32) => (ADD32rr, CondCode::OVERFLOW),
            ("sadd", 64) => (ADD64rr, CondCode::OVERFLOW),
            ("uadd", 8) => (ADD8rr, CondCode::BELOW),
            ("uadd", 16) => (ADD16rr, CondCode::BELOW),
            ("uadd", 32) => (ADD32rr, CondCode::BELOW),
            ("uadd", 64) => (ADD64rr, CondCode::BELOW),
            ("ssub", 8) => (SUB8rr, CondCode::OVERFLOW),
            ("ssub", 16) => (SUB16rr, CondCode::OVERFLOW),
            ("ssub", 32) => (SUB32rr, CondCode::OVERFLOW),
            ("ssub", 64) => (SUB64rr, CondCode::OVERFLOW),
            ("usub", 8) => (SUB8rr, CondCode::BELOW),
            ("usub", 16) => (SUB16rr, CondCode::BELOW),
            ("usub", 32) => (SUB32rr, CondCode::BELOW),
            ("usub", 64) => (SUB64rr, CondCode::BELOW),
            ("smul", 16) => (IMUL16rr, CondCode::OVERFLOW),
            ("smul", 32) => (IMUL32rr, CondCode::OVERFLOW),
            ("smul", 64) => (IMUL64rr, CondCode::OVERFLOW),
            ("umul", 32) => (MUL32r, CondCode::OVERFLOW),
            ("umul", 64) => (MUL64r, CondCode::OVERFLOW),
            _ => return Err(format!("Unsupported width in {name}")),
        };
        let block = self.parent(call);
        let arguments = matchers::call_arguments(self.cx, call);
        let (first, second) = (arguments[0], arguments[1]);
        let (value, flags);
        if opcode == MUL64r || opcode == MUL32r {
            let accumulator = if opcode == MUL64r { "rax" } else { "eax" };
            let high = if opcode == MUL64r { "rdx" } else { "edx" };
            let built = self.build(
                MachineBuilder::new(opcode, block)
                    .reg(accumulator, self.input_of(first))
                    .reg("src1", self.input_of(second)),
            )?;
            let _ = high;
            value = built.result(accumulator);
            flags = built.result("eflags");
        } else {
            let built = self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", self.input_of(first))
                    .reg("src2", self.input_of(second)),
            )?;
            value = built.result("dst");
            flags = built.result("eflags");
        }
        let flag = self.setcc(block, flags, condition)?;
        Ok((value, flag))
    }

    fn select_builtin_bswap(&mut self, call: OperationId, name: &str) -> Result<ValueId> {
        let bits = self.call_bits(call, name)?;
        if bits == 8 {
            return Err(format!("Invalid {name}"));
        }
        let source = matchers::call_arguments(self.cx, call)[0];
        self.byte_swap(call, source, bits)
    }

    pub(super) fn select_builtin_value(&mut self, call: OperationId) -> Result<Selected> {
        match self.builtin(call)? {
            (_, Some(value)) => Ok(Selected::Value(value)),
            (_, None) => Err("an intrinsic without a value".into()),
        }
    }

    pub(super) fn select_builtin(&mut self, call: OperationId) -> Result<Selected> {
        Ok(self.builtin(call)?.0)
    }
}

impl Selector<'_> {
    /// `llvm.stackprotector(ptr guard, ptr slot)`: the store of the guard into its slot, a static
    /// alloca, which frame layout then puts above the other locals
    /// (`x86/stack_protector.rs`).
    fn select_stack_protector(&mut self, call: OperationId) -> Result<(Selected, Option<ValueId>)> {
        let arguments = matchers::call_arguments(self.cx, call);
        let (guard, slot) = (arguments[0], arguments[1]);
        if !self.is_static_alloca(Some(slot)) {
            return Err("llvm.stackprotector requires a static alloca slot".into());
        }
        let alloca = matchers::defining_op(self.cx, slot).expect("an alloca");
        let object = self.alloca_slot(alloca)?;
        self.slots[object].protector = true;
        let block = self.parent(call);
        let state = self.state_input(call);
        let frame = self.frame_setup();
        let builder = MachineBuilder::new(MOV64mr, block)
            .state(Input::Later(state))
            .reg("src", Input::Later(guard))
            .frame_state(frame)
            .address(
                "dst",
                crate::x86::builder::Address::constant(self.stack_address(object, 0)),
            );
        let built = self.build(builder)?;
        let result = Selected::Value(built.state().expect("a store's state"));
        self.map_state(call, result);
        Ok((result, None))
    }

    /// `llvm.prefetch.p0(ptr, rw, locality, data)`: a prefetch instruction.
    fn select_prefetch(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<(Selected, Option<ValueId>)> {
        let arguments = matchers::call_arguments(self.cx, call);
        let invalid = || format!("Invalid prefetch intrinsic {name}");
        if name != "llvm.prefetch.p0" || arguments.len() != 4 {
            return Err(invalid());
        }
        let flag = |this: &Self, index: usize| -> Option<i64> {
            matchers::int_constant(this.cx, arguments[index]).and_then(|v| i64::try_from(v).ok())
        };
        let (Some(write), Some(locality), Some(data)) =
            (flag(self, 1), flag(self, 2), flag(self, 3))
        else {
            return Err(invalid());
        };
        if !matches!(write, 0 | 1) || !matches!(locality, 0..=3) || !matches!(data, 0 | 1) {
            return Err(invalid());
        }
        let (opcode, operand) = if data == 0 {
            // An instruction prefetch, at the two locality levels it has.
            let code = match locality {
                3 => PREFETCHIT0,
                2 => PREFETCHIT1,
                _ => return Ok((self.builtin_state(call)?, None)),
            };
            if !self
                .policy
                .features
                .contains(crate::x86::features::FeaturePREFETCHI)
            {
                return Ok((self.builtin_state(call)?, None));
            }
            (code, "src")
        } else if write == 1
            && self
                .policy
                .features
                .contains(crate::x86::features::FeaturePRFCHW)
        {
            (PREFETCHW, "addr")
        } else {
            (
                match locality {
                    0 => PREFETCHNTA,
                    1 => PREFETCHT2,
                    2 => PREFETCHT1,
                    _ => PREFETCHT0,
                },
                "src",
            )
        };
        let block = self.parent(call);
        let state = self.state_input(call);
        let found = self.match_address(arguments[0], 64, false, true)?;
        let builder = self.with_address(
            MachineBuilder::new(opcode, block).state(Input::Later(state)),
            operand,
            &found,
            false,
        )?;
        let built = self.build(builder)?;
        let result = Selected::Value(built.state().expect("a prefetch's state"));
        self.map_state(call, result);
        Ok((result, None))
    }
}

/// The instruction of an RDRAND or RDSEED intrinsic.
fn rdrand_form(name: &str) -> Option<Opcode> {
    Some(match name {
        "llvm.x86.rdrand.16" => RDRAND16r,
        "llvm.x86.rdrand.32" => RDRAND32r,
        "llvm.x86.rdrand.64" => RDRAND64r,
        "llvm.x86.rdseed.16" => RDSEED16r,
        "llvm.x86.rdseed.32" => RDSEED32r,
        "llvm.x86.rdseed.64" => RDSEED64r,
        _ => return None,
    })
}

/// CRC32 by `llvm.x86.sse42.crc32.<crc bits>.<data bits>`: the register and the memory form of
/// the data operand, and the data's bits.
fn crc32_forms(name: &str) -> Option<(Opcode, Opcode, u32)> {
    Some(match name {
        "llvm.x86.sse42.crc32.32.8" => (CRC32r32r8, CRC32r32m8, 8),
        "llvm.x86.sse42.crc32.32.16" => (CRC32r32r16, CRC32r32m16, 16),
        "llvm.x86.sse42.crc32.32.32" => (CRC32r32r32, CRC32r32m32, 32),
        "llvm.x86.sse42.crc32.64.64" => (CRC32r64r64, CRC32r64m64, 64),
        _ => return None,
    })
}
