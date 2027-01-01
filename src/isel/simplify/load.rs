//! load.md: folding loads from constant globals (Python's `isel/simplify/load.py`).
//!
//! [`simplify_load`] is LLVM 23's simplifyLoadInst: a constant pointer folds with
//! ConstantFoldLoadFromConstPtr, otherwise a load from a constant global with a definitive
//! initializer folds if the initializer is uniform or the pointer is a constant offset from the
//! global, also through the invariant-group intrinsics. Folding reads the initializer at the
//! offset: an element of the loaded type exactly there, poison out of bounds, a uniform
//! initializer, or its bytes in the data layout's order (FoldReinterpretLoadFromConst),
//! undefined and zero bytes reading as zero. The operands are the pointer and, mostly, a state.
use super::casts::fold_bitcast;
use super::constant::{C, Const, ConstExpr, ExprOpcode};
use super::context::{
    Props, Simplified, Sx, Term, all_ones, as_constant, constant_elements, is_float_format,
    lane_count, mask, null_of, scalar, signed, to_signed,
};
use super::value_tracking::{GlobalKind, global_value, strip_offsets, underlying_object};
use crate::isel::constant_bytes::has_definitive_constant_initializer;
use crate::isel::generic_rewrite::{GepIndex, decompose_indices};
use crate::llvm_ir::{DataLayout, GlobalId};
use crate::mir::LlvmType;
use crate::mir::generic::GenericProps;
use num_bigint::{BigInt, Sign};
use num_integer::Integer;
use num_traits::{ToPrimitive, Zero};
use std::rc::Rc;

/// What FoldReinterpretLoadFromConst reads at most.
const MAX_BYTES: u32 = 32;

/// The width of a floating-point format (Python's `FORMATS[typ].bits`).
fn format_bits(ty: &LlvmType) -> Option<u32> {
    Some(match ty {
        LlvmType::Half | LlvmType::BFloat => 16,
        LlvmType::Float => 32,
        LlvmType::Double => 64,
        LlvmType::X86Fp80 => 80,
        LlvmType::Fp128 => 128,
        _ => return None,
    })
}

/// Constant::isNullValue, also of aggregates of null values.
fn is_null(constant: &Const) -> bool {
    match constant {
        Const::Zero { .. } | Const::Null { .. } => true,
        Const::Int { value, .. } => value.is_zero(),
        Const::Fp { bits, .. } => *bits == 0,
        Const::DataArray { bytes, .. } => bytes.iter().all(|&b| b == 0),
        Const::Array { elements, .. } => elements.iter().all(|e| is_null(e)),
        Const::Struct { fields, .. } => fields.iter().all(|f| is_null(f)),
        Const::Vector { lanes, .. } => lanes.iter().all(|l| is_null(l)),
        _ => false,
    }
}

/// Constant::isAllOnesValue: integers, floats and vector splats.
fn is_all_ones(constant: &C) -> bool {
    let ty = constant.ty();
    match &**constant {
        Const::Int { value, .. } => {
            let LlvmType::Integer(bits) = ty else {
                panic!("AssertionError: an integer constant of another type");
            };
            (value & mask(*bits)) == mask(*bits)
        }
        Const::Fp { bits, .. } => {
            format_bits(ty).is_some_and(|width| BigInt::from(*bits) == mask(width))
        }
        _ if ty.is_vector() => constant_elements(constant)
            .is_some_and(|lanes| !lanes.is_empty() && lanes.iter().all(is_all_ones)),
        _ => false,
    }
}

fn all_ones_of(ty: &LlvmType) -> Option<C> {
    let element = scalar(ty);
    if let LlvmType::Integer(_) = element {
        return Some(all_ones(ty));
    }
    let width = format_bits(element)?;
    let lane = Const::fp(element.clone(), u128::MAX >> (128 - width));
    if ty.is_vector() {
        return Some(Rc::new(Const::Vector {
            ty: ty.clone(),
            lanes: vec![lane; lane_count(ty)],
        }));
    }
    Some(lane)
}

fn llvm(ty: &LlvmType) -> Option<crate::mir::ScratchType> {
    ty.to_llvm()
}

fn alloc_size(layout: &DataLayout, ty: &LlvmType) -> Option<u64> {
    let llvm = ty.to_llvm()?;
    layout.alloc_size(&llvm.types, llvm.get()).ok()
}

fn store_size(layout: &DataLayout, ty: &LlvmType) -> Option<u64> {
    let llvm = ty.to_llvm()?;
    layout.store_size(&llvm.types, llvm.get()).ok()
}

fn size_in_bits(layout: &DataLayout, ty: &LlvmType) -> Option<u64> {
    let llvm = llvm(ty)?;
    layout.size_in_bits(&llvm.types, llvm.get()).ok()
}

