//! Wide integers and structs selected into one value per member (Python's `aggregate_parts` of
//! `x86/isel/_isel_eh.py`): arguments, call results, returns, explicit generic joins and
//! extracts of the i64 limbs.
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, LlvmType};
use crate::x86::abi::{abi_parts, member_parts, scalar_parts};
use crate::x86::registers::{CLS_GR64, CLS_VR128, CLS_VR256, CLS_VR512, RegisterClass};

/// The class of the register a part of type `member` is in (Python's `_register_class_for_type`).
pub(super) fn part_class(member: &LlvmType) -> RegisterClass {
    match member {
        LlvmType::Vector { .. } => match super::vectors::vector_bits(member) {
            Ok(256) => CLS_VR256,
            Ok(512) => CLS_VR512,
            _ => CLS_VR128,
        },
        LlvmType::Half
        | LlvmType::BFloat
        | LlvmType::Float
        | LlvmType::Double
        | LlvmType::X86Fp80 => CLS_VR128,
        _ => CLS_GR64,
    }
}

fn is_aggregate(ty: &LlvmType) -> bool {
    matches!(
        &*ty.resolved(),
        LlvmType::Struct { .. } | LlvmType::Array { .. }
    )
}

impl Selector<'_> {
    /// An undefined value for a part of type `member`.
    pub(super) fn undef_part(&mut self, member: &LlvmType, block: crate::ir::BlockId) -> ValueId {
        let class = part_class(member);
        self.undef_value(class, block)
    }

    /// The limbs of a value that arrived as its `abi_parts()`: the limbs its promoted width adds
    /// beyond its store size are undefined, as the bits above any width are.
    pub fn from_abi_parts(
        &mut self,
        ty: &LlvmType,
        parts: Vec<ValueId>,
        block: crate::ir::BlockId,
    ) -> Result<Vec<ValueId>> {
        let members = scalar_parts(ty).ok_or("not a value of parts")?;
        if parts.len() > members.len() {
            return Err("more parts than members".into());
        }
        let mut result = parts;
        for member in &members[result.len()..] {
            let undefined = self.undef_part(member, block);
            result.push(undefined);
        }
        Ok(result)
    }

    /// The selected scalar members of a struct, or the limbs of an integer wider than 64 bits.
    pub fn aggregate_parts(&mut self, source_value: ValueId) -> Result<Vec<ValueId>> {
        if let Some(known) = self.aggregate_parts.get(&source_value) {
            return Ok(known.clone());
        }
        let ty = matchers::value_type(self.cx, source_value);
        let members =
            scalar_parts(&ty).ok_or_else(|| format!("Not a struct of scalars: {ty:?}"))?;
        let parts;
        if let crate::ir::ValueProducer::Block(parent) = self.cx.value(source_value).owner {
            self.add_block_arguments(parent)?;
            return self
                .aggregate_parts
                .get(&source_value)
                .cloned()
                .ok_or_else(|| "a block argument was given no parts".to_string());
        } else if matchers::is_undef_or_poison(self.cx, source_value) {
            let owner = matchers::defining_op(self.cx, source_value).expect("an undef");
            let block = self.parent(owner);
            let mut undefined = Vec::new();
            for member in &members {
                undefined.push(self.undef_part(member, block));
            }
            parts = undefined;
        } else if matchers::matches(self.cx, source_value, &[GenericOp::Freeze]) {
            // As with a scalar freeze, each selected register already has concrete bits. Cache
            // the parts so every extraction sees the same values, including any member made
            // arbitrary.
            let freeze = matchers::defining_op(self.cx, source_value).expect("a freeze");
            let inputs = matchers::data_inputs(self.cx, freeze);
            parts = self.aggregate_parts(inputs[0])?;
        } else if matchers::matches(self.cx, source_value, &[GenericOp::JoinIntegers]) {
            let join = matchers::defining_op(self.cx, source_value).expect("a join");
            let mut selected = Vec::new();
            for operand in matchers::data_inputs(self.cx, join) {
                selected.push(
                    self.select_value_now(operand)?
                        .ok_or("cannot select a limb now")?,
                );
            }
            parts = selected;
        } else if matchers::matches(self.cx, source_value, &[GenericOp::InsertValue]) {
            let insert = matchers::defining_op(self.cx, source_value).expect("an insert");
            let inputs = matchers::data_inputs(self.cx, insert);
            let GenericProps::Indices(indices) = matchers::generic(self.cx, insert).clone() else {
                return Err("an insert without its indices".into());
            };
            let mut replaced = self.aggregate_parts(inputs[0])?;
            let member = matchers::value_type(self.cx, inputs[1]);
            let inserted = if is_aggregate(&member) {
                self.aggregate_parts(inputs[1])?
            } else {
                vec![
                    self.select_value_now(inputs[1])?
                        .ok_or("cannot select the member")?,
                ]
            };
            let place = member_parts(&ty, &indices.indices)
                .filter(|place| place.end <= replaced.len())
                .ok_or("an index out of range")?;
            replaced.splice(place, inserted);
            parts = replaced;
        } else if matchers::matches(self.cx, source_value, &[GenericOp::ExtractValue]) {
            // A member that is a struct or array itself.
            let extract = matchers::defining_op(self.cx, source_value).expect("an extract");
            parts = self.extracted_parts(extract)?;
        } else if matchers::matches(self.cx, source_value, &[GenericOp::Call]) {
            let call = matchers::defining_op(self.cx, source_value).expect("a call");
            self.call(call, false)?;
            parts = self
                .aggregate_parts
                .get(&source_value)
                .cloned()
                .ok_or("the call selected no parts for its result")?;
        } else if matchers::matches(self.cx, source_value, &[GenericOp::BuiltinCall]) {
            let call = matchers::defining_op(self.cx, source_value).expect("a builtin call");
            self.builtin(call)?;
            parts = self
                .aggregate_parts
                .get(&source_value)
                .cloned()
                .ok_or("the intrinsic selected no parts for its result")?;
        } else if matchers::matches(self.cx, source_value, &[GenericOp::InlineAsmCall]) {
            let call = matchers::defining_op(self.cx, source_value).expect("an inline asm call");
            self.select_inline_asm_state(call)?;
            parts = self
                .aggregate_parts
                .get(&source_value)
                .cloned()
                .ok_or("the inline asm selected no parts for its result")?;
        } else if matchers::matches(self.cx, source_value, &[GenericOp::Invoke]) {
            let invoke = matchers::defining_op(self.cx, source_value).expect("an invoke");
            self.select_invoke(invoke)?;
            parts = self
                .aggregate_parts
                .get(&source_value)
                .cloned()
                .ok_or("the invoke selected no parts for its result")?;
        } else if matchers::matches(self.cx, source_value, &[GenericOp::InlineAsmCallBr]) {
            let call = matchers::defining_op(self.cx, source_value).expect("a callbr");
            self.select_asm_goto(call)?;
            parts = self
                .aggregate_parts
                .get(&source_value)
                .cloned()
                .ok_or("the asm goto selected no parts for its result")?;
        } else if matchers::matches(self.cx, source_value, &[GenericOp::AtomicCmpXchg]) {
            let cmpxchg = matchers::defining_op(self.cx, source_value).expect("a cmpxchg");
            self.select_cmpxchg(cmpxchg)?;
            parts = self
                .aggregate_parts
                .get(&source_value)
                .cloned()
                .ok_or("the cmpxchg selected no parts for its result")?;
        } else if let Some(cmpxchg) = matchers::defining_op(self.cx, source_value)
            .filter(|&op| self.cx.opcode(op) == crate::mir::x86_ops::X86Op::CmpXchgPair.id())
        {
            self.select_cmpxchg_pair(cmpxchg)?;
            parts = self
                .aggregate_parts
                .get(&source_value)
                .cloned()
                .ok_or("the cmpxchg selected no parts for its result")?;
        } else {
            return Err("this value of several parts is not selected yet".into());
        }
        self.aggregate_parts.insert(source_value, parts.clone());
        Ok(parts)
    }

    /// The parts of the member that an `extractvalue` or `extract_integer` takes.
    fn extracted_parts(&mut self, operation: OperationId) -> Result<Vec<ValueId>> {
        let aggregate = matchers::data_inputs(self.cx, operation)[0];
        let GenericProps::Indices(indices) = matchers::generic(self.cx, operation).clone() else {
            return Err("an extract without its indices".into());
        };
        let parts = self.aggregate_parts(aggregate)?;
        let ty = matchers::value_type(self.cx, aggregate);
        let part = member_parts(&ty, &indices.indices).and_then(|place| parts.get(place));
        Ok(part.ok_or("an index out of range")?.to_vec())
    }

    /// One scalar member of a struct or array, or one limb of a wide integer.
    pub(super) fn select_extract_integer(&mut self, operation: OperationId) -> Result<Selected> {
        match self.extracted_parts(operation)?[..] {
            [part] => Ok(Selected::Value(part)),
            _ => Err("an extract of several parts as one value".into()),
        }
    }

    /// The parts a value passes as at a call or return, selected, or the value itself.
    pub fn passed_values(&mut self, value: ValueId) -> Result<Vec<ValueId>> {
        let ty = matchers::value_type(self.cx, value);
        match abi_parts(&ty) {
            Some(members) => {
                let mut parts = self.aggregate_parts(value)?;
                parts.truncate(members.len());
                Ok(parts)
            }
            None => Ok(vec![value]),
        }
    }
}
