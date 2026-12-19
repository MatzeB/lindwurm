//! Allocas that move the stack pointer, `llvm.stacksave` and `llvm.stackrestore`, and the
//! stack-argument areas of calls in a function that has them (Python `_isel_dynamic_stack.py`).
//!
//! An alloca outside the entry block, or of a size known only at run time, is dynamic: every
//! execution takes new memory below the stack pointer. `select_dynamic_alloca` subtracts its bytes
//! from a copy of RSP, or from the previous alloca's pointer in the block, which equals RSP then,
//! copies the difference into RSP and the new RSP out as the pointer, so that whatever uses the
//! pointer follows the write. The write and the copies out of it take the state of their alloca or
//! call (`thread_stack_state`). RSP is one register holding a new value after every such copy, so
//! `thread_stack_pointer` gives it SSA form once selection has built the whole CFG.
//!
//! An invoke cannot release its area behind it, being a terminator, and the unwinder enters its
//! landing pad with RSP as it was at the call: `save_stack_around_invokes()` saves RSP before
//! each invoke with stack arguments and restores it at the start of both successors, as
//! `llvm.stacksave` and `llvm.stackrestore`.

use super::{Result, Selected, Selector};
use crate::ir::ValueProducer;
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::calls::build_call_properties;
use crate::isel::generic_build::{ResultType, build, build_values};
use crate::isel::generic_rewrite::GenericExtra;
use crate::isel::rewrite::RewriteContext;
use crate::isel::rewrite::matchers;
use crate::mir::generic::Fields;
use crate::mir::state::{input_state, state_operand, state_result};
use crate::mir::{
    ClassConstraint, FixedRegister, FunctionProperty, GenericOp, GenericProps, Type, add_mi_operand,
};
use crate::mir::{LlvmType, MIFunction};
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::{ConstantAddress, PropValue};
use crate::x86::registers::{R_EFLAGS, Register};

const STACK_ALIGNMENT: i64 = 16;

/// The operations that read RSP or write it, in program order: true for a read of the first
/// operand, which threading sets, false for a write of the first result.
pub type StackAccess = (OperationId, bool);

fn rsp_type() -> Type {
    Type::Register(FixedRegister {
        register: Register::by_text_name("rsp").expect("rsp"),
        subregister: None,
        early_clobber: false,
    })
}

/// `"stacksave"` or `"stackrestore"` for a call of that intrinsic.
pub fn stack_intrinsic(cx: &crate::mir::Context, operation: OperationId) -> Option<&'static str> {
    if cx.opcode(operation) != GenericOp::BuiltinCall.id() {
        return None;
    }
    let name = matchers::callee_name(cx, operation)?;
    ["stacksave", "stackrestore"].into_iter().find(|intrinsic| {
        name == format!("llvm.{intrinsic}") || name == format!("llvm.{intrinsic}.p0")
    })
}

fn pointer_type() -> LlvmType {
    LlvmType::Pointer { address_space: 0 }
}

/// Whether the generic `alloca` moves the stack pointer: outside the entry block, of a size known
/// only at run time, or aligned beyond the stack's 16 bytes, which `lower_dynamic_allocas()` has
/// marked (Python `is_dynamic_alloca`).
fn is_dynamic_alloca(cx: &crate::mir::Context, function: &MIFunction, alloca: OperationId) -> bool {
    let count = matchers::operand_value(cx, cx.operation(alloca).operands()[0]);
    let GenericProps::Alloca(props) = matchers::generic(cx, alloca) else {
        return true;
    };
    cx.operation(alloca).block != function.entry(cx)
        || matchers::int_constant(cx, count).is_none()
        || props.dynamic_size_lowered
}

/// Required RSP alignment before the call pushes its return address.
pub(super) fn call_area_alignment(convention: &crate::x86::abi::CallingConvention) -> i64 {
    convention
        .argument_locations
        .iter()
        .filter_map(|location| match location {
            crate::x86::abi::Location::Block { align, .. } => Some(*align),
            _ => None,
        })
        .fold(STACK_ALIGNMENT, i64::max)
}

