//! Scalar GEP lowering over linked LLVM values.
use crate::hash::{HashMap, HashSet};
use crate::llvm_ir::metadata_kinds::MD_DBG;
use crate::llvm_ir::{
    CastProperties, Constant, DataLayout, FunctionId, GepError, GepOffset, GepProperties,
    InstructionData, InstructionId, IntegerFlags, IrError, MetadataAttachment, Module, Opcode,
    Type, TypeRef, ValueId, ValueName, decompose_gep, decompose_gep_constant,
};
use std::fmt;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum GepPreparationError {
    Ir(IrError),
    Decomposition(GepError),
    NonLiteralConstantIndex(ValueId),
}
impl fmt::Display for GepPreparationError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Ir(error) => error.fmt(f),
            Self::Decomposition(error) => error.fmt(f),
            Self::NonLiteralConstantIndex(value) => {
                write!(f, "GEP constant {value:?} requires literal integer indices")
            }
        }
    }
}
impl std::error::Error for GepPreparationError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Self::Ir(error) => Some(error),
            Self::Decomposition(error) => Some(error),
            Self::NonLiteralConstantIndex(_) => None,
        }
    }
}
impl From<IrError> for GepPreparationError {
    fn from(error: IrError) -> Self {
        Self::Ir(error)
    }
}
impl From<GepError> for GepPreparationError {
    fn from(error: GepError) -> Self {
        Self::Decomposition(error)
    }
}

struct Plan {
    function: FunctionId,
    instructions: Vec<InstructionId>,
    geps: HashMap<InstructionId, GepOffset>,
    constants: Vec<ValueId>,
    constant_geps: HashMap<ValueId, GepOffset>,
}

/// Lower scalar GEPs into index-width casts, scaling, and byte GEP chains.
/// Vector-result GEPs are retained. All decompositions are validated before
/// mutation; shared constant graphs are rebuilt without changing other users.
/// The module is verified at both pass boundaries. Returns whether IR changed.
pub fn lower_scalar_geps(
    module: &mut Module,
    function: FunctionId,
    layout: &DataLayout,
) -> Result<bool, GepPreparationError> {
    module.function(function)?;
    crate::llvm_transform::verify_between_passes(module)?;
    let plan = plan(module, function, layout)?;
    let changed = apply(module, plan)?;
    crate::llvm_transform::verify_between_passes(module)?;
    Ok(changed)
}

/// Lower every function with one verification at each boundary. Unsupported
/// decomposition in any function is reported before any function is modified.
pub fn lower_scalar_geps_in_module(
    module: &mut Module,
    layout: &DataLayout,
) -> Result<bool, GepPreparationError> {
    crate::llvm_transform::verify_between_passes(module)?;
    let plans = module
        .functions()
        .map(|(function, _)| plan(module, function, layout))
        .collect::<Result<Vec<_>, _>>()?;
    let mut changed = false;
    for plan in plans {
        changed |= apply(module, plan)?;
    }
    crate::llvm_transform::verify_between_passes(module)?;
    Ok(changed)
}

fn plan(
    module: &Module,
    function: FunctionId,
    layout: &DataLayout,
) -> Result<Plan, GepPreparationError> {
    let instructions: Vec<_> = module
        .function(function)?
        .blocks()
        .iter()
        .flat_map(|&block| module.block(block).unwrap().instructions())
        .copied()
        .collect();
    let mut geps = HashMap::default();
    let mut pending = Vec::new();
    for &id in &instructions {
        let instruction = module.instruction(id)?;
        if instruction.opcode == Opcode::GetElementPtr
            && !matches!(
                module.value_type(instruction.result.ok_or(IrError::InvalidGep)?)?,
                Type::Vector { .. }
            )
        {
            geps.insert(id, decompose_gep(module, id, layout)?);
        }
        for &slot in instruction.operands() {
            pending.push((
                module.operand(slot)?.value.ok_or(IrError::BrokenLink)?,
                false,
            ));
        }
    }
    let mut constants = Vec::new();
    let mut constant_geps = HashMap::default();
    let mut seen = HashSet::default();
    while let Some((value, expanded)) = pending.pop() {
        let data = module.value(value)?;
        let Some(constant) = data.constant() else {
            continue;
        };
        if expanded {
            constants.push(value);
            continue;
        }
        if !seen.insert(value) {
            continue;
        }
        if matches!(constant, Constant::GetElementPtr { .. })
            && !matches!(module.ty(data.ty), Type::Vector { .. })
        {
            let offset = decompose_gep_constant(module, value, layout)?;
            // As in Python, a constant GEP with symbolic indices stays a typed
            // GEP until MIR can expose the casts and scales.
            if offset.terms.is_empty() {
                constant_geps.insert(value, offset);
            }
        }
        if !constant.operands().is_empty() {
            pending.push((value, true));
            for &slot in constant.operands().iter().rev() {
                pending.push((
                    module.operand(slot)?.value.ok_or(IrError::BrokenLink)?,
                    false,
                ));
            }
        }
    }
    Ok(Plan {
        function,
        instructions,
        geps,
        constants,
        constant_geps,
    })
}