/// LLVM's ConstantFoldLoadFromUniformValue.
fn uniform(layout: &DataLayout, initializer: &C, ty: &LlvmType) -> Option<C> {
    if initializer.is_poison() {
        return Some(Const::poison(ty.clone()));
    }
    if initializer.is_undef_or_poison() {
        return Some(Const::undef(ty.clone()));
    }
    let initializer_type = initializer.ty();
    if size_in_bits(layout, initializer_type)? != 8 * store_size(layout, initializer_type)? {
        return None;
    }
    if is_null(initializer) {
        return null_of(ty);
    }
    let element = scalar(ty);
    if is_all_ones(initializer)
        && (matches!(element, LlvmType::Integer(_)) || is_float_format(element))
    {
        return all_ones_of(ty);
    }
    None
}

/// LLVM's getConstantAtOffset: the element that starts exactly at the offset, descending
/// through aggregates.
fn element_at(layout: &DataLayout, constant: &C, offset: &BigInt) -> Option<C> {
    if offset.is_zero() {
        return Some(constant.clone());
    }
    match &**constant {
        Const::Struct { ty, fields } => {
            let llvm = llvm(ty)?;
            let struct_layout = layout.struct_layout(&llvm.types, llvm.get()).ok()?;
            assert_eq!(
                fields.len(),
                struct_layout.field_offsets.len(),
                "ValueError: zip() arguments differ in length"
            );
            for (field, &field_offset) in fields.iter().zip(&struct_layout.field_offsets) {
                let size = alloc_size(layout, field.ty())?;
                let field_offset = BigInt::from(field_offset);
                if field_offset <= *offset && *offset < &field_offset + size {
                    return element_at(layout, field, &(offset - field_offset));
                }
            }
            None
        }
        Const::Array {
            ty: LlvmType::Array { element, .. },
            elements: operands,
        }
        | Const::Vector {
            ty: LlvmType::Vector { element, .. },
            lanes: operands,
        } => {
            let stride = BigInt::from(alloc_size(layout, element)?);
            if stride.is_zero() {
                // Elements of no size: none starts past offset 0.
                return None;
            }
            let (index, remainder) = offset.div_mod_floor(&stride);
            let index = index.to_usize().filter(|&i| i < operands.len())?;
            element_at(layout, &operands[index], &remainder)
        }
        _ => None,
    }
}

/// LLVM's ReadDataFromGlobal: the bytes of a constant, in memory order; false where it cannot
/// read them.
struct Reader<'a> {
    layout: &'a DataLayout,
    data: Vec<u8>,
    start: i128,
}

/// Python's LayoutError, which the reader passes on to its caller.
struct LayoutFailure;

fn need<T>(value: Option<T>) -> Result<T, LayoutFailure> {
    value.ok_or(LayoutFailure)
}

impl Reader<'_> {
    fn integer(&mut self, value: &BigInt, at: i128, size: u64) {
        let value = value & mask(8 * size as u32);
        let (_, mut encoded) = value.to_bytes_le();
        encoded.resize(size as usize, 0);
        if !self.layout.little_endian() {
            encoded.reverse();
        }
        for (index, byte) in encoded.iter().enumerate() {
            let position = at + index as i128 - self.start;
            if 0 <= position && (position as usize) < self.data.len() {
                self.data[position as usize] = *byte;
            }
        }
    }

    fn read(&mut self, constant: &C, at: i128) -> Result<bool, LayoutFailure> {
        let layout = self.layout;
        let ty = constant.ty();
        let size = need(store_size(layout, ty))?;
        if at >= self.start + self.data.len() as i128
            || at + i128::from(need(alloc_size(layout, ty))?) <= self.start
        {
            return Ok(true);
        }
        match &**constant {
            Const::Undef { .. }
            | Const::Poison { .. }
            | Const::Zero { .. }
            | Const::Null { .. } => Ok(true),
            Const::Int { value, .. } => {
                self.integer(value, at, size);
                Ok(true)
            }
            Const::Fp { bits, .. } => {
                self.integer(&BigInt::from(*bits), at, size);
                Ok(true)
            }
            Const::DataArray { bytes, .. } => {
                for (index, byte) in bytes.iter().enumerate() {
                    let position = at + index as i128 - self.start;
                    if 0 <= position && (position as usize) < self.data.len() {
                        self.data[position as usize] = *byte;
                    }
                }
                Ok(true)
            }
            Const::Array {
                ty: LlvmType::Array { element, .. },
                elements: operands,
            }
            | Const::Vector {
                ty: LlvmType::Vector { element, .. },
                lanes: operands,
            } => {
                let vector = ty.is_vector();
                if vector && need(size_in_bits(layout, element))? % 8 != 0 {
                    return Ok(false);
                }
                let stride = if vector {
                    need(store_size(layout, element))?
                } else {
                    need(alloc_size(layout, element))?
                };
                for (index, lane) in operands.iter().enumerate() {
                    if !self.read(lane, at + index as i128 * i128::from(stride))? {
                        return Ok(false);
                    }
                }
                Ok(true)
            }
            Const::Struct { fields, .. } => {
                let struct_layout =
                    need(llvm(ty).and_then(|t| layout.struct_layout(&t.types, t.get()).ok()))?;
                assert_eq!(
                    fields.len(),
                    struct_layout.field_offsets.len(),
                    "ValueError: zip() arguments differ in length"
                );
                for (field, &offset) in fields.iter().zip(&struct_layout.field_offsets) {
                    if !self.read(field, at + i128::from(offset))? {
                        return Ok(false);
                    }
                }
                Ok(true)
            }
            _ => Ok(false),
        }
    }
}