/// Whether an outgoing byval area may need to realign RSP.
pub(super) fn has_overaligned_call(
    cx: &crate::mir::Context,
    data: Option<&crate::llvm_ir::Module>,
    layout: &crate::llvm_ir::DataLayout,
    function: &MIFunction,
) -> Result<bool> {
    for &block in function.blocks(cx) {
        for &call in cx.block(block).operations() {
            let opcode = cx.opcode(call);
            if opcode != GenericOp::Call.id() && opcode != GenericOp::Invoke.id() {
                continue;
            }
            let view = matchers::call_view(cx, call).ok_or("a call without its record")?;
            for index in 0..view.num_arguments as usize {
                if super::memory_arguments::is_byval(cx, data, call, index)
                    && super::memory_arguments::byval_source_alignment(
                        cx, data, layout, call, index,
                    )? > STACK_ALIGNMENT as u64
                {
                    return Ok(true);
                }
            }
        }
    }
    Ok(false)
}

/// In a function with a dynamic stack, call `llvm.stacksave` before each invoke that passes
/// arguments on the stack and `llvm.stackrestore` of what it saved at the start of its landing
/// pad and of a new block on its normal edge, which release the invoke's argument area on either
/// path; whether there was one. An edge into the dispatch block of abnormal edges gets none: the
/// `longjmp` taking it restores the stack pointer. `vector_bits` is the widest vector register
/// the calling convention passes in.
pub fn save_stack_around_invokes(
    cx: &mut RewriteContext<'_, GenericExtra>,
    vector_bits: u32,
) -> Result<bool> {
    let blocks = cx.function.blocks(cx.context).to_vec();
    let dynamic = blocks.iter().any(|&block| {
        cx.context
            .block(block)
            .operations()
            .iter()
            .any(|&instruction| {
                (cx.context.opcode(instruction) == GenericOp::Alloca.id()
                    && is_dynamic_alloca(cx.context, cx.function, instruction))
                    || stack_intrinsic(cx.context, instruction) == Some("stackrestore")
            })
    });
    if !dynamic && !has_overaligned_call(cx.context, cx.data.as_ref(), &cx.layout, cx.function)? {
        return Ok(false);
    }
    let mut invokes = Vec::new();
    for &block in &blocks {
        let Some(invoke) = cx.context.block(block).terminator() else {
            continue;
        };
        if cx.context.opcode(invoke) == GenericOp::Invoke.id()
            && stack_argument_bytes(cx, invoke, vector_bits)? != 0
        {
            invokes.push(invoke);
        }
    }
    for &invoke in &invokes {
        if crate::isel::returns_twice::returns_twice(cx.context, cx.data.as_ref(), invoke) {
            // Its normal edge enters its arrival, which the dispatch block enters too; no block
            // may come between (`arrival_call`).
            return Err(
                "A returns-twice call with stack arguments in a function with a dynamic stack"
                    .into(),
            );
        }
        let block = cx
            .context
            .operation(invoke)
            .block
            .expect("an invoke in a block");
        let incoming = state_operand(cx.context, invoke);
        let incoming_value = cx.context.operand(incoming).value.expect("a state");
        let mut fields = Fields::new()
            .function_type(&LlvmType::Function {
                result: Box::new(pointer_type()),
                parameters: Vec::new(),
                variadic: false,
            })
            .num_arguments(0);
        fields.set("callee_name", "llvm.stacksave.p0".to_string());
        let properties = build_call_properties(GenericOp::BuiltinCall, fields, None)?;
        let saved_values = build_values(
            cx.context,
            block,
            GenericOp::BuiltinCall,
            [pointer_type().result_type(), Type::State],
            &[incoming_value],
            properties,
        );
        let (saved, saved_state) = (saved_values[0], saved_values[1]);
        cx.context.set_operand(incoming, Some(saved_state));
        let after = state_result(cx.context, invoke);
        let normal_edge = cx.context.block(block).outgoing()[0];
        let normal = crate::x86::passes::split_edge(cx.context, cx.function, normal_edge);
        let restored = restore_stack(cx.context, normal, saved, after)?;
        let out = cx.context.block(normal).outgoing()[0];
        for operand in cx.context.edge(out).operands().to_vec() {
            if cx.context.operand(operand).value == Some(after) {
                cx.context.set_operand(operand, Some(restored));
            }
        }
        build(
            cx.context,
            normal,
            GenericOp::Br,
            &[],
            crate::mir::generic::Branch::new(),
        );
        // The landing pad, where there is one; the edge into the dispatch block takes the jump
        // of a `longjmp`, which sets the stack pointer of its destination itself
        // (doc/returns_twice.md).
        let side_edges: Vec<_> = cx.context.block(block).outgoing()[1..].to_vec();
        for edge in side_edges {
            let pad = cx.context.edge(edge).dest;
            if crate::mir::returns_twice::is_dispatch(cx.context, pad) {
                continue;
            }
            let entry_state = cx.context.block(pad).arguments()[0];
            let restored = restore_stack(cx.context, pad, saved, entry_state)?;
            cx.context.replace_uses_with(entry_state, Some(restored));
            let ValueProducer::Operation(restore) = cx.context.value(restored).owner else {
                unreachable!("a restore's state result")
            };
            let operand = state_operand(cx.context, restore);
            cx.context.set_operand(operand, Some(entry_state));
        }
    }
    Ok(!invokes.is_empty())
}

