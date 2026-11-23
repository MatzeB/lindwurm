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

use super::{Result, Selected, Selector};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{FixedRegister, FunctionProperty, GenericOp, GenericProps, Type, add_mi_operand};
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::ConstantAddress;
use crate::x86::registers::Register;

const STACK_ALIGNMENT: i64 = 16;

/// The operations that read RSP or write it, in program order: true for a read of the first
/// operand, which threading sets, false for a write of the first result.
pub type StackAccess = (OperationId, bool);

fn rsp_type() -> Type {
    Type::Register(FixedRegister {
        register: Register::by_text_name("rsp").expect("rsp"),
        subregister: None,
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

impl Selector<'_> {
    fn entry_stack_pointer(&self) -> ValueId {
        let index = super::CALLEE_SAVED
            .iter()
            .position(|n| *n == "rsp")
            .expect("rsp is in the list");
        self.callee_saves[index].entry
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
            i64::from(props.align)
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
        let write =
            self.build(MachineBuilder::new(MOV64rr, block).reg("src", Input::Now(difference)))?;
        let stack_pointer = write.result("dst");
        self.cx.set_value_type(stack_pointer, rsp_type());
        accesses.push((write.op, false));
        let pointer = self.register_move(block, MOV64rr, stack_pointer)?;
        self.stack_state_chains
            .insert(alloca, vec![write.op, self.owner(pointer)]);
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
    /// where the arrays start at RSP: a LEA of RSP minus them into RSP, which clobbers no flags.
    /// The new RSP, which addresses the arguments, and the state after it.
    pub(super) fn select_call_area(
        &mut self,
        call: OperationId,
        size: i64,
        state: ValueId,
    ) -> Result<(ValueId, ValueId)> {
        let rsp = self.entry_stack_pointer();
        let operation = self.adjust_stack_pointer(call, rsp, -size, state)?;
        self.stack_accesses
            .insert(call, vec![(operation, true), (operation, false)]);
        let results = self.cx.operation(operation).results().to_vec();
        Ok((results[0], results[1]))
    }

    /// Add the `size` bytes of `select_call_area` back to `stack_pointer` after the call, taking
    /// the call's `state`; the state after it.
    pub(super) fn release_call_area(
        &mut self,
        call: OperationId,
        stack_pointer: ValueId,
        size: i64,
        state: ValueId,
    ) -> Result<ValueId> {
        let operation = self.adjust_stack_pointer(call, stack_pointer, size, state)?;
        self.stack_accesses
            .entry(call)
            .or_default()
            .push((operation, false));
        Ok(self.cx.operation(operation).results()[1])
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
        let operand = add_mi_operand(self.cx, built.op, None, Some(Type::State));
        if self.is_selected(state) {
            self.cx.set_operand(operand, Some(state));
        } else {
            self.set_or_enqueue_state(operand, state)?;
        }
        self.cx.add_result(built.op, Type::State);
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
        let index = super::CALLEE_SAVED
            .iter()
            .position(|n| *n == "rsp")
            .expect("rsp is in the list");
        let exit_rsp = self.callee_saves[index].exit;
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
