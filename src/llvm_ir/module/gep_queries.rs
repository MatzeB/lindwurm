//! GEP struct selectors shared by operand validation and layout analysis.
use super::integer_folding::IntegerFolder;
use super::{
    Constant, InstructionId, IntegerConstantFold, IrError, Module, Opcode, Type, TypeRef, ValueId,
    gep_integer_shape,
};
use crate::llvm_ir::TypeLike;
use num_bigint::BigInt;
use num_traits::ToPrimitive;

/// The role of one GEP index. Pointer is the first index, stepping over whole
/// source elements; Array/Vector descend into sequential elements.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GepIndexKind {
    Pointer,
    Array,
    Vector,
    StructField(usize),
}

/// An owned type-path snapshot. Types retain identified-struct handles rather
/// than expanding nominal identity into structural copies.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct GepTypeStep {
    pub index: ValueId,
    pub kind: GepIndexKind,
    pub container_type: Type,
    pub result_type: Type,
}

impl Module {
    /// Walk a GEP's indices without needing a base pointer or a data layout.
    /// The first index steps over source elements, including for structs.
    /// Sequential indices may be negative, dynamic, or outside static bounds;
    /// struct indices must fold to an in-range uniform i32 field selector.
    /// Vector indices must agree in lane count and scalability. Result types
    /// are element types, not scalar/vector pointer shapes. Sizedness, base
    /// address space, and inbounds proofs belong to other GEP checks/analyses.
    pub fn gep_type_path(
        &self,
        source: &(impl TypeLike + ?Sized),
        indices: &[ValueId],
    ) -> Result<Vec<GepTypeStep>, IrError> {
        let source = source.get_in(&self.types);
        // The module's types are bound already; this checks that `source` binds.
        self.bound_shape(source)?;
        let mut path = Vec::with_capacity(indices.len());
        self.walk_gep_types(source, indices, |index, kind, container, result| {
            path.push(GepTypeStep {
                index,
                kind,
                container_type: container.clone(),
                result_type: result.clone(),
            });
        })?;
        Ok(path)
    }

    /// Current linked GEP instruction path. The base pointer need not be filled
    /// for a type-only query; every index and source-type property must exist.
    pub fn instruction_gep_type_path(
        &self,
        id: InstructionId,
    ) -> Result<Vec<GepTypeStep>, IrError> {
        let instruction = self.instruction(id)?;
        if instruction.opcode != Opcode::GetElementPtr {
            return Err(IrError::InvalidGep);
        }
        let properties = instruction.gep_properties().ok_or(IrError::InvalidGep)?;
        let operands = instruction.gep_operands().ok_or(IrError::InvalidGep)?;
        let indices = operands
            .indices
            .iter()
            .map(|&slot| self.operand(slot)?.value.ok_or(IrError::BrokenLink))
            .collect::<Result<Vec<_>, _>>()?;
        self.gep_type_path(&self.types[properties.source_element_type], &indices)
    }

    /// Current linked GEP constant-expression path.
    pub fn constant_gep_type_path(&self, value: ValueId) -> Result<Vec<GepTypeStep>, IrError> {
        let Some(Constant::GetElementPtr {
            properties,
            operands,
        }) = self.value(value)?.constant()
        else {
            return Err(IrError::InvalidGep);
        };
        let (_, indices) = operands.split_first().ok_or(IrError::InvalidGep)?;
        let indices = indices
            .iter()
            .map(|&slot| self.operand(slot)?.value.ok_or(IrError::BrokenLink))
            .collect::<Result<Vec<_>, _>>()?;
        self.gep_type_path(&self.types[properties.source_element_type], &indices)
    }

    pub(super) fn walk_gep_types(
        &self,
        source: &Type,
        indices: &[ValueId],
        mut visit: impl FnMut(ValueId, GepIndexKind, &Type, &Type),
    ) -> Result<(), IrError> {
        let mut current = source;
        self.resolve_named_type(current)?;
        let mut vector_shape = None;
        for (position, &index) in indices.iter().enumerate() {
            if let Some(shape) = gep_integer_shape(&self.types, self.value_type(index)?)
                .ok_or(IrError::TypeMismatch)?
            {
                if vector_shape.is_some_and(|previous| previous != shape) {
                    return Err(IrError::TypeMismatch);
                }
                vector_shape = Some(shape);
            }
            let (kind, result) = if position == 0 {
                (GepIndexKind::Pointer, current)
            } else {
                match self.resolve_named_type(current)? {
                    Type::Array { element, .. } => (GepIndexKind::Array, &self.types[*element]),
                    Type::Vector { element, .. } => (GepIndexKind::Vector, &self.types[*element]),
                    Type::Struct { fields, .. } => {
                        let field = self.gep_struct_index(index)?;
                        (
                            GepIndexKind::StructField(field),
                            &self.types[*fields.get(field).ok_or(IrError::InvalidGep)?],
                        )
                    }
                    _ => return Err(IrError::InvalidGep),
                }
            };
            self.resolve_named_type(result)?;
            visit(index, kind, current, result);
            current = result;
        }
        Ok(())
    }

    /// Decode a scalar i32 or a uniform fixed vector of i32 struct selectors.
    /// Supported constant expressions fold before comparison. The result uses
    /// the unsigned i32 bit pattern; the caller checks the struct field bound.
    /// Undef, poison, symbolic, non-uniform, and scalable selectors are invalid.
    pub fn gep_struct_index(&self, value: ValueId) -> Result<usize, IrError> {
        let candidate = self.value(value)?;
        match &self.types[candidate.ty] {
            Type::Integer(32) => self.scalar_struct_index(value),
            Type::Vector {
                count,
                scalable: false,
                element,
            } if *count > 0 && *element == TypeRef::I32 => {
                let mut folder = IntegerFolder::new(self);
                let common = struct_field(
                    folder
                        .fold_lane(value, 0)
                        .map_err(|_| IrError::InvalidGep)?,
                )?;
                // A compact uniform expression does not need to materialize or
                // visit every lane, even for a very large fixed vector.
                if folder
                    .uniform_vector_expression(value)
                    .map_err(|_| IrError::InvalidGep)?
                {
                    return Ok(common);
                }
                for lane in 1..*count {
                    let field = struct_field(
                        folder
                            .fold_lane(value, lane)
                            .map_err(|_| IrError::InvalidGep)?,
                    )?;
                    if common != field {
                        return Err(IrError::InvalidGep);
                    }
                }
                Ok(common)
            }
            _ => Err(IrError::InvalidGep),
        }
    }

    fn scalar_struct_index(&self, value: ValueId) -> Result<usize, IrError> {
        if self.value(value)?.ty != TypeRef::I32 {
            return Err(IrError::InvalidGep);
        }
        struct_field(
            self.fold_integer_constant(value)
                .map_err(|_| IrError::InvalidGep)?,
        )
    }
}

fn struct_field(folded: IntegerConstantFold) -> Result<usize, IrError> {
    let IntegerConstantFold::Value(integer) = folded else {
        return Err(IrError::InvalidGep);
    };
    let mut number = integer.to_bigint();
    if number < BigInt::from(0_u8) {
        number += BigInt::from(1_u8) << 32;
    }
    number.to_usize().ok_or(IrError::InvalidGep)
}