/// `llvm.stackrestore` of `saved` in `block`, taking `state`; its state.
fn restore_stack(
    context: &mut crate::mir::Context,
    block: BlockId,
    saved: ValueId,
    state: ValueId,
) -> Result<ValueId> {
    let mut fields = Fields::new()
        .function_type(&LlvmType::Function {
            result: Box::new(LlvmType::Void),
            parameters: vec![pointer_type()],
            variadic: false,
        })
        .num_arguments(1);
    fields.set("callee_name", "llvm.stackrestore.p0".to_string());
    let properties = build_call_properties(GenericOp::BuiltinCall, fields, None)?;
    Ok(build_values(
        context,
        block,
        GenericOp::BuiltinCall,
        [Type::State],
        &[saved, state],
        properties,
    )[0])
}

/// The bytes of stack arguments `call` passes, as selection's `call_convention()` decides them
/// for a call without an ABI plan.
fn stack_argument_bytes(
    cx: &RewriteContext<'_, GenericExtra>,
    call: OperationId,
    vector_bits: u32,
) -> Result<i64> {
    let view = matchers::call_view(cx.context, call).ok_or("a call without its record")?;
    let Type::Llvm(text) = view.function_type else {
        return Err("a call without its function type".into());
    };
    let LlvmType::Function { result, .. } = LlvmType::from_mir_text(text) else {
        return Err("a call without its function type".into());
    };
    let result = result.resolved().into_owned();
    let convention = super::calls::decided_call_convention(
        cx.context,
        cx.data.as_ref(),
        &cx.layout,
        call,
        &view,
        &result,
        false,
        vector_bits,
    )?;
    Ok(super::calls::stack_end(&convention))
}

/// Whether `save_stack_around_invokes()` saved RSP before `invoke`.
pub(super) fn saves_stack_before(cx: &crate::mir::Context, invoke: OperationId) -> bool {
    let state = input_state(cx, invoke);
    matches!(
        cx.value(state).owner,
        ValueProducer::Operation(owner) if stack_intrinsic(cx, owner) == Some("stacksave")
    )
}