/// LLVM's FoldReinterpretLoadFromConst.
fn reinterpret(layout: &DataLayout, initializer: &C, ty: &LlvmType, offset: &BigInt) -> Option<C> {
    if let LlvmType::Vector { scalable: true, .. } = ty {
        return None;
    }
    let LlvmType::Integer(bits) = ty else {
        if !(is_float_format(ty)
            || matches!(ty, LlvmType::Pointer { .. } | LlvmType::Vector { .. }))
        {
            return None;
        }
        let bits = size_in_bits(layout, ty)?;
        let loaded = reinterpret(layout, initializer, &LlvmType::Integer(bits as u32), offset)?;
        if loaded.is_undef_or_poison() {
            return Some(loaded.undef_like(ty.clone()));
        }
        if is_null(&loaded) {
            return null_of(ty);
        }
        if let LlvmType::Pointer { .. } = scalar(ty) {
            if ty.is_vector() {
                return None;
            }
            return Some(Rc::new(Const::Expr(ConstExpr {
                ty: ty.clone(),
                opcode: ExprOpcode::IntToPtr,
                operands: vec![loaded],
                nuw: false,
                nsw: false,
                source_element_type: None,
                inbounds: false,
                nusw: false,
                in_range: None,
                ptradd: false,
            })));
        }
        return fold_bitcast(layout, &loaded, ty);
    };
    let bits = *bits;
    let count = bits.div_ceil(8);
    if count > MAX_BYTES || count == 0 {
        return None;
    }
    if *offset <= BigInt::from(-i64::from(count)) {
        return Some(Const::poison(ty.clone()));
    }
    let size = alloc_size(layout, initializer.ty())?;
    if *offset >= BigInt::from(size) {
        return Some(Const::poison(ty.clone()));
    }
    let start = offset.to_i128().expect("an offset inside the initializer");
    let mut reader = Reader {
        layout,
        data: vec![0; count as usize],
        start,
    };
    match reader.read(initializer, 0) {
        Ok(true) => {}
        Ok(false) | Err(LayoutFailure) => return None,
    }
    let mut data = reader.data;
    if !layout.little_endian() {
        data.reverse();
    }
    let value = BigInt::from_bytes_le(Sign::Plus, &data) & mask(bits);
    Some(Const::int(ty.clone(), signed(&value, bits)))
}

/// The initializer of a global as a constant, read once; None if it has none or it cannot be
/// read.
fn initializer(sx: &Sx<'_>, global: GlobalId) -> Option<C> {
    if let Some(known) = sx.state.initializers.borrow().constants.get(&global) {
        return known.clone();
    }
    let read = || -> Option<C> {
        let data = sx.data?;
        let operand = data.global(global).ok()?.initializer?;
        let value = data.operand(operand).ok()?.value?;
        let mut cache = sx.state.initializers.borrow_mut();
        let printer = match cache.printing.take() {
            Some(state) => crate::llvm_print::ValuePrinter::resume(data, state),
            None => crate::llvm_print::ValuePrinter::new(data).ok()?,
        };
        let text = printer.typed(value);
        cache.printing = Some(printer.into_state());
        Const::parse_typed(&text.ok()?)
    };
    let constant = read();
    sx.state
        .initializers
        .borrow_mut()
        .constants
        .insert(global, constant.clone());
    constant
}

/// LLVM's ConstantFoldLoadFromConst on a global's initializer.
pub fn fold_from_global(
    sx: &Sx<'_>,
    variable: GlobalId,
    ty: &LlvmType,
    offset: &BigInt,
) -> Option<C> {
    let layout = sx.layout;
    let initializer = initializer(sx, variable)?;
    if let Some(element) = element_at(layout, &initializer, offset)
        && element.ty() == ty
    {
        return Some(element);
    }
    if *offset >= BigInt::from(alloc_size(layout, initializer.ty())?) {
        return Some(Const::poison(ty.clone()));
    }
    if let Some(uniform) = uniform(layout, &initializer, ty) {
        return Some(uniform);
    }
    reinterpret(layout, &initializer, ty, offset)
}

