//! Which rule selects which source operation (Python's `VALUE_RULES` and `STATE_RULES`).
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::mir::GenericOp;

impl Selector<'_> {
    /// Select the source value `value`: a block argument, or the result of an operation.
    pub(super) fn select_value(&mut self, value: ValueId) -> Result<Selected> {
        let operation = match self.cx.value(value).owner {
            ValueProducer::Block(source_block) => {
                self.add_block_arguments(source_block)?;
                return match self.value_map.get(&value) {
                    Some(&new) => Ok(Selected::Value(new)),
                    None => Err("a block argument was not given a value".into()),
                };
            }
            ValueProducer::Operation(operation) => operation,
        };
        let opcode = self.cx.opcode(operation);
        let Some(op) = GenericOp::from_id(opcode) else {
            if let Some(x86_op) = crate::mir::x86_ops::X86Op::from_id(opcode) {
                return match x86_op {
                    crate::mir::x86_ops::X86Op::ThreadPointer
                    | crate::mir::x86_ops::X86Op::TlsOffset
                    | crate::mir::x86_ops::X86Op::TlsAddress
                    | crate::mir::x86_ops::X86Op::TlsModuleBase
                    | crate::mir::x86_ops::X86Op::TlsDescriptor
                    | crate::mir::x86_ops::X86Op::TlvAddress => self.select_tls(operation, x86_op),
                    _ => self.select_x86_op(operation, x86_op),
                };
            }
            return Err(format!(
                "No x86 value rewrite for {}",
                self.cx.op_name(opcode).name
            ));
        };
        if matches!(op, GenericOp::AddCarry | GenericOp::SubBorrow) {
            return self.select_carry_value(value);
        }
        let outer = (self.ymm, self.zmm);
        self.ymm = self.is_ymm_operation(operation);
        self.zmm = self.is_zmm_operation(operation);
        // An error names the innermost operation it was found in.
        let result = self
            .select_value_operation(operation, op)
            .map_err(|message| {
                // Inline assembly reports its own diagnostic, including all
                // reasons for rejecting the alternatives, in column order.
                if matches!(op, GenericOp::InlineAsmCall | GenericOp::InlineAsmCallBr)
                    || message.contains("(while selecting ")
                {
                    message
                } else {
                    format!("{message} (while selecting g.{})", op.spelling())
                }
            });
        (self.ymm, self.zmm) = outer;
        result
    }

    fn select_value_operation(
        &mut self,
        operation: OperationId,
        op: GenericOp,
    ) -> Result<Selected> {
        if matches!(
            op,
            GenericOp::Fadd
                | GenericOp::Fsub
                | GenericOp::Fmul
                | GenericOp::Fdiv
                | GenericOp::Fneg
                | GenericOp::Fcmp
                | GenericOp::Fpext
                | GenericOp::Fptrunc
                | GenericOp::Sitofp
                | GenericOp::Uitofp
                | GenericOp::Fptosi
                | GenericOp::Fptoui
                | GenericOp::Freeze
                | GenericOp::Select
        ) && let Some(selected) = self.select_fp80_value(operation, op)?
        {
            return Ok(selected);
        }
        if op == GenericOp::Fma {
            return self.select_fma(operation);
        }
        if let Some(selected) = self.select_vector_value(operation)? {
            return Ok(selected);
        }
        match op {
            GenericOp::Constant => self.select_vector_constant(operation),
            GenericOp::Iconst => self.select_iconst(operation),
            GenericOp::Undef | GenericOp::Poison | GenericOp::Arbitrary => {
                self.select_undef(operation)
            }
            GenericOp::Global => self.select_global(operation),
            GenericOp::PtrAdd => self.select_ptr_add(operation),
            GenericOp::Alloca => self.select_alloca_value(operation),
            GenericOp::Load => self.select_load_value(operation),
            GenericOp::Call => self.select_call_value(operation),
            GenericOp::Invoke => self.select_invoke_value(operation),
            GenericOp::VaArg => self.select_va_arg_value(operation),
            GenericOp::InlineAsmCall => self.select_inline_asm_value(operation),
            GenericOp::InlineAsmCallBr => self.asm_goto_value(operation),
            GenericOp::Icmp => self.select_icmp(operation),
            GenericOp::WideCompare => self.select_wide_compare(operation),
            GenericOp::BitTest => self.select_bit_test(operation),
            GenericOp::Fcmp => self.select_fcmp(operation),
            GenericOp::Fpext
            | GenericOp::Fptrunc
            | GenericOp::Sitofp
            | GenericOp::Uitofp
            | GenericOp::Fptosi
            | GenericOp::Fptoui => self.select_fp_conversion(operation, op),
            GenericOp::Select => self.select_select(operation),
            GenericOp::Zext => self.select_zext(operation),
            GenericOp::Sext => self.select_sext(operation),
            GenericOp::Trunc => self.select_trunc(operation),
            GenericOp::Add => self.select_add(operation),
            GenericOp::Sub => self.select_sub(operation),
            GenericOp::Mul => self.select_mul(operation),
            GenericOp::Sdiv | GenericOp::Udiv | GenericOp::Srem | GenericOp::Urem => {
                self.select_divrem_value(operation)
            }
            GenericOp::Shl => self.select_shl(operation),
            GenericOp::Lshr => self.select_lshr(operation),
            GenericOp::Ashr => self.select_ashr(operation),
            GenericOp::And => self.select_and(operation),
            GenericOp::Or => self.select_or(operation),
            GenericOp::Xor => self.select_xor(operation),
            GenericOp::BuiltinCall => self.select_builtin_value(operation),
            GenericOp::ExtractInteger | GenericOp::ExtractValue => {
                self.select_extract_integer(operation)
            }
            GenericOp::UmulHigh => self.select_umul_high(operation),
            GenericOp::AtomicRmw => Ok(Selected::Value(self.select_atomic_rmw(operation)?.1)),
            GenericOp::Gather => Ok(Selected::Value(self.select_gather(operation)?.1)),
            GenericOp::Bswap => self.select_bswap(operation),
            GenericOp::Fadd | GenericOp::Fsub | GenericOp::Fmul | GenericOp::Fdiv => {
                self.select_fp_binary(operation, op)
            }
            GenericOp::Freeze => self.select_freeze(operation),
            GenericOp::Fconst => self.select_fconst(operation),
            GenericOp::Ptrtoint | GenericOp::Ptrtoaddr => self.select_ptrtoint(operation),
            GenericOp::Inttoptr => self.select_inttoptr(operation),
            GenericOp::Bitcast => self.select_scalar_bitcast(operation),
            GenericOp::AddrSpaceCast => self.select_addrspacecast(operation),
            GenericOp::Fneg => Err("Scalar FNeg must be lowered before selection".into()),
            _ => Err(format!("No x86 value rewrite for g.{}", op.spelling())),
        }
    }

    /// Select the source instruction `instruction` for its state: a terminator hands on none.
    pub(super) fn select_state(&mut self, instruction: OperationId) -> Result<Selected> {
        let opcode = self.cx.opcode(instruction);
        if crate::mir::x86_ops::X86Op::from_id(opcode)
            == Some(crate::mir::x86_ops::X86Op::CmpXchgPair)
        {
            return self.select_cmpxchg_pair(instruction);
        }
        let Some(op) = GenericOp::from_id(opcode) else {
            return Err(format!(
                "No x86 state rewrite for {}",
                self.cx.op_name(opcode).name
            ));
        };
        let outer = (self.ymm, self.zmm);
        self.ymm = self.is_ymm_operation(instruction);
        self.zmm = self.is_zmm_operation(instruction);
        let result = self.select_state_operation(instruction, op);
        (self.ymm, self.zmm) = outer;
        result
    }

    fn select_state_operation(
        &mut self,
        instruction: OperationId,
        op: GenericOp,
    ) -> Result<Selected> {
        match op {
            GenericOp::Br => self.select_br(instruction),
            GenericOp::IndirectBr => self.select_indirect_br(instruction),
            GenericOp::JumpTable => self.select_jump_table(instruction),
            GenericOp::Invoke => self.select_invoke(instruction),
            GenericOp::VaArg => self.select_va_arg_state(instruction),
            GenericOp::InlineAsmCall => self.select_inline_asm_state(instruction),
            GenericOp::InlineAsmCallBr => self.select_asm_goto(instruction),
            GenericOp::LoopInfinite => self.select_loop_infinite(instruction),
            GenericOp::AbnormalDispatch => self.select_abnormal_dispatch(instruction),
            GenericOp::Fence => self.select_fence(instruction),
            GenericOp::Return => self.select_return(instruction),
            GenericOp::Sdiv | GenericOp::Udiv | GenericOp::Srem | GenericOp::Urem => {
                self.select_divrem_state(instruction)
            }
            GenericOp::Alloca => self.select_alloca_state(instruction),
            GenericOp::Load => self.select_load_state(instruction),
            GenericOp::Store => self.select_store(instruction),
            GenericOp::BuiltinCall => self.select_builtin_state(instruction),
            GenericOp::Call => self.select_call_state(instruction),
            GenericOp::Gather => Ok(self.select_gather(instruction)?.0),
            GenericOp::Scatter => self.select_scatter(instruction),
            GenericOp::Unreachable => self.select_unreachable(instruction),
            GenericOp::AtomicRmw => Ok(self.select_atomic_rmw(instruction)?.0),
            GenericOp::AtomicCmpXchg => self.select_cmpxchg(instruction),
            _ => Err(format!("No x86 state rewrite for g.{}", op.spelling())),
        }
    }
}

/// Intrinsics LLVM's SelectionDAGBuilder discards: optimizer facts and markers without code.
pub(super) fn is_discarded_intrinsic(name: &str) -> bool {
    matches!(
        name,
        "llvm.assume"
            | "llvm.experimental.noalias.scope.decl"
            | "llvm.sideeffect"
            | "llvm.var.annotation"
    ) || name.starts_with("llvm.var.annotation.")
        || name.starts_with("llvm.invariant.end.")
}

impl Selector<'_> {
    /// The state of an intrinsic call: the discarded ones pass the state on.
    pub(super) fn select_builtin_state(&mut self, call: OperationId) -> Result<Selected> {
        self.select_builtin(call)
    }
}
