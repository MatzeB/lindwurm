//! `invoke` and landing pads (Python `_isel_eh.py`).
//!
//! An invoke becomes the call as terminator with the INVOKE shape: its first edge goes to the
//! normal destination, its second to a landing-pad block of its own. The unwinder lands there with
//! the exception pointer in RAX and the selector in RDX: the block's arguments with those fixed
//! registers, fed by `arbitrary` values on the edge, which transfer nothing. The block jumps on to
//! the IR's landing block, which several invokes may share, with the two values and the phi inputs
//! of the invoke's edge. Each invoke having its own landing pad also gives each call-site entry of
//! the exception table its own label, and keeps the unwind edge from being critical.
//!
//! The invoke's result exists only on the normal edge. Where the normal destination has no other
//! predecessor, the result goes through an argument of it with the same fixed register.

use super::{Result, Selected, Selector};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::generic::LandingPadClause;
use crate::mir::{
    BlockProperties, ClassConstraint, FixedRegister, GenericOp, GenericProps, LlvmType, Type,
};
use crate::x86::builder::MachineBuilder;
use crate::x86::instructions::JMP_1;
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
        for phi in self.cx.block(source_dest).arguments()[1..].to_vec() {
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

    /// The arguments of the IR's landing block that stand for its landingpad value, behind those
    /// of its phis: the exception pointer and the selector, passed on by the landing pads of the
    /// invokes that unwind to it.
    pub(super) fn landing_block_arguments(
        &mut self,
        source_block: BlockId,
    ) -> Result<Vec<ValueId>> {
        let landing_pad = *self
            .cx
            .block(source_block)
            .operations()
            .first()
            .ok_or("an empty unwind destination")?;
        if self.cx.opcode(landing_pad) != GenericOp::LandingPad.id() {
            return Err("An unwind destination starts with a landingpad".into());
        }
        let result = matchers::result_value(self.cx, landing_pad);
        if let Some(known) = self.aggregate_parts.get(&result) {
            return Ok(known.clone());
        }
        self.add_block_arguments(source_block)?;
        let block = self.block(source_block);
        let parts: Vec<ValueId> = (0..2)
            .map(|_| {
                self.cx
                    .add_argument(block, Type::Class(ClassConstraint::new(CLS_GR64)))
            })
            .collect();
        self.aggregate_parts.insert(result, parts.clone());
        Ok(parts)
    }

    /// What a landing pad catches, as MIR writes it: `cleanup, catch @_ZTIi, catch null,
    /// filter [@_ZTIc]`.
    fn landing_pad_actions(&self, landing_pad: OperationId) -> Result<String> {
        let GenericProps::LandingPad(record) = matchers::generic(self.cx, landing_pad) else {
            return Err("a landing pad without its record".into());
        };
        let mut parts = Vec::new();
        if record.cleanup {
            parts.push("cleanup".to_string());
        }
        let clauses = record.clauses.clone();
        for (kind, value) in clauses
            .into_iter()
            .zip(matchers::data_inputs(self.cx, landing_pad))
        {
            let infos = crate::x86::lower_generic::clause_type_infos(self.cx, value);
            let text = |info: &Option<String>| crate::mir::type_info_text(info.as_deref());
            match kind {
                LandingPadClause::Catch => {
                    let [info] = infos.as_slice() else {
                        return Err("a catch of several type infos".into());
                    };
                    parts.push(format!("catch {}", text(info)));
                }
                LandingPadClause::Filter => {
                    let list: Vec<_> = infos.iter().map(text).collect();
                    parts.push(format!("filter [{}]", list.join(", ")));
                }
            }
        }
        Ok(parts.join(", "))
    }

    /// The type infos of the function's landing pads by type ID, with its personality: none for a
    /// function without landing pads or a personality that names no global.
    pub(super) fn function_type_infos(&self) -> Option<Vec<Option<String>>> {
        let blocks = self.source.blocks(self.cx).to_vec();
        let has_pad = blocks.iter().any(|&b| {
            self.cx
                .block(b)
                .operations()
                .iter()
                .any(|&o| self.cx.opcode(o) == GenericOp::LandingPad.id())
        });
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

        // The landing pad: the unwinder sets RAX and RDX, then on to the IR's block.
        let landing_pad = *self
            .cx
            .block(unwind)
            .operations()
            .first()
            .ok_or("an empty unwind destination")?;
        let actions = self.landing_pad_actions(landing_pad)?;
        let label = format!("{}.pad", self.cx.block(unwind).label);
        let pad = self.new_block_before_exit(
            label,
            BlockProperties {
                landing_pad: true,
                landing_pad_actions: Some(actions),
                ..BlockProperties::default()
            },
        );
        let pad_state = self.cx.add_argument(pad, Type::State);
        let register = |name: &str| {
            Type::Register(FixedRegister {
                register: Register::by_text_name(name).expect("a register"),
                subregister: None,
            })
        };
        let exception = self.cx.add_argument(pad, register("rax"));
        let selector = self.cx.add_argument(pad, register("rdx"));
        let edge = self.cx.add_successor(block, pad, &[state]);
        for _ in 0..2 {
            let undef = self.undef_value(CLS_GR64, block);
            self.cx.add_operand(OperandOwner::Edge(edge), Some(undef));
        }
        self.landing_block_arguments(unwind)?;
        let mut values = self.edge_values(source_block, unwind)?;
        values.push(exception);
        values.push(selector);
        self.jump_target_with(source_block, unwind, Some(pad), pad_state, &values)?;
        MachineBuilder::new(JMP_1, pad).build(self.cx)?;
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

#[allow(dead_code)]
fn unused(_: Register) {}
