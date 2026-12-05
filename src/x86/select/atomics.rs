//! Atomic memory operations (Python's `_isel_atomics.py`): `cmpxchg` is LOCK CMPXCHG, `atomicrmw
//! xchg` is XCHG, `add` and `sub` whose old value is read are LOCK XADD, and those whose old value
//! is not read are the LOCK forms on memory; a `seq_cst` store is XCHG.
//!
//! [`native_atomic_rmw`] says which read-modify-writes these are; the others (`nand`,
//! `min`/`max`, the floating-point ones, ..., and `and`/`or`/`xor` whose old value is read) are
//! loops of compare-exchanges before selection (`isel/atomic_expand.rs`), and a floating-point
//! `xchg` the `xchg` of its bits.
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{FixedRegister, GenericProps, LlvmType, OperationProperties, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::gen_tables::folds::{
    atomic_cmpxchg_form, atomic_xadd_form, atomic_xchg_form, locked_memory_forms,
};
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;
use crate::x86::registers::{CLS_GR64, Register, SubRegIndex, sub_8bit, sub_16bit, sub_32bit};

fn atomic_bits(ty: &LlvmType, what: &str) -> Result<u32> {
    match ty {
        LlvmType::Pointer { .. } => Ok(64),
        LlvmType::Integer(bits @ (8 | 16 | 32 | 64)) => Ok(*bits),
        other => Err(format!("Unsupported type in {what}: {other:?}")),
    }
}

/// The read-modify-writes this module selects.
const NATIVE_OPERATIONS: [&str; 6] = ["xchg", "add", "sub", "and", "or", "xor"];
/// The widths of LOCK CMPXCHG.
pub const ATOMIC_EXCHANGE_WIDTHS: [u32; 4] = [8, 16, 32, 64];

/// Whether `atomicrmw <kind>` of `ty` is selected here: XCHG, LOCK XADD and, the old value
/// unread, the LOCK forms on memory. For `isel/atomic_expand.rs`, which makes the others
/// compare-exchange loops.
pub fn native_atomic_rmw(kind: &str, ty: &LlvmType, old_value_read: bool) -> bool {
    if matches!(ty, LlvmType::Pointer { .. }) {
        return kind == "xchg";
    }
    let LlvmType::Integer(bits) = ty else {
        return false;
    };
    if !ATOMIC_EXCHANGE_WIDTHS.contains(bits) {
        return false;
    }
    if matches!(kind, "and" | "or" | "xor") {
        return !old_value_read;
    }
    NATIVE_OPERATIONS.contains(&kind)
}

fn sub_register(bits: u32) -> Option<SubRegIndex> {
    match bits {
        8 => Some(sub_8bit),
        16 => Some(sub_16bit),
        32 => Some(sub_32bit),
        _ => None,
    }
}

/// A form of an atomic operation by its width (Python's `ATOMIC_*_FORMS`).
fn form(forms: fn(u32) -> Option<Opcode>, bits: u32) -> Result<Opcode> {
    forms(bits).ok_or_else(|| format!("no atomic form of {bits} bits"))
}

impl Selector<'_> {
    fn atomic_address(
        &mut self,
        builder: MachineBuilder,
        name: &str,
        pointer: ValueId,
    ) -> Result<MachineBuilder> {
        let found = self.match_address(pointer, 64, false, true)?;
        self.with_address(builder, name, &found, false)
    }

    /// The state after a `cmpxchg`; its old value and success are the parts of its struct result.
    pub(super) fn select_cmpxchg(&mut self, cmpxchg: OperationId) -> Result<Selected> {
        if let Some(&state) = self.state_map.get(&cmpxchg) {
            return Ok(state);
        }
        let result = matchers::result_value(self.cx, cmpxchg);
        let LlvmType::Struct { fields, .. } = matchers::value_type(self.cx, result) else {
            return Err("a cmpxchg without a struct result".into());
        };
        let bits = atomic_bits(&fields[0], "cmpxchg")?;
        let inputs = matchers::data_inputs(self.cx, cmpxchg);
        let (pointer, expected, new) = (inputs[0], inputs[1], inputs[2]);
        let op = form(atomic_cmpxchg_form, bits)?;
        let block = self.parent(cmpxchg);
        let state = self.state_input(cmpxchg);
        let register = match bits {
            8 => "al",
            16 => "ax",
            32 => "eax",
            _ => "rax",
        };
        let builder = MachineBuilder::new(op, block)
            .state(Input::Later(state))
            .reg(register, self.input_of(expected))
            .reg("swap", self.input_of(new));
        let builder = self.atomic_address(builder, "ptr", pointer)?;
        let built = self.build(builder)?;
        let rax = Register::by_text_name("rax").expect("rax");
        let constraint = Type::Register(FixedRegister {
            register: rax,
            subregister: sub_register(bits),
            early_clobber: false,
        });
        let properties = self
            .cx
            .properties_mut::<OperationProperties>(built.op)
            .expect("MIR properties");
        for slot in properties.operand_constraints.iter_mut() {
            if matches!(slot, Some(Type::Register(r)) if r.register.name().eq_ignore_ascii_case(register))
            {
                *slot = Some(constraint.clone());
            }
        }
        let old = built.result(register);
        self.cx.set_value_type(old, constraint);
        let flags = built.result("eflags");
        let success = self.setcc(block, flags, CondCode::EQUAL)?;
        self.aggregate_parts.insert(result, vec![old, success]);
        let state = Selected::Value(built.state().expect("a cmpxchg's state"));
        self.map_state(cmpxchg, state);
        Ok(state)
    }

    /// `x86.cmpxchg_pair` (`x86/atomic_pairs.rs`): LOCK CMPXCHG16B, the expected halves in
    /// RDX:RAX, the new ones in RCX:RBX. The state after it; the old halves and success are the
    /// parts of its struct result.
    pub(super) fn select_cmpxchg_pair(&mut self, cmpxchg: OperationId) -> Result<Selected> {
        if let Some(&state) = self.state_map.get(&cmpxchg) {
            return Ok(state);
        }
        let inputs = matchers::data_inputs(self.cx, cmpxchg);
        let [pointer, expected_low, expected_high, new_low, new_high] = inputs[..] else {
            return Err("a cmpxchg_pair of five inputs".into());
        };
        let block = self.parent(cmpxchg);
        let state = self.state_input(cmpxchg);
        let builder = MachineBuilder::new(LCMPXCHG16B, block)
            .state(Input::Later(state))
            .reg("rax", self.input_of(expected_low))
            .reg("rbx", self.input_of(new_low))
            .reg("rcx", self.input_of(new_high))
            .reg("rdx", self.input_of(expected_high));
        let builder = self.atomic_address(builder, "ptr", pointer)?;
        let built = self.build(builder)?;
        let low = built.result("rax");
        let high = built.result("rdx");
        let flags = built.result("eflags");
        let success = self.setcc(block, flags, CondCode::EQUAL)?;
        let result = matchers::result_value(self.cx, cmpxchg);
        self.aggregate_parts
            .insert(result, vec![low, high, success]);
        let state = Selected::Value(built.state().expect("a cmpxchg's state"));
        self.map_state(cmpxchg, state);
        Ok(state)
    }

    /// `-value`, whose low `bits` are those of the narrower negation.
    fn atomic_negate(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
        bits: u32,
    ) -> Result<ValueId> {
        let input = self.input_of(value);
        let built = self.build(
            MachineBuilder::new(if bits == 64 { NEG64r } else { NEG32r }, block).reg("src1", input),
        )?;
        Ok(built.result("dst"))
    }

    /// The state after an `atomicrmw` and its old value.
    pub(super) fn select_atomic_rmw(&mut self, rmw: OperationId) -> Result<(Selected, ValueId)> {
        let old_value = matchers::result_value(self.cx, rmw);
        if let (Some(&state), Some(&old)) =
            (self.state_map.get(&rmw), self.value_map.get(&old_value))
        {
            return Ok((state, old));
        }
        let GenericProps::AtomicRmw(props) = matchers::generic(self.cx, rmw).clone() else {
            return Err("an atomicrmw without its record".into());
        };
        let kind = props.operation.as_str();
        let bits = atomic_bits(
            &matchers::value_type(self.cx, old_value),
            &format!("atomicrmw {kind}"),
        )?;
        if !NATIVE_OPERATIONS.contains(&kind) {
            // `isel/atomic_expand.rs` expands the operations it has loops for.
            return Err(format!(
                "atomicrmw {kind} of {}",
                matchers::value_type(self.cx, old_value)
            ));
        }
        let inputs = matchers::data_inputs(self.cx, rmw);
        let (pointer, value) = (inputs[0], inputs[1]);
        let block = self.parent(rmw);
        let input_state = self.state_input(rmw);
        let read = !self.cx.value(old_value).uses().is_empty();
        let (state, old);
        if locked_memory_forms(kind, bits).is_some() && !read {
            (state, _) = self.locked(rmw, kind, bits, pointer, value, input_state, true)?;
            // Nothing reads it; any register does.
            old = self.undef_value(CLS_GR64, block);
        } else {
            let (op, tied_flags);
            if kind == "xchg" {
                op = form(atomic_xchg_form, bits)?;
                tied_flags = false;
            } else if kind == "add" || kind == "sub" {
                op = form(atomic_xadd_form, bits)?;
                tied_flags = true;
            } else {
                return Err(format!(
                    "atomicrmw {kind} whose result is read was not expanded"
                ));
            }
            let _ = tied_flags;
            let mut builder = MachineBuilder::new(op, block).state(Input::Later(input_state));
            // The negation is made after the instruction that reads it.
            builder = if kind == "sub" {
                builder.reg("val", Input::Empty)
            } else {
                builder.reg("val", self.input_of(value))
            };
            let builder = self.atomic_address(builder, "ptr", pointer)?;
            let built = self.build(builder)?;
            if kind == "sub" {
                let negated = self.atomic_negate(block, value, bits)?;
                self.cx.set_operand(built.empty[0], Some(negated));
            }
            state = Selected::Value(built.state().expect("an atomicrmw's state")).into_value();
            old = built.result("dst");
        }
        let state = Selected::Value(state);
        self.map_state(rmw, state);
        self.map_value(old_value, old);
        Ok((state, old))
    }

    /// The LOCK form of `kind` on memory, and its state and flags: INC or DEC for a step of one
    /// where `incdec` and the policy allow, which leave CF alone.
    #[allow(clippy::too_many_arguments)] // Python's parameters
    fn locked(
        &mut self,
        rmw: OperationId,
        kind: &str,
        bits: u32,
        pointer: ValueId,
        value: ValueId,
        input_state: ValueId,
        incdec: bool,
    ) -> Result<(ValueId, ValueId)> {
        let use_inc_dec = self.policy.optimize_for_size
            || !self
                .policy
                .features
                .contains(crate::x86::gen_tables::features::TuningSlowIncDec);
        if incdec
            && use_inc_dec
            && (kind == "add" || kind == "sub")
            && let Some(step) = matchers::int_constant(self.cx, value)
        {
            let modulus = num_bigint::BigInt::from(1) << bits;
            let step = if kind == "sub" { -step } else { step.clone() };
            let step = ((step % &modulus) + &modulus) % &modulus;
            let opcode = if step == num_bigint::BigInt::from(1) {
                Some(increment(bits))
            } else if step == &modulus - 1 {
                Some(decrement(bits))
            } else {
                None
            };
            if let Some(opcode) = opcode {
                let block = self.parent(rmw);
                let builder = MachineBuilder::new(opcode, block).state(Input::Later(input_state));
                let builder = self.atomic_address(builder, "dst", pointer)?;
                let built = self.build(builder)?;
                return Ok((
                    built.state().expect("a locked operation's state"),
                    built.result("eflags"),
                ));
            }
        }
        let (register_form, immediate_form) = locked_memory_forms(kind, bits)
            .ok_or_else(|| format!("no LOCK form of atomicrmw {kind}"))?;
        let immediate = if bits >= 32 {
            self.arithmetic_immediate(value)
        } else {
            self.immediate(value, bits)
        };
        let block = self.parent(rmw);
        let builder;
        if let Some(immediate) = immediate {
            builder = MachineBuilder::new(immediate_form, block)
                .state(Input::Later(input_state))
                .imm("src2", immediate);
        } else {
            builder = MachineBuilder::new(register_form, block)
                .state(Input::Later(input_state))
                .reg("src2", self.input_of(value));
        }
        let builder = self.atomic_address(builder, "dst", pointer)?;
        let built = self.build(builder)?;
        Ok((
            built.state().expect("a locked operation's state"),
            built.result("eflags"),
        ))
    }

    /// `llvm.x86.atomic.add.cc.iN(ptr, iN value, i32 cond)` and its sub, and, or and xor: the
    /// LOCK form of the operation on memory and SETcc of `cond`, an X86::CondCode, on its flags,
    /// as an i8 0 or 1.
    pub(super) fn select_atomic_flag_test(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<(Selected, Option<ValueId>)> {
        let result = matchers::result_value(self.cx, call);
        if let (Some(&state), Some(&byte)) =
            (self.state_map.get(&call), self.value_map.get(&result))
        {
            return Ok((state, Some(byte)));
        }
        let (kind, bits) = parse_flag_test(name).ok_or("an atomic flag test")?;
        let arguments = matchers::call_arguments(self.cx, call);
        let return_type = match matchers::call_view(self.cx, call).map(|v| v.function_type) {
            Some(Type::Llvm(text)) => match LlvmType::from_mir_text(text) {
                LlvmType::Function { result, .. } => *result,
                _ => LlvmType::Void,
            },
            _ => LlvmType::Void,
        };
        let condition = if arguments.len() == 3 {
            matchers::int_constant(self.cx, arguments[2])
                .and_then(|c| u8::try_from(c).ok())
                .filter(|&c| c < 16)
        } else {
            None
        };
        let Some(condition) = condition.filter(|_| {
            matches!(
                matchers::value_type(self.cx, arguments[0]),
                LlvmType::Pointer { .. }
            ) && matchers::value_type(self.cx, arguments[1]) == LlvmType::Integer(bits)
                && return_type == LlvmType::Integer(8)
        }) else {
            return Err(format!("Invalid atomic flag test {name}"));
        };
        let condition = CondCode(condition);
        let input_state = self.state_input(call);
        let (state, flags) = self.locked(
            call,
            kind,
            bits,
            arguments[0],
            arguments[1],
            input_state,
            !CARRY_READERS.contains(&condition),
        )?;
        let block = self.parent(call);
        let byte = self.setcc(block, flags, condition)?;
        let state = Selected::Value(state);
        self.map_state(call, state);
        self.map_value(result, byte);
        Ok((state, Some(byte)))
    }

    /// A `seq_cst` store of an integer or pointer as XCHG, whose implicit lock keeps later loads
    /// behind it; none for any other store.
    pub(super) fn select_seq_cst_store(&mut self, store: OperationId) -> Result<Option<Selected>> {
        let GenericProps::Store(props) = matchers::generic(self.cx, store).clone() else {
            return Ok(None);
        };
        if props.ordering != Some(crate::mir::generic::AtomicOrdering::SequentiallyConsistent) {
            return Ok(None);
        }
        let inputs = matchers::data_inputs(self.cx, store);
        let (value, pointer) = (inputs[0], inputs[1]);
        let ty = matchers::value_type(self.cx, value);
        if !matches!(ty, LlvmType::Integer(_) | LlvmType::Pointer { .. }) {
            return Ok(None);
        }
        let bits = atomic_bits(&ty, "a seq_cst store")?;
        let op = form(atomic_xchg_form, bits)?;
        let block = self.parent(store);
        let state = self.state_input(store);
        let builder = MachineBuilder::new(op, block)
            .state(Input::Later(state))
            .reg("val", self.input_of(value));
        let builder = self.atomic_address(builder, "ptr", pointer)?;
        let built = self.build(builder)?;
        let result = Selected::Value(built.state().expect("a store's state"));
        self.map_state(store, result);
        Ok(Some(result))
    }
}

trait IntoValue {
    fn into_value(self) -> ValueId;
}
impl IntoValue for Selected {
    fn into_value(self) -> ValueId {
        match self {
            Selected::Value(v) | Selected::Forward(v) => v,
            Selected::Nothing => unreachable!(),
        }
    }
}

impl Selector<'_> {
    /// `llvm.x86.atomic.bts.rm.iN(ptr, iN position)` and its btr and btc: LOCK BTS, BTR or BTC
    /// of the bit at `position` in memory, and its old value, CF, as an i8 0 or 1. A constant
    /// position below the width is the immediate form; any other one is the register form, which
    /// addresses bits beyond the word as the instruction does.
    pub(super) fn select_atomic_bit_test(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<(Selected, Option<ValueId>)> {
        let result = matchers::result_value(self.cx, call);
        if let (Some(&state), Some(&old)) = (self.state_map.get(&call), self.value_map.get(&result))
        {
            return Ok((state, Some(old)));
        }
        let (kind, bits) = parse_bit_test(name).ok_or("an atomic bit test")?;
        let arguments = matchers::call_arguments(self.cx, call);
        let return_type = match matchers::call_view(self.cx, call).map(|v| v.function_type) {
            Some(Type::Llvm(text)) => match LlvmType::from_mir_text(text) {
                LlvmType::Function { result, .. } => *result,
                _ => LlvmType::Void,
            },
            _ => LlvmType::Void,
        };
        if arguments.len() != 2
            || !matches!(
                matchers::value_type(self.cx, arguments[0]),
                LlvmType::Pointer { .. }
            )
            || matchers::value_type(self.cx, arguments[1]) != LlvmType::Integer(bits)
            || return_type != LlvmType::Integer(8)
        {
            return Err(format!("Invalid atomic bit test {name}"));
        }
        let (pointer, position) = (arguments[0], arguments[1]);
        let (immediate_form, register_form) = bit_test_forms(kind, bits);
        let constant = matchers::int_constant(self.cx, position)
            .and_then(|c| i64::try_from(c).ok())
            .filter(|&c| (0..i64::from(bits)).contains(&c));
        let block = self.parent(call);
        let input_state = self.state_input(call);
        let mut builder;
        if let Some(constant) = constant {
            builder = MachineBuilder::new(immediate_form, block)
                .state(Input::Later(input_state))
                .imm("src2", i128::from(constant));
        } else {
            builder = MachineBuilder::new(register_form, block)
                .state(Input::Later(input_state))
                .reg("src2", self.input_of(position));
        }
        builder = self.atomic_address(builder, "src1", pointer)?;
        let built = self.build(builder)?;
        let state = Selected::Value(built.state().expect("a bit test's state"));
        let flags = built.result("eflags");
        let old = self.setcc(block, flags, CondCode::BELOW)?;
        self.map_state(call, state);
        self.map_value(result, old);
        Ok((state, Some(old)))
    }
}

/// The operation and width of `llvm.x86.atomic.{bts,btr,btc}.rm.i{16,32,64}`, the bit tests
/// `select_atomic_bit_test` selects; lower_generic.rs makes the others of them.
pub(super) fn parse_bit_test(name: &str) -> Option<(&'static str, u32)> {
    let rest = name.strip_prefix("llvm.x86.atomic.")?;
    let (kind, rest) = rest.split_once(".rm.i")?;
    let kind = ["bts", "btr", "btc"].into_iter().find(|k| *k == kind)?;
    let bits = [16u32, 32, 64]
        .into_iter()
        .find(|b| b.to_string() == rest)?;
    Some((kind, bits))
}

/// The locked bit tests of `llvm.x86.atomic.{bts,btr,btc}.rm`, by operation and width: the
/// immediate and the register form.
fn bit_test_forms(kind: &str, bits: u32) -> (Opcode, Opcode) {
    match (kind, bits) {
        ("bts", 16) => (LOCK_BTS16m, LOCK_BTS_RM16rm),
        ("bts", 32) => (LOCK_BTS32m, LOCK_BTS_RM32rm),
        ("bts", 64) => (LOCK_BTS64m, LOCK_BTS_RM64rm),
        ("btr", 16) => (LOCK_BTR16m, LOCK_BTR_RM16rm),
        ("btr", 32) => (LOCK_BTR32m, LOCK_BTR_RM32rm),
        ("btr", 64) => (LOCK_BTR64m, LOCK_BTR_RM64rm),
        ("btc", 16) => (LOCK_BTC16m, LOCK_BTC_RM16rm),
        ("btc", 32) => (LOCK_BTC32m, LOCK_BTC_RM32rm),
        _ => (LOCK_BTC64m, LOCK_BTC_RM64rm),
    }
}

fn increment(bits: u32) -> Opcode {
    match bits {
        8 => LOCK_INC8m,
        16 => LOCK_INC16m,
        32 => LOCK_INC32m,
        _ => LOCK_INC64m,
    }
}

fn decrement(bits: u32) -> Opcode {
    match bits {
        8 => LOCK_DEC8m,
        16 => LOCK_DEC16m,
        32 => LOCK_DEC32m,
        _ => LOCK_DEC64m,
    }
}

/// The conditions that read CF, which INC and DEC leave alone.
const CARRY_READERS: [CondCode; 4] = [
    CondCode::BELOW,
    CondCode::ABOVE_EQUAL,
    CondCode::BELOW_EQUAL,
    CondCode::ABOVE,
];

/// The operation and width of `llvm.x86.atomic.{add,sub,and,or,xor}.cc.i{8,16,32,64}`.
pub(super) fn parse_flag_test(name: &str) -> Option<(&'static str, u32)> {
    let rest = name.strip_prefix("llvm.x86.atomic.")?;
    let (kind, rest) = rest.split_once(".cc.i")?;
    let kind = ["add", "sub", "and", "or", "xor"]
        .into_iter()
        .find(|k| *k == kind)?;
    let bits = [8u32, 16, 32, 64]
        .into_iter()
        .find(|b| b.to_string() == rest)?;
    Some((kind, bits))
}