/// The global variable a constant is.
fn variable_of(sx: &Sx<'_>, constant: &C) -> Option<GlobalId> {
    if !matches!(&**constant, Const::Global { .. }) {
        return None;
    }
    match global_value(sx, &Term::Const(constant.clone()))?.kind {
        GlobalKind::Variable(id) => Some(id),
        _ => None,
    }
}

/// The constant global and byte offset a pointer constant or constant getelementptr chain
/// addresses (Python's `constant_global_address` of `llvm_ir.constant_bytes`).
fn constant_global_address(sx: &Sx<'_>, pointer: &C, depth: usize) -> Option<(GlobalId, BigInt)> {
    if depth >= 8 {
        return None;
    }
    if let Some(variable) = variable_of(sx, pointer) {
        return Some((variable, BigInt::zero()));
    }
    let Const::Expr(expression) = &**pointer else {
        return None;
    };
    match expression.opcode {
        ExprOpcode::GetElementPtr if expression.ptradd => {
            let offset = &expression.operands[1];
            let Const::Int {
                ty: LlvmType::Integer(bits),
                value,
            } = &**offset
            else {
                return None;
            };
            let (variable, base) = constant_global_address(sx, &expression.operands[0], depth + 1)?;
            let index_bits = sx.layout.index_size_bits(0).ok()? as u32;
            Some((variable, base + to_signed(value, (*bits).min(index_bits))))
        }
        ExprOpcode::GetElementPtr => {
            // decompose_gep: a scalar GEP over a sized source of scalar integer indices.
            let LlvmType::Pointer { address_space } = expression.ty else {
                return None;
            };
            let base = expression.operands.first()?;
            if *base.ty() != expression.ty {
                return None;
            }
            let source = expression.source_element_type.as_ref()?;
            let mut indices = Vec::new();
            for index in &expression.operands[1..] {
                let LlvmType::Integer(bits) = index.ty() else {
                    return None;
                };
                indices.push(GepIndex {
                    bits: *bits,
                    constant: match &**index {
                        Const::Int { value, .. } => Some(value.clone()),
                        _ => None,
                    },
                });
            }
            let (_, terms, offset) = decompose_indices(sx.layout, address_space, source, &indices)?;
            if !terms.is_empty() {
                return None;
            }
            let (variable, start) = constant_global_address(sx, base, depth + 1)?;
            Some((variable, start + offset))
        }
        ExprOpcode::BitCast => constant_global_address(sx, &expression.operands[0], depth + 1),
        _ => None,
    }
}

fn definitive(sx: &Sx<'_>, variable: GlobalId) -> bool {
    sx.data
        .is_some_and(|data| has_definitive_constant_initializer(data, variable))
}

/// load.constant, load.uniform and load.constant-offset.
pub fn simplify_load(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    if let Props::Op(operation) = properties
        && let GenericProps::Load(record) = sx.generic(operation)
        && (record.volatile || record.extension.is_some())
    {
        return None;
    }
    let pointer = &operands[0];
    let layout = sx.layout;
    if let Some(constant) = as_constant(sx, pointer) {
        let (variable, offset) = constant_global_address(sx, &constant, 0)?;
        if !definitive(sx, variable) {
            return None;
        }
        return fold_from_global(sx, variable, ty, &offset).map(Term::Const);
    }
    let variable = as_constant(sx, &underlying_object(sx, pointer))
        .and_then(|constant| variable_of(sx, &constant))?;
    if !definitive(sx, variable) {
        return None;
    }
    let initializer = initializer(sx, variable)?;
    if let Some(uniform) = uniform(layout, &initializer, ty) {
        return Some(Term::Const(uniform));
    }
    let Term::Value(pointer) = pointer else {
        panic!("AssertionError: a constant pointer");
    };
    let (base, mut offset) = strip_offsets(sx, *pointer, false, true);
    if as_constant(sx, &Term::Value(base)).and_then(|constant| variable_of(sx, &constant))
        != Some(variable)
    {
        return None;
    }
    let pointer_type = sx
        .data
        .and_then(|data| data.global(variable).ok())
        .and_then(|global| data_value_type(sx, global.value));
    if let Some(LlvmType::Pointer { address_space }) = pointer_type {
        let bits = layout.index_size_bits(address_space).ok()? as u32;
        if bits > 1 {
            offset = signed(&offset, bits);
        }
    }
    fold_from_global(sx, variable, ty, &offset).map(Term::Const)
}

/// The type of a global's value: its pointer type.
fn data_value_type(sx: &Sx<'_>, value: crate::llvm_ir::ValueId) -> Option<LlvmType> {
    let data = sx.data?;
    LlvmType::from_llvm(data.types(), data.value_type(value).ok()?)
}
