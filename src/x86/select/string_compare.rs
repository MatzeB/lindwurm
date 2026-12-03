//! Select SSE4.2's packed string comparisons (Python `x86/isel/_isel_string_compare.py`).
//!
//! The fourteen LLVM intrinsics are two families of seven:
//!
//! - `llvm.x86.sse42.pcmpestr*128(a, la, b, lb, imm)` compare `a` and `b` with explicit lengths,
//!   which PCMPESTRI/M read from EAX and EDX.
//! - `llvm.x86.sse42.pcmpistr*128(a, b, imm)` end each string at its first zero element
//!   (PCMPISTRI/M).
//!
//! In each family `i128` returns the index, which the instruction leaves in ECX, and `m128` the
//! mask, which it leaves in XMM0. The other five return one condition of the flags as an i32 0 or
//! 1: `ia128` neither CF nor ZF (`seta`), `ic128` CF, `io128` OF, `is128` SF and `iz128` ZF.
//! `imm`, an immarg, selects the element type, the aggregation, the polarity and the index or mask
//! form; every value of its byte is defined.
//!
//! A flag projection uses the index form, whose ECX nobody reads, as LLVM's `X86DAGToDAGISel` does
//! when the mask is not needed, unless the function calls the mask intrinsic with the same operands
//! and not the index one: then it uses the mask form. Equal instructions are then one for
//! placement CSE, and the flags reach their SETcc readers through the usual flag repair. An index
//! and a mask need both instructions. A branch or select on a projection compared with zero tests
//! the flags themselves (`select_icmp_flags` in `compare.rs`).
//!
//! The second string can be a memory operand: a load of all 128 bits that only the call reads,
//! with any alignment, since these instructions take unaligned memory in SSE form too. AVX
//! functions get the VEX forms. The intrinsics need SSE4.2, and LLVM folds none of them.

use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, LlvmType, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::{FeatureAVX, FeatureSSE42};
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;

/// The family (`e` or `i`) and the result (`i`, `m` or `i` and a flag letter) of a packed string
/// comparison's name (Python `_NAME`).
fn parse_name(name: &str) -> Option<(char, &str)> {
    let rest = name.strip_prefix("llvm.x86.sse42.pcmp")?;
    let family = rest.chars().next().filter(|c| matches!(c, 'e' | 'i'))?;
    let result = rest[1..].strip_prefix("str")?.strip_suffix("128")?;
    matches!(result, "i" | "m" | "ia" | "ic" | "io" | "is" | "iz").then_some((family, result))
}

/// Whether `name` is one of the fourteen packed string comparisons.
pub fn is_string_compare(name: &str) -> bool {
    parse_name(name).is_some()
}

/// The condition each flag projection tests.
fn condition(flag: char) -> CondCode {
    match flag {
        'a' => CondCode::ABOVE,
        'c' => CondCode::BELOW,
        'o' => CondCode::OVERFLOW,
        's' => CondCode::SIGN,
        _ => CondCode::EQUAL,
    }
}

/// The instruction by explicit lengths, mask form, memory operand and VEX.
fn form(explicit: bool, mask: bool, memory: bool, vex: bool) -> Opcode {
    match (explicit, mask, memory, vex) {
        (true, false, false, false) => PCMPESTRIrri,
        (true, false, true, false) => PCMPESTRIrmi,
        (true, true, false, false) => PCMPESTRMrri,
        (true, true, true, false) => PCMPESTRMrmi,
        (false, false, false, false) => PCMPISTRIrri,
        (false, false, true, false) => PCMPISTRIrmi,
        (false, true, false, false) => PCMPISTRMrri,
        (false, true, true, false) => PCMPISTRMrmi,
        (true, false, false, true) => VPCMPESTRIrri,
        (true, false, true, true) => VPCMPESTRIrmi,
        (true, true, false, true) => VPCMPESTRMrri,
        (true, true, true, true) => VPCMPESTRMrmi,
        (false, false, false, true) => VPCMPISTRIrri,
        (false, false, true, true) => VPCMPISTRIrmi,
        (false, true, false, true) => VPCMPISTRMrri,
        (false, true, true, true) => VPCMPISTRMrmi,
    }
}