fn byte_properties() -> GepProperties {
    GepProperties {
        source_element_type: TypeRef::I8,
        inbounds: false,
        nusw: false,
        nuw: false,
        inrange: None,
        ptr_add: true,
    }
}

fn apply(module: &mut Module, plan: Plan) -> Result<bool, GepPreparationError> {
    let mut changed = false;
    let mut replacements = HashMap::default();
    for original in plan.constants {
        let old = module.value(original)?;
        let ty = old.ty;
        let values = old
            .constant()
            .unwrap()
            .operands()
            .iter()
            .map(|&slot| {
                let value = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                Ok(*replacements.get(&value).unwrap_or(&value))
            })
            .collect::<Result<Vec<_>, IrError>>()?;
        let replacement = if let Some(offset) = plan.constant_geps.get(&original) {
            if offset.constant.to_usize() == Some(0) {
                values[0]
            } else {
                let constant = module.add_constant_value(
                    Type::Integer(offset.index_bits),
                    Constant::Integer(offset.constant.clone()),
                )?;
                module.add_gep_constant(ty, byte_properties(), vec![values[0], constant])?
            }
        } else {
            module.rebuild_constant(original, &values)?
        };
        if replacement != original {
            replacements.insert(original, replacement);
        }
    }
    let mut names = HashSet::default();
    let function = module.function(plan.function)?;
    for value in function
        .arguments()
        .iter()
        .copied()
        .chain(
            function
                .blocks()
                .iter()
                .map(|&id| module.block(id).unwrap().value),
        )
        .chain(
            plan.instructions
                .iter()
                .filter_map(|&id| module.instruction(id).unwrap().result),
        )
    {
        if let Some(name) = module.value_name(value)? {
            names.insert(name.clone());
        }
    }
    let mut serial = 0;
    for id in plan.instructions {
        let operands = module
            .instruction(id)?
            .operands()
            .iter()
            .map(|&slot| {
                let value = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                Ok((slot, *replacements.get(&value).unwrap_or(&value)))
            })
            .collect::<Result<Vec<_>, IrError>>()?;
        // This pass starts with valid IR. Do not revalidate an unchanged
        // operand list (in particular, every case of a large switch).
        if operands
            .iter()
            .any(|&(slot, value)| module.operand(slot).unwrap().value != Some(value))
        {
            module.set_operands(&operands)?;
            changed = true;
        }
        let Some(offset) = plan.geps.get(&id) else {
            continue;
        };
        let instruction = module.instruction(id)?;
        let result = instruction.result.ok_or(IrError::InvalidGep)?;
        let ty = module.value(result)?.ty;
        let properties = instruction.gep_properties().unwrap().clone();
        let mut base = module
            .operand(instruction.operands()[0])?
            .value
            .ok_or(IrError::BrokenLink)?;
        // A byte GEP already has the representation this pass produces. Burn
        // its temporary name as Python does, but retain its stable handles.
        let as_byte = GepProperties {
            ptr_add: true,
            ..properties.clone()
        };
        if as_byte == byte_properties()
            && instruction
                .metadata()
                .iter()
                .all(|attachment| attachment.kind == MD_DBG)
            && instruction.operands().len() == 2
            && *module.value_type(module.operand(instruction.operands()[1])?.value.unwrap())?
                == Type::Integer(offset.index_bits)
            && (!offset.terms.is_empty() || offset.constant.to_usize() != Some(0))
        {
            fresh(&mut names, &mut serial);
            // Python replaces it by a `PtrAdd`; here the same instruction is marked as one.
            module.set_gep_properties(id, byte_properties())?;
            // The new instruction's reads of the base and the offset are the last uses of
            // both: the operands are taken out and put back, so the use lists say the same.
            let slots = module.instruction(id)?.operands().to_vec();
            let mut parked = Vec::new();
            let mut back = Vec::new();
            for &slot in &slots {
                let value = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                let ty = module.value(value)?.ty;
                parked.push((slot, module.add_constant_value(ty, Constant::Poison)?));
                back.push((slot, value));
            }
            module.set_operands(&parked)?;
            module.set_operands(&back)?;
            continue;
        }
        let name = module.value_name(result)?.cloned();
        let debug: Vec<_> = instruction
            .metadata()
            .iter()
            .filter(|attachment| attachment.kind == MD_DBG)
            .cloned()
            .collect();
        let index_type = module.intern(Type::Integer(offset.index_bits));
        let mut emitted = false;
        for term in &offset.terms {
            let mut index = *replacements.get(&term.index).unwrap_or(&term.index);
            if module.value(index)?.ty != index_type {
                let Type::Integer(bits) = *module.value_type(index)? else {
                    return Err(IrError::TypeMismatch.into());
                };
                let opcode = if bits < offset.index_bits {
                    Opcode::SExt
                } else {
                    Opcode::Trunc
                };
                index = emit(
                    module,
                    id,
                    opcode,
                    index_type,
                    &[index],
                    &debug,
                    fresh(&mut names, &mut serial),
                )?;
            }
            if term.stride.to_usize() != Some(1) {
                let stride = module
                    .add_constant_value(index_type, Constant::Integer(term.stride.clone()))?;
                let value = emit(
                    module,
                    id,
                    Opcode::Mul,
                    index_type,
                    &[index, stride],
                    &debug,
                    fresh(&mut names, &mut serial),
                )?;
                let crate::llvm_ir::ValueKind::Instruction(mul) = module.value(value)?.kind else {
                    unreachable!();
                };
                module.set_integer_flags(
                    mul,
                    IntegerFlags {
                        nsw: properties.inbounds || properties.nusw,
                        nuw: properties.nuw,
                        ..IntegerFlags::default()
                    },
                )?;
                index = value;
            }
            base = emit(
                module,
                id,
                Opcode::GetElementPtr,
                ty,
                &[base, index],
                &debug,
                fresh(&mut names, &mut serial),
            )?;
            emitted = true;
        }
        if offset.constant.to_usize() != Some(0) {
            let constant = module
                .add_constant_value(index_type, Constant::Integer(offset.constant.clone()))?;
            base = emit(
                module,
                id,
                Opcode::GetElementPtr,
                ty,
                &[base, constant],
                &debug,
                fresh(&mut names, &mut serial),
            )?;
            emitted = true;
        }
        if base == result {
            // A verified non-PHI self use can only occur in unreachable code.
            // Zero-offset alias cycles may collapse to this case as earlier
            // GEPs are removed. Break the dead cycle instead of erasing a live
            // self reference or leaving the pass half-applied.
            base = module.add_constant(module.value_type(result)?.clone())?;
        }
        module.replace_all_uses(result, base)?;
        module.erase_instruction(id)?;
        if emitted {
            module.set_value_name(base, name)?;
        }
        changed = true;
    }
    Ok(changed)
}

fn fresh(names: &mut HashSet<ValueName>, serial: &mut usize) -> ValueName {
    loop {
        let name: ValueName = format!("gep.prep.{serial}").into();
        *serial += 1;
        if names.insert(name.clone()) {
            return name;
        }
    }
}

fn emit(
    module: &mut Module,
    anchor: InstructionId,
    opcode: Opcode,
    ty: TypeRef,
    values: &[ValueId],
    debug: &[MetadataAttachment],
    name: ValueName,
) -> Result<ValueId, IrError> {
    let data = match opcode {
        Opcode::GetElementPtr => InstructionData::GetElementPtr(Some(byte_properties())),
        Opcode::Mul => InstructionData::IntegerArithmetic(IntegerFlags::default()),
        Opcode::SExt | Opcode::Trunc => InstructionData::Cast(CastProperties::default()),
        _ => return Err(IrError::UnsupportedOpcode),
    };
    let id = module.insert_instruction_with_operands_before(
        anchor,
        opcode,
        Some((ty, Some(name))),
        data,
        values,
    )?;
    for attachment in debug {
        module.attach_instruction_metadata_of(id, anchor, attachment)?;
    }
    module.instruction(id)?.result.ok_or(IrError::BrokenLink)
}
