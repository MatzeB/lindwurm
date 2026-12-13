//! Scalar floating-point values: arithmetic, `freeze`, bitcasts and address space casts
//! (Python's `_isel_fp_binary`, `_value_freeze`, `_isel_bitcast` and `_isel_addrspacecast`).
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, LlvmType};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;

impl Selector<'_> {
    /// An fp80 operand or result: the x87 rules are not ported.
    fn refuse_fp80(&self, operation: OperationId) -> Result<()> {
        let operation_ref = self.cx.operation(operation);
        let values = operation_ref
            .results()
            .iter()
            .copied()
            .chain(
                operation_ref
                    .operands()
                    .iter()
                    .filter_map(|&o| self.cx.operand(o).value),
            )
            .filter(|&v| self.cx.value(v).ty != crate::mir::Type::State);
        for value in values {
            if matches!(matchers::value_type(self.cx, value), LlvmType::X86Fp80) {
                return Err("x87 floating-point values are not selected yet".into());
            }
        }
        Ok(())
    }

    pub(super) fn select_fp_binary(
        &mut self,
        operation: OperationId,
        op: GenericOp,
    ) -> Result<Selected> {
        self.refuse_fp80(operation)?;
        let result = matchers::result_value(self.cx, operation);
        let width = match matchers::value_type(self.cx, result) {
            LlvmType::Float => 32,
            LlvmType::Double => 64,
            other => return Err(format!("Unsupported floating-point type {other:?}")),
        };
        let (register, memory) = match (op, width) {
            (GenericOp::Fadd, 32) => (ADDSSrr, ADDSSrm),
            (GenericOp::Fadd, _) => (ADDSDrr, ADDSDrm),
            (GenericOp::Fsub, 32) => (SUBSSrr, SUBSSrm),
            (GenericOp::Fsub, _) => (SUBSDrr, SUBSDrm),
            (GenericOp::Fmul, 32) => (MULSSrr, MULSSrm),
            (GenericOp::Fmul, _) => (MULSDrr, MULSDrm),
            _ => (DIVSSrr, DIVSSrm),
        };
        let (register, memory) = if op == GenericOp::Fdiv && width == 64 {
            (DIVSDrr, DIVSDrm)
        } else {
            (register, memory)
        };
        let inputs = matchers::data_inputs(self.cx, operation);
        let (mut lhs, mut matched) = self.match_binary_load(
            inputs[0],
            inputs[1],
            matches!(op, GenericOp::Fadd | GenericOp::Fmul),
        )?;
        if op == GenericOp::Fadd
            && matched
                .as_ref()
                .is_none_or(|(load, _)| self.is_independent_load(*load))
        {
            // The add is pure in LLVM's default FP environment. Move it to the volatile read's
            // state, rather than moving or contracting that read.
            for (source, other) in [(inputs[1], inputs[0]), (inputs[0], inputs[1])] {
                let Some(candidate) = matchers::defining_op(self.cx, source) else {
                    continue;
                };
                let volatile = matches!(matchers::generic(self.cx, candidate),
                    GenericProps::Load(l) if l.volatile);
                if GenericOp::from_id(self.cx.opcode(candidate)) != Some(GenericOp::Load)
                    || !volatile
                {
                    continue;
                }
                let fold = Fold {
                    hoist_consumer: Some(operation),
                    preserve_volatile: true,
                    ..Fold::default()
                };
                if let Some(folded) = self.match_load_address_operand(source, &fold)? {
                    lhs = other;
                    matched = Some(folded);
                    break;
                }
            }
        }
        let block = self.parent(operation);
        match matched {
            Some((load, address)) => {
                let state = self.state_input(load);
                let first = self.input_of(lhs);
                let builder = MachineBuilder::new(memory, block)
                    .state(Input::Later(state))
                    .reg("src1", first);
                let builder = self.with_address(builder, "src2", &address, false)?;
                let built = self.build(builder)?;
                self.map_state(
                    load,
                    Selected::Value(built.state().expect("the memory form's state")),
                );
                Ok(Selected::Value(built.result("dst")))
            }
            None => {
                let (first, second) = (self.input_of(lhs), self.input_of(inputs[1]));
                let built = self.build(
                    MachineBuilder::new(register, block)
                        .reg("src1", first)
                        .reg("src2", second),
                )?;
                Ok(Selected::Value(built.result("dst")))
            }
        }
    }

    /// `g.fconst`: only zero is selected, as the idiom `xorps`; the rest was legalized away.
    pub(super) fn select_fconst(&mut self, operation: OperationId) -> Result<Selected> {
        let result = matchers::result_value(self.cx, operation);
        let ty = matchers::value_type(self.cx, result);
        let GenericProps::FConst(constant) = matchers::generic(self.cx, operation).clone() else {
            return Err("an fconst without its value".into());
        };
        if ty == LlvmType::X86Fp80 {
            let llvm = ty.to_llvm().expect("an LLVM type");
            let bits = crate::llvm_text::floating::parse_value_literal(llvm.get(), &constant.text)
                .ok_or_else(|| format!("an fp80 constant {}", constant.text))?;
            let result = self.bits128(bits)?;
            if !self
                .fp80_constants
                .iter()
                .any(|&(value, _)| value == result)
            {
                self.fp80_constants.push((result, bits));
            }
            return Ok(Selected::Value(result));
        }
        if matches!(ty, LlvmType::Half | LlvmType::BFloat) {
            // A `half` argument of a call: its bits in the low 16 of an XMM.
            let llvm = ty.to_llvm().expect("an LLVM type");
            let bits = crate::llvm_text::floating::parse_value_literal(llvm.get(), &constant.text)
                .ok_or("a half-precision constant")?;
            return Ok(Selected::Value(self.bits128(bits)?));
        }
        let digits = constant.text.trim().trim_start_matches('-');
        let zero = digits.strip_prefix("0x").is_some_and(|rest| {
            rest.split(['p', 'P'])
                .next()
                .is_some_and(|m| !m.is_empty() && m.chars().all(|c| c == '0' || c == '.'))
        });
        if !matches!(ty, LlvmType::Float | LlvmType::Double)
            || !zero
            || constant.text.trim().starts_with('-')
        {
            return Err("Nonzero FP constant requires legalization".into());
        }
        let entry = self.entry;
        Ok(Selected::Value(
            self.build(MachineBuilder::new(V_SET0, entry))?
                .result("dst"),
        ))
    }

    /// `ptrtoint` keeps the 64-bit value.
    pub(super) fn select_ptrtoint(&mut self, operation: OperationId) -> Result<Selected> {
        Ok(Selected::Forward(
            matchers::data_inputs(self.cx, operation)[0],
        ))
    }

    /// `inttoptr` zero-extends a narrow integer: forwarding a truncated value could expose stale
    /// high register bits to an address operand.
    pub(super) fn select_inttoptr(&mut self, operation: OperationId) -> Result<Selected> {
        let source = matchers::data_inputs(self.cx, operation)[0];
        if matches!(
            matchers::value_type(self.cx, source),
            LlvmType::Vector { .. }
        ) {
            // Vector legalization keeps only casts between qword lanes, which are bitcasts.
            return Ok(Selected::Forward(source));
        }
        let bits = self.gpr_bits(source)?;
        let (register, memory) = match bits {
            64 => return Ok(Selected::Forward(source)),
            32 => (MOV32rr, MOV32rm),
            16 => (MOVZX32rr16, MOVZX32rm16),
            8 => (MOVZX32rr8, MOVZX32rm8),
            _ => return Err("Integer-to-pointer conversion width not supported".into()),
        };
        self.extension_move(operation, register, memory)
    }

    /// `unreachable`: the end of a block that control never leaves, one of the terminators of
    /// `regalloc/trap.rs`: `ud2` behind `llvm.trap` and where the policy asks for one, on Mach-O
    /// also unless it follows a call that does not return, otherwise no instruction.
    pub(super) fn select_unreachable(&mut self, operation: OperationId) -> Result<Selected> {
        let attributes = self.source.attributes.as_deref().unwrap_or("");
        let unwind_table = attributes.contains("uwtable")
            || !attributes.split_whitespace().any(|a| a == "nounwind")
            || self.source.personality.is_some();
        let source_block = self
            .cx
            .operation(operation)
            .block
            .expect("a placed unreachable");
        let block = self.block(source_block);
        let state = self.state_input(operation);
        let before = matchers::defining_op(self.cx, state);
        // `llvm.trap` has no instruction of its own: the `unreachable` behind it provides the trap.
        let trap = self.policy.trap_unreachable
            || before.is_some_and(|call| {
                matchers::callee_name(self.cx, call).is_some_and(|name| name == "llvm.trap")
            })
            || self.policy.object_format == crate::x86::policy::ObjectFormat::MachO
                && !before.is_some_and(|call| {
                    crate::isel::call_state::is_noreturn_call(self.cx, self.data, call)
                });
        if unwind_table {
            // The terminator keeps the caller's values of the callee-saved registers alive up to
            // it.
            let opcode = if trap { TRAP_KEEP } else { UNREACHABLE_KEEP };
            let mut builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
            for name in ["rbp", "r15", "r14", "r13", "r12", "rbx"] {
                // A register the convention does not save (preserve_none's RBX and R12 to R15)
                // reads an uncommitted ARBITRARY, which takes no register.
                let value = match self.callee_saved(name) {
                    Some(saved) => saved.entry,
                    None => self.undef_value(crate::x86::registers::CLS_GR64, block),
                };
                builder = builder.reg(name, Input::Now(value));
            }
            let built = self.build(builder)?;
            return Ok(Selected::Value(built.state().expect("a trap's state")));
        }
        let opcode = if trap { TRAP } else { UNREACHABLE };
        let built = self.build(MachineBuilder::new(opcode, block).state(Input::Later(state)))?;
        Ok(Selected::Value(built.state().expect("a trap's state")))
    }

    pub(super) fn select_freeze(&mut self, operation: OperationId) -> Result<Selected> {
        self.refuse_fp80(operation)?;
        let operand = matchers::data_inputs(self.cx, operation)[0];
        let result = matchers::result_value(self.cx, operation);
        if matchers::matches(self.cx, operand, &[GenericOp::Arbitrary]) {
            // freeze(undef): the freeze's readers all read the one instance made for the undef,
            // which only the freeze reads; it stays uncommitted where they are one read in its
            // block.
            return Ok(Selected::Forward(operand));
        }
        if matchers::is_undef_or_poison(self.cx, operand) {
            let entry = self.entry;
            if matches!(
                matchers::value_type(self.cx, result),
                LlvmType::Float | LlvmType::Double
            ) {
                return Ok(Selected::Value(
                    self.build(MachineBuilder::new(V_SET0, entry))?
                        .result("dst"),
                ));
            }
            let bits = self.gpr_bits(result)?;
            return Ok(Selected::Value(
                self.int_constant(&num_bigint::BigInt::from(0), bits)?,
            ));
        }
        Ok(Selected::Forward(operand))
    }

    pub(super) fn select_scalar_bitcast(&mut self, operation: OperationId) -> Result<Selected> {
        self.refuse_fp80(operation)?;
        let source = matchers::data_inputs(self.cx, operation)[0];
        let result = matchers::result_value(self.cx, operation);
        let (source_type, dest_type) = (
            matchers::value_type(self.cx, source),
            matchers::value_type(self.cx, result),
        );
        if source_type == dest_type {
            return Ok(Selected::Forward(source));
        }
        let half = |ty: &LlvmType| matches!(ty, LlvmType::Half | LlvmType::BFloat);
        if half(&dest_type)
            && source_type == LlvmType::Integer(16)
            && let Some(lane) = self.low_word(source)?
        {
            return Ok(Selected::Forward(lane));
        }
        let opcode = match (&source_type, &dest_type) {
            // A `half` or `bfloat` argument or result is the low 16 bits of an XMM register
            // (`x86/abi.rs`), its bits the low 16 of a general register, above which neither
            // defines anything.
            (source, dest) if half(source) || half(dest) => {
                if source_type != LlvmType::Integer(16) && dest_type != LlvmType::Integer(16) {
                    return Err("Unsupported half-precision bitcast".into());
                }
                if half(source) {
                    MOVPDI2DIrr
                } else {
                    MOVDI2PDIrr
                }
            }
            (LlvmType::Float, LlvmType::Integer(32)) => MOVPDI2DIrr,
            (LlvmType::Double, LlvmType::Integer(64)) => MOVPQIto64rr,
            (LlvmType::Integer(32), LlvmType::Float) => MOVDI2PDIrr,
            (LlvmType::Integer(64), LlvmType::Double) => MOV64toPQIrr,
            (LlvmType::Float | LlvmType::Double, _) | (_, LlvmType::Float | LlvmType::Double) => {
                return Err("Unsupported floating-point bitcast".into());
            }
            _ => return Err("Unsupported bitcast".into()),
        };
        let block = self.parent(operation);
        let input = self.input_of(source);
        Ok(Selected::Value(
            self.build(MachineBuilder::new(opcode, block).reg("src", input))?
                .result("dst"),
        ))
    }

    /// A cast between address space zero and a segment's keeps the 64-bit value: only how a
    /// memory access uses it changes.
    pub(super) fn select_addrspacecast(&mut self, operation: OperationId) -> Result<Selected> {
        let source: ValueId = matchers::data_inputs(self.cx, operation)[0];
        let result = matchers::result_value(self.cx, operation);
        for ty in [
            matchers::value_type(self.cx, source),
            matchers::value_type(self.cx, result),
        ] {
            match ty {
                LlvmType::Pointer { address_space }
                    if address_space == 0 || matches!(address_space, 256..=258) => {}
                LlvmType::Pointer { address_space } => {
                    return Err(format!(
                        "Unsupported addrspacecast with address space {address_space}"
                    ));
                }
                _ => return Err("Unsupported addrspacecast of a pointer vector".into()),
            }
        }
        Ok(Selected::Forward(source))
    }
}