impl Selector<'_> {
    /// The immediate of a well-formed call (Python `_check_signature`).
    fn string_compare_immediate(
        &self,
        call: OperationId,
        name: &str,
        explicit: bool,
        mask: bool,
    ) -> Result<i128> {
        let arguments = matchers::call_arguments(self.cx, call);
        let vector = LlvmType::Vector {
            count: 16,
            scalable: false,
            element: Box::new(LlvmType::Integer(8)),
        };
        let i32 = LlvmType::Integer(32);
        let expected = if explicit {
            vec![vector.clone(), i32.clone(), vector.clone(), i32.clone()]
        } else {
            vec![vector.clone(), vector.clone()]
        };
        let types: Vec<LlvmType> = arguments
            .iter()
            .map(|&argument| matchers::value_type(self.cx, argument))
            .collect();
        let result = if mask { vector } else { i32 };
        let return_type = match matchers::call_view(self.cx, call).map(|view| view.function_type) {
            Some(Type::Llvm(text)) => match LlvmType::from_mir_text(text) {
                LlvmType::Function { result, .. } => Some(*result),
                _ => None,
            },
            _ => None,
        };
        if arguments.len() != expected.len() + 1
            || types[..types.len() - 1] != expected[..]
            || types[types.len() - 1] != LlvmType::Integer(8)
            || return_type != Some(result)
        {
            return Err(format!("Invalid string comparison intrinsic {name}"));
        }
        let Some(immediate) = matchers::int_constant(self.cx, arguments[arguments.len() - 1])
        else {
            return Err(format!("{name} requires a constant immediate"));
        };
        let immediate: i128 =
            num_traits::ToPrimitive::to_i128(&(immediate & num_bigint::BigInt::from(0xFF)))
                .expect("a byte");
        Ok(immediate)
    }

    /// Whether the function calls `name` with the operands of `call`, and reads its result
    /// (Python `_calls_with_operands`).
    fn calls_with_operands(&self, call: OperationId, name: &str) -> bool {
        let arguments = matchers::call_arguments(self.cx, call);
        for &use_ in self.cx.value(arguments[0]).uses() {
            let OperandOwner::Operation(other) = self.cx.operand(use_).owner else {
                continue;
            };
            if self.cx.opcode(other) == GenericOp::BuiltinCall.id()
                && matchers::callee_name(self.cx, other).as_deref() == Some(name)
                && !self
                    .cx
                    .value(matchers::result_value(self.cx, other))
                    .uses()
                    .is_empty()
            {
                let theirs = matchers::call_arguments(self.cx, other);
                assert_eq!(arguments.len(), theirs.len(), "zip(strict=True)");
                if arguments
                    .iter()
                    .zip(&theirs)
                    .all(|(mine, theirs)| mine == theirs)
                {
                    return true;
                }
            }
        }
        false
    }

    /// Whether the instruction for `call` is the mask form: for the mask, and for flags the mask
    /// call of the same operands also needs (Python `_uses_mask_form`).
    fn uses_mask_form(&self, call: OperationId, family: char, result: &str) -> bool {
        match result {
            "m" => true,
            "i" => false,
            _ => {
                let prefix = format!("llvm.x86.sse42.pcmp{family}str");
                self.calls_with_operands(call, &format!("{prefix}m128"))
                    && !self.calls_with_operands(call, &format!("{prefix}i128"))
            }
        }
    }

    /// The index, mask or flag condition of a `llvm.x86.sse42.pcmp[ei]str*128` call (Python
    /// `isel_pcmpstr`).
    pub(super) fn select_pcmpstr(&mut self, call: OperationId, name: &str) -> Result<ValueId> {
        let Some((family, result)) = parse_name(name) else {
            return Err(format!("Invalid string comparison intrinsic {name}"));
        };
        let explicit = family == 'e';
        let mask = self.uses_mask_form(call, family, result);
        let immediate = self.string_compare_immediate(call, name, explicit, result == "m")?;
        if !self.policy.features.contains(FeatureSSE42) {
            return Err(format!("{name} requires the sse4.2 target feature"));
        }
        let vex = self.policy.features.contains(FeatureAVX);
        let arguments = matchers::call_arguments(self.cx, call);
        let (first, lengths, second) = if explicit {
            (
                arguments[0],
                Some((arguments[1], arguments[3])),
                arguments[2],
            )
        } else {
            (arguments[0], None, arguments[1])
        };
        let block = self.parent(call);
        // LLVM's x86 intrinsics are not `speculatable`, so the call is in the state chain; the
        // comparison has no effects, so it moves to the state of the load it folds, and the call
        // passes its own state on.
        let fold = Fold {
            hoist_consumer: Some(call),
            ..Fold::default()
        };
        let mut load_match = self.match_load_address_operand(second, &fold)?;
        if let Some((load, _)) = &load_match {
            let bits = match matchers::generic(self.cx, *load) {
                GenericProps::Load(l) => l.memory_bits,
                _ => None,
            };
            if bits.is_some_and(|bits| bits != 128) {
                load_match = None;
            }
        }
        let opcode = form(explicit, mask, load_match.is_some(), vex);
        let (immediate_name, second_name) = if explicit {
            ("src5", "src3")
        } else {
            ("src3", "src2")
        };
        let mut builder = MachineBuilder::new(opcode, block).imm(immediate_name, immediate);
        if let Some((load, _)) = &load_match {
            let state = self.state_input(*load);
            builder = builder.state(Input::Later(state));
        }
        if let Some((first_length, second_length)) = lengths {
            builder = builder
                .reg("eax", Input::Later(first_length))
                .reg("edx", Input::Later(second_length));
        }
        builder = builder.reg("src1", Input::Later(first));
        builder = match &load_match {
            Some((_, address)) => self.with_address(builder, second_name, address, false)?,
            None => builder.reg(second_name, Input::Later(second)),
        };
        let built = self.build(builder)?;
        if let Some((load, _)) = load_match {
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
        }
        let value = built.result(if mask { "xmm0" } else { "ecx" });
        let flags = built.result("eflags");
        if matches!(result, "i" | "m") {
            return Ok(value);
        }
        self.setcc(block, flags, condition(result.as_bytes()[1] as char))
    }
}