impl Selector<'_> {
    fn entry_stack_pointer(&self) -> ValueId {
        self.callee_saved("rsp").expect("rsp is kept").entry
    }

    fn copy_stack_pointer(&mut self, block: BlockId) -> Result<ValueId> {
        let rsp = self.entry_stack_pointer();
        self.register_move(block, MOV64rr, rsp)
    }

    fn owner(&self, value: ValueId) -> OperationId {
        match self.cx.value(value).owner {
            crate::ir::ValueProducer::Operation(operation) => operation,
            _ => unreachable!("an instruction's result"),
        }
    }

    /// Select every dynamic alloca, stacksave and stackrestore in program order, recording the
    /// operations that read and write RSP.
    pub(super) fn select_dynamic_allocas(&mut self) -> Result<()> {
        let entry = self.source.entry(self.cx);
        let blocks = self.source.blocks(self.cx).to_vec();
        for block in blocks {
            // A selected value equal to RSP at this point of the block.
            let mut base: Option<ValueId> = None;
            let mut saved = false;
            for instruction in self.cx.block(block).operations().to_vec() {
                if self.cx.opcode(instruction) == GenericOp::Alloca.id()
                    && self.is_dynamic_alloca(instruction)
                {
                    let size = matchers::operand_value(
                        self.cx,
                        self.cx.operation(instruction).operands()[0],
                    );
                    if saved
                        && Some(block) == entry
                        && matchers::int_constant(self.cx, size).is_some()
                    {
                        // An over-aligned static alloca has to outlive any restore, as if it were
                        // in the frame.
                        return Err("An alloca aligned beyond 16 bytes after llvm.stacksave".into());
                    }
                    let (pointer, accesses) = self.select_dynamic_alloca(instruction, base)?;
                    base = Some(pointer);
                    self.stack_accesses.insert(instruction, accesses);
                } else {
                    match stack_intrinsic(self.cx, instruction) {
                        Some("stacksave") => {
                            saved = true;
                            let (value, accesses) = self.select_stack_save(instruction, base)?;
                            base = Some(value);
                            self.stack_accesses.insert(instruction, accesses);
                        }
                        Some("stackrestore") => {
                            let accesses = self.select_stack_restore(instruction)?;
                            self.stack_accesses.insert(instruction, accesses);
                            // The next reader copies RSP again, which orders it after the restore.
                            base = None;
                        }
                        _ => {}
                    }
                }
            }
        }
        Ok(())
    }

    /// Subtract the alloca's bytes from `base` and copy the difference into RSP; the pointer is a
    /// copy of the new RSP. `base` is a value equal to RSP, or none for a copy of RSP.
    fn select_dynamic_alloca(
        &mut self,
        alloca: OperationId,
        base: Option<ValueId>,
    ) -> Result<(ValueId, Vec<StackAccess>)> {
        self.function
            .properties
            .insert(FunctionProperty::DynamicStack);
        let block = self.parent(alloca);
        let mut accesses = Vec::new();
        let base = match base {
            Some(base) => base,
            None => {
                let copy = self.copy_stack_pointer(block)?;
                accesses.push((self.owner(copy), true));
                copy
            }
        };
        let size = matchers::operand_value(self.cx, self.cx.operation(alloca).operands()[0]);
        let built = if let Some(constant) = matchers::int_constant(self.cx, size).cloned() {
            let value =
                i128::try_from(&constant).map_err(|_| "an alloca size that is not an immediate")?;
            self.build(
                MachineBuilder::new(SUB64ri32, block)
                    .imm("src2", value)
                    .reg("src1", Input::Now(base)),
            )?
        } else {
            let size_input = self.input_of(size);
            self.build(
                MachineBuilder::new(SUB64rr, block)
                    .reg("src1", Input::Now(base))
                    .reg("src2", size_input),
            )?
        };
        let mut difference = built.result("dst");
        let GenericProps::Alloca(props) = matchers::generic(self.cx, alloca).clone() else {
            return Err("an alloca without its record".into());
        };
        let alignment = if props.align != 0 {
            props.align
        } else {
            STACK_ALIGNMENT
        };
        if alignment > STACK_ALIGNMENT {
            let aligned = self.build(
                MachineBuilder::new(AND64ri32, block)
                    .imm("src2", i128::from(-alignment))
                    .reg("src1", Input::Now(difference)),
            )?;
            difference = aligned.result("dst");
        }
        let empty = matchers::int_constant(self.cx, size).is_some_and(|size| *size == 0.into());
        let write = if let Some(step) = self.policy.stack_probe_size
            && (!empty || alignment > STACK_ALIGNMENT)
        {
            let rsp = self.entry_stack_pointer();
            let probe = self.probe_dynamic_target(block, rsp, difference, step);
            accesses.push((probe, true));
            probe
        } else {
            let write =
                self.build(MachineBuilder::new(MOV64rr, block).reg("src", Input::Now(difference)))?;
            self.cx.set_value_type(write.result("dst"), rsp_type());
            write.op
        };
        let stack_pointer = self.cx.operation(write).results()[0];
        accesses.push((write, false));
        let pointer = self.register_move(block, MOV64rr, stack_pointer)?;
        self.stack_state_chains
            .insert(alloca, vec![write, self.owner(pointer)]);
        let result = matchers::result_value(self.cx, alloca);
        self.map_value(result, pointer);
        Ok((pointer, accesses))
    }

    /// `llvm.stacksave`: `base` if a value equal to RSP is at hand, else a copy of RSP, which takes
    /// the call's state so that the next write of RSP comes after it.
    fn select_stack_save(
        &mut self,
        call: OperationId,
        base: Option<ValueId>,
    ) -> Result<(ValueId, Vec<StackAccess>)> {
        let result = matchers::result_value(self.cx, call);
        if let Some(base) = base {
            self.stack_state_chains.insert(call, Vec::new());
            self.map_value(result, base);
            return Ok((base, Vec::new()));
        }
        let block = self.parent(call);
        let saved = self.copy_stack_pointer(block)?;
        let owner = self.owner(saved);
        self.stack_state_chains.insert(call, vec![owner]);
        self.map_value(result, saved);
        Ok((saved, vec![(owner, true)]))
    }

    /// `llvm.stackrestore`: copy the saved value into RSP, after whatever may still use the memory
    /// it releases.
    fn select_stack_restore(&mut self, call: OperationId) -> Result<Vec<StackAccess>> {
        self.function
            .properties
            .insert(FunctionProperty::DynamicStack);
        let block = self.parent(call);
        let saved = matchers::call_arguments(self.cx, call)[0];
        let input = self.input_of(saved);
        let write = self.build(MachineBuilder::new(MOV64rr, block).reg("src", input))?;
        self.cx.set_value_type(write.result("dst"), rsp_type());
        self.stack_state_chains.insert(call, vec![write.op]);
        Ok(vec![(write.op, false)])
    }

    /// The state of a dynamic alloca, stacksave or stackrestore threaded through the operations
    /// selected for it; none if it has none.
    pub(super) fn thread_stack_state(
        &mut self,
        instruction: OperationId,
    ) -> Result<Option<Selected>> {
        let Some(chain) = self.stack_state_chains.get(&instruction).cloned() else {
            return Ok(None);
        };
        let Some((&first, rest)) = chain.split_first() else {
            return Ok(Some(self.builtin_state(instruction)?));
        };
        let operand = add_mi_operand(self.cx, first, None, Some(Type::State));
        let input = self.state_input(instruction);
        self.set_or_enqueue_state(operand, input)?;
        let mut state = self.cx.add_result(first, Type::State);
        for &operation in rest {
            add_mi_operand(self.cx, operation, Some(state), Some(Type::State));
            state = self.cx.add_result(operation, Type::State);
        }
        Ok(Some(Selected::Value(state)))
    }

    /// Allocate `size` bytes for the stack arguments of `call` in a function with a dynamic stack,
    /// where the arrays start at RSP: a LEA of RSP minus them into RSP. With stricter alignment
    /// save the old RSP and round down the new one before writing it. Returns the new RSP, the
    /// resulting state, and the original RSP when it was saved; `release_call_area` restores the
    /// original stack pointer.
    pub(super) fn select_call_area(
        &mut self,
        call: OperationId,
        size: i64,
        alignment: i64,
        state: ValueId,
    ) -> Result<(ValueId, ValueId, Option<ValueId>)> {
        let rsp = self.entry_stack_pointer();
        let mut accesses = Vec::new();
        let mut original = None;
        let operation = if alignment > STACK_ALIGNMENT {
            let block = self.parent(call);
            let saved = self.copy_stack_pointer(block)?;
            original = Some(saved);
            let address = Address {
                constant: Some(ConstantAddress::offset(-size)),
                base: Some(Input::Now(saved)),
                ..Address::default()
            };
            let unaligned = self
                .build(MachineBuilder::new(LEA64r, block).address("src", address))?
                .result("dst");
            let target = self
                .build(
                    MachineBuilder::new(AND64ri32, block)
                        .imm("src2", i128::from(-alignment))
                        .reg("src1", Input::Now(unaligned)),
                )?
                .result("dst");
            accesses.push((self.owner(saved), true));
            if let Some(step) = self.policy.stack_probe_size {
                let probe = self.probe_dynamic_target(block, rsp, target, step);
                accesses.push((probe, true));
                self.add_stack_state(probe, state)?;
                probe
            } else {
                self.write_call_rsp(call, target, state)?
            }
        } else if let Some(step) = self.policy.stack_probe_size {
            let block = self.parent(call);
            assert!(size > 0);
            let address = Address {
                constant: Some(ConstantAddress::offset(-size)),
                base: Some(Input::Now(rsp)),
                ..Address::default()
            };
            let target = self.build(MachineBuilder::new(LEA64r, block).address("src", address))?;
            accesses.push((target.op, true));
            let probe = self.probe_dynamic_target(block, rsp, target.result("dst"), step);
            self.add_stack_state(probe, state)?;
            accesses.push((probe, true));
            probe
        } else {
            let adjust = self.adjust_stack_pointer(call, rsp, -size, state)?;
            accesses.push((adjust, true));
            adjust
        };
        accesses.push((operation, false));
        self.stack_accesses.insert(call, accesses);
        let results = self.cx.operation(operation).results();
        Ok((results[0], *results.last().expect("a state"), original))
    }

    /// `STACK_PROBE_DYNAMIC` from `rsp` down to `target` in steps of `step` bytes; without its
    /// state operand and result, which come last.
    fn probe_dynamic_target(
        &mut self,
        block: BlockId,
        rsp: ValueId,
        target: ValueId,
        step: i64,
    ) -> OperationId {
        let mut properties = crate::mir::OperationProperties::machine(STACK_PROBE_DYNAMIC);
        properties.fields_mut()[0] = PropValue::Int(step.into());
        properties.fields_mut()[1] = PropValue::Int(0);
        let id = crate::mir::x86_instructions::instruction_op(self.cx, STACK_PROBE_DYNAMIC);
        let terminator = self
            .cx
            .block(block)
            .terminator()
            .filter(|&last| self.cx.has_trait(last, &crate::ir::Trait::Terminator));
        let operation = self.cx.add_operation(block, id, properties);
        if terminator.is_some() {
            let index = self.cx.block(block).operations().len() - 2;
            self.cx.move_operation(operation, block, index);
        }
        add_mi_operand(self.cx, operation, Some(rsp), Some(rsp_type()));
        let class = || ClassConstraint::new(crate::x86::registers::CLS_GR64_NOSP);
        add_mi_operand(self.cx, operation, Some(target), Some(Type::Class(class())));
        self.cx.add_result(operation, rsp_type());
        let mut scratch = class();
        scratch.early_clobber = true;
        self.cx.add_result(operation, Type::Class(scratch));
        let flags = FixedRegister {
            register: R_EFLAGS,
            subregister: None,
            early_clobber: false,
        };
        self.cx.add_result(operation, Type::Register(flags));
        operation
    }

    /// Append the state operand `state` to the selected `operation`, and the state result.
    fn add_stack_state(&mut self, operation: OperationId, state: ValueId) -> Result<()> {
        let operand = add_mi_operand(self.cx, operation, None, Some(Type::State));
        if self.is_selected(state) {
            self.cx.set_operand(operand, Some(state));
        } else {
            self.set_or_enqueue_state(operand, state)?;
        }
        self.cx.add_result(operation, Type::State);
        Ok(())
    }

    /// Release the `size` bytes of `select_call_area` at `stack_pointer` after the call, restoring
    /// the `saved` pointer if it was aligned, taking the call's `state`; the state after it.
    pub(super) fn release_call_area(
        &mut self,
        call: OperationId,
        stack_pointer: ValueId,
        size: i64,
        state: ValueId,
        saved: Option<ValueId>,
    ) -> Result<ValueId> {
        let operation = match saved {
            None => self.adjust_stack_pointer(call, stack_pointer, size, state)?,
            Some(saved) => self.write_call_rsp(call, saved, state)?,
        };
        self.stack_accesses
            .entry(call)
            .or_default()
            .push((operation, false));
        Ok(self.cx.operation(operation).results()[1])
    }

    /// Copy `pointer` into RSP for `call`, taking `state`.
    fn write_call_rsp(
        &mut self,
        call: OperationId,
        pointer: ValueId,
        state: ValueId,
    ) -> Result<OperationId> {
        let block = self.parent(call);
        let built =
            self.build(MachineBuilder::new(MOV64rr, block).reg("src", Input::Now(pointer)))?;
        self.cx.set_value_type(built.result("dst"), rsp_type());
        self.add_stack_state(built.op, state)?;
        Ok(built.op)
    }

    fn adjust_stack_pointer(
        &mut self,
        call: OperationId,
        stack_pointer: ValueId,
        offset: i64,
        state: ValueId,
    ) -> Result<OperationId> {
        let block = self.parent(call);
        let address = Address {
            constant: Some(ConstantAddress::offset(offset)),
            base: Some(Input::Now(stack_pointer)),
            ..Address::default()
        };
        let built = self.build(MachineBuilder::new(LEA64r, block).address("src", address))?;
        self.cx.set_value_type(built.result("dst"), rsp_type());
        self.add_stack_state(built.op, state)?;
        Ok(built.op)
    }

    /// Give RSP SSA form over the finished CFG: each copy of RSP reads the value current at its
    /// position, each copy into it makes a new one, the exit edges read the one at the returns.
    pub(super) fn thread_stack_pointer(&mut self) {
        if self.stack_accesses.is_empty() {
            return;
        }
        let entry = self.entry;
        let exit = self.exit;
        let entry_rsp = self.entry_stack_pointer();
        let exit_rsp = self.callee_saved("rsp").expect("rsp is kept").exit;
        // In program order: calls are selected in the order of the worklist.
        let mut by_block: Vec<(BlockId, Vec<StackAccess>)> = Vec::new();
        for source_block in self.source.blocks(self.cx).to_vec() {
            for instruction in self.cx.block(source_block).operations().to_vec() {
                for &access in self
                    .stack_accesses
                    .get(&instruction)
                    .map(Vec::as_slice)
                    .unwrap_or(&[])
                {
                    let block = self.cx.operation(access.0).block.expect("a placed access");
                    match by_block.iter_mut().find(|(b, _)| *b == block) {
                        Some((_, list)) => list.push(access),
                        None => by_block.push((block, vec![access])),
                    }
                }
            }
        }

        // The value each block leaves behind is known before any is read.
        let mut construct = crate::ir::ssa_construction::SSAConstruct::new();
        construct.write(entry, 0, entry_rsp);
        for (block, accesses) in &by_block {
            if let Some(&(write, _)) = accesses.iter().rev().find(|(_, reads)| !reads) {
                construct.write(*block, 0, self.cx.operation(write).results()[0]);
            }
        }
        let blocks: Vec<BlockId> = self
            .function
            .blocks(self.cx)
            .iter()
            .copied()
            .filter(|&b| b != exit)
            .collect();
        for &block in &blocks {
            construct.seal_predecessors(self.cx, block);
        }
        for (block, accesses) in &by_block {
            // What the first copy of a block reads comes from its predecessors: an argument where
            // they pass different values.
            let mut current;
            let incoming = self.cx.block(*block).incoming().to_vec();
            if *block == entry {
                current = entry_rsp;
            } else if incoming.len() == 1 {
                current = construct.read(self.cx, self.cx.edge(incoming[0]).source, 0, rsp_type());
            } else {
                let argument = self.cx.add_argument(*block, rsp_type());
                let number = self.cx.block(*block).arguments().len() - 1;
                for &edge in &incoming {
                    let source = self.cx.edge(edge).source;
                    let value = construct.read(self.cx, source, 0, rsp_type());
                    self.cx
                        .add_operand(crate::ir::OperandOwner::Edge(edge), Some(value));
                }
                let values: std::collections::BTreeSet<Option<ValueId>> = incoming
                    .iter()
                    .map(|&edge| self.cx.operand(self.cx.edge(edge).operands()[number]).value)
                    .collect();
                current = argument;
                if values.len() == 1 {
                    current = values.into_iter().next().flatten().expect("a value");
                    self.cx.remove_block_argument(argument);
                }
            }
            for &(operation, reads) in accesses {
                if reads {
                    let operand = self.cx.operation(operation).operands()[0];
                    self.cx.set_operand(operand, Some(current));
                } else {
                    current = self.cx.operation(operation).results()[0];
                }
            }
        }
        let number = self
            .cx
            .block(exit)
            .arguments()
            .iter()
            .position(|&a| a == exit_rsp)
            .expect("the exit's RSP");
        for edge in self.cx.block(exit).incoming().to_vec() {
            let source = self.cx.edge(edge).source;
            let value = construct.read(self.cx, source, 0, rsp_type());
            let operand = self.cx.edge(edge).operands()[number];
            self.cx.set_operand(operand, Some(value));
        }
    }
}
