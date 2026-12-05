//! `invoke` and landing pads (Python `_isel_eh.py`).
//!
//! An invoke becomes the call as terminator with the INVOKE shape: its first edge goes to the
//! normal destination, its second to its landing pad, a block of its own that the transfer from
//! LLVM made (`isel/llvm2mir.rs`). The unwinder lands there with the exception pointer in RAX and
//! the selector in RDX: the block's arguments with those fixed registers, the two members of the
//! pad's exception value, fed by `arbitrary` values on the edge, which transfer nothing. The pad
//! jumps on to the IR's landing block, which several invokes may share, and which takes the
//! exception value and its phi inputs as any block takes its arguments. Each invoke having its
//! own landing pad also gives each call-site entry of the exception table its own label, and
//! keeps the unwind edge from being critical.
//!
//! The invoke's result exists only on the normal edge. Where the normal destination has no other
//! predecessor, the result goes through an argument of it with the same fixed register.

use super::{Result, Selected, Selector};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{FixedRegister, GenericOp, LlvmType, Type};
use crate::x86::registers::{CLS_GR64, Register};

impl Selector<'_> {
    /// What the edge from `source_block` passes to the phis of `source_dest`, a struct member by
    /// member.
    pub(super) fn edge_values(
        &mut self,
        source_block: BlockId,
        source_dest: BlockId,
    ) -> Result<Vec<ValueId>> {
        let mut values = Vec::new();
        // A copy: the loop borrows `self` mutably.
        #[allow(clippy::unnecessary_to_owned)]
        for phi in self
            .cx
            .block(source_dest)
            .arguments()
            .get(1..)
            .unwrap_or(&[])
            .to_vec()
        {
            let value = matchers::incoming_value(self.cx, phi, source_block);
            let ty = matchers::value_type(self.cx, phi);
            if crate::x86::abi::scalar_parts(&ty).is_none() {
                values.push(value);
            } else {
                values.extend(self.aggregate_parts(value)?);
            }
        }
        Ok(values)
    }

    /// The arguments the unwinder sets where it lands: the exception pointer in RAX and the
    /// selector in RDX, the two members of the pad's exception value if that is still read.
    pub(super) fn landing_pad_arguments(
        &mut self,
        source_block: BlockId,
        block: BlockId,
    ) -> Result<()> {
        let register = |name: &str| {
            Type::Register(FixedRegister {
                register: Register::by_text_name(name).expect("a register"),
                subregister: None,
                early_clobber: false,
            })
        };
        let parts = vec![
            self.cx.add_argument(block, register("rax")),
            self.cx.add_argument(block, register("rdx")),
        ];
        let values: Vec<ValueId> = self
            .cx
            .block(source_block)
            .arguments()
            .get(1..)
            .unwrap_or(&[])
            .to_vec();
        if values.len() > 1 {
            return Err("a landing pad has its state and exception value".into());
        }
        for value in values {
            self.aggregate_parts.insert(value, parts.clone());
        }
        Ok(())
    }

    /// The type infos of the function's landing pads by type ID, with its personality: none for a
    /// function without landing pads or a personality that names no global.
    pub(super) fn function_type_infos(&self) -> Option<Vec<Option<String>>> {
        let blocks = self.source.blocks(self.cx).to_vec();
        let has_pad = blocks
            .iter()
            .any(|&b| self.cx.block(b).properties.landing_pad_actions.is_some());
        let personality = self.source.personality.as_deref()?;
        if !has_pad || !personality.trim_start().starts_with("ptr @") {
            return None;
        }
        Some(crate::x86::lower_generic::exception_type_ids_of(
            self.cx, &blocks,
        ))
    }

    /// The call as terminator, its normal edge and its landing pad.
    pub(super) fn select_invoke(&mut self, invoke: OperationId) -> Result<Selected> {
        if let Some(&known) = self.state_map.get(&invoke) {
            return Ok(known);
        }
        let source_block = self.cx.operation(invoke).block.expect("a placed invoke");
        let block = self.block(source_block);
        let outgoing = self.cx.block(source_block).outgoing().to_vec();
        if outgoing.len() != 2 {
            return Err("an invoke has a normal and an unwind destination".into());
        }
        let (normal, unwind) = (
            self.cx.edge(outgoing[0]).dest,
            self.cx.edge(outgoing[1]).dest,
        );

        let (state, result) = self.call_or_invoke(invoke, false, true)?;
        let Selected::Value(state) = state else {
            return Err("an invoke makes a state".into());
        };
        // A struct result is one value per member, which the call has put into the parts already;
        // they stand for it on the normal edge.
        let source_result = self
            .cx
            .operation(invoke)
            .results()
            .iter()
            .copied()
            .find(|&r| self.cx.value(r).ty != Type::State);
        let view = matchers::call_view(self.cx, invoke).ok_or("an invoke without its record")?;
        let Type::Llvm(text) = view.function_type else {
            return Err("an invoke without its function type".into());
        };
        let LlvmType::Function {
            result: return_type,
            ..
        } = LlvmType::from_mir_text(text)
        else {
            return Err("an invoke without its function type".into());
        };
        let return_type = return_type.resolved().into_owned();
        let is_struct = crate::x86::abi::scalar_parts(&return_type).is_some();
        let results: Vec<ValueId> = if is_struct {
            self.aggregate_parts
                .get(&source_result.ok_or("a struct invoke without a result")?)
                .cloned()
                .ok_or("an invoke selected no parts")?
        } else {
            result.into_iter().collect()
        };

        // Substitute scalar results on the normal edge. Void invokes have only state, and
        // `edge_values` has already expanded aggregate results.
        let mut values = Vec::new();
        for value in self.edge_values(source_block, normal)? {
            values.push(match (result, source_result) {
                (Some(result), Some(source)) if value == source => result,
                _ => value,
            });
        }
        if !results.is_empty() {
            let mut predecessors: Vec<BlockId> = self
                .cx
                .block(normal)
                .incoming()
                .iter()
                .map(|&e| self.cx.edge(e).source)
                .collect();
            predecessors.dedup();
            predecessors.sort();
            predecessors.dedup();
            if predecessors.len() == 1 {
                self.add_block_arguments(normal)?;
                let normal_block = self.block(normal);
                let arguments: Vec<ValueId> = results
                    .iter()
                    .map(|&part| {
                        let ty = self.cx.value(part).ty.clone();
                        self.cx.add_argument(normal_block, ty)
                    })
                    .collect();
                values.extend(results.iter().copied());
                if is_struct {
                    self.aggregate_parts
                        .insert(source_result.expect("a result"), arguments);
                } else {
                    self.map_value(source_result.expect("a result"), arguments[0]);
                }
            } else if let (Some(result), Some(source)) = (result, source_result) {
                self.map_value(source, result);
            }
        }
        self.jump_target_with(source_block, normal, None, state, &values)?;

        // The landing pad: the unwinder sets its arguments, and the call passes them nothing.
        let unset = [
            self.undef_value(CLS_GR64, block),
            self.undef_value(CLS_GR64, block),
        ];
        self.jump_target_with(source_block, unwind, None, state, &unset)?;
        // The pad follows its invoke: its jump on to the IR's landing block is selected here, in
        // front of whatever else is waiting.
        let terminator = self
            .cx
            .block(unwind)
            .terminator()
            .ok_or("a landing pad without a terminator")?;
        if !self.state_map.contains_key(&terminator) {
            if self.cx.opcode(terminator) == GenericOp::Br.id()
                && self.cx.block(unwind).outgoing().len() == 1
            {
                self.select_br(terminator)?;
                self.map_state(terminator, Selected::Nothing);
            } else {
                self.enqueue_terminator(terminator);
            }
        }
        Ok(Selected::Value(state))
    }

    pub(super) fn select_invoke_value(&mut self, invoke: OperationId) -> Result<Selected> {
        self.select_invoke(invoke)?;
        let result = matchers::result_value(self.cx, invoke);
        let value = *self
            .value_map
            .get(&result)
            .ok_or("an invoke made no value")?;
        Ok(Selected::Value(value))
    }
}
