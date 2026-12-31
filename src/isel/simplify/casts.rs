//! casts.md: the rules of every cast (Python's `isel/simplify/casts.py`).
//!
//! Every cast is pure: its only operand is the source, and it takes no state. Bitcasts keep
//! bits and fold vectors by lanes in memory order ([`fold_bitcast`]); the other casts share
//! `simplify_cast()`, which takes the operation name, behind one small function per cast for
//! the rule table.
use super::constant::{C, Const};
use super::context::{
    FLAG_NONNULL, FLAG_NSW, FLAG_NUW, IntLane, Props, Simplified, Sx, Term, as_constant,
    is_float_format, logical_type, mask, producer, property_flags, scalar, signed, term_type,
};
use super::floating::{FloatClass, Fraction, decode_value, encode_magnitude, float_format};
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_analysis::known_bits::{known_bits, num_sign_bits};
use crate::llvm_ir::DataLayout;
use crate::mir::generic::GenericProps;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::{One, Signed, ToPrimitive, Zero};
use std::rc::Rc;

/// A lane of a constant: its bits, or the undef or poison value it is (Python's `Lane`).
type Lane = IntLane;

/// The width of an integer or floating-point type.
fn scalar_bits(ty: &LlvmType) -> Option<u32> {
    match ty {
        LlvmType::Integer(bits) => Some(*bits),
        ty if is_float_format(ty) || *ty == LlvmType::PpcFp128 => {
            crate::llvm_text::floating::float_type_bits(ty.to_llvm()?.get())
        }
        _ => None,
    }
}

fn scalar_constant_bits(constant: &Const, ty: &LlvmType) -> Option<BigInt> {
    match (constant, ty) {
        (Const::Int { value, .. }, LlvmType::Integer(bits)) => Some(value & mask(*bits)),
        (Const::Fp { bits, .. }, _) => Some(BigInt::from(*bits)),
        _ => None,
    }
}

/// The lanes of an integer, floating-point or fixed vector constant and their width; a scalar
/// is a single lane.
fn lanes(constant: &Const, ty: &LlvmType) -> Option<(Vec<Lane>, u32)> {
    let LlvmType::Vector {
        count,
        scalable,
        element,
    } = ty
    else {
        let bits = scalar_constant_bits(constant, ty)?;
        let width = scalar_bits(ty)?;
        return Some((vec![Lane::Int(bits)], width));
    };
    let width = scalar_bits(element)?;
    if *scalable {
        return None;
    }
    let lanes = match constant {
        Const::Zero { .. } => vec![Lane::Int(BigInt::zero()); *count as usize],
        Const::Vector { lanes, .. } => {
            let mut result = Vec::with_capacity(lanes.len());
            for lane in lanes {
                match &**lane {
                    Const::Poison { .. } => result.push(Lane::Poison),
                    Const::Undef { .. } => result.push(Lane::Undef),
                    lane => result.push(Lane::Int(scalar_constant_bits(lane, element)?)),
                }
            }
            result
        }
        _ => return None,
    };
    Some((lanes, width))
}

/// Lanes of `width` bits, in memory order, as one wider lane. As in LLVM, all poison is poison,
/// all undefined is undef, and otherwise undefined lanes read as zero.
fn join(layout: &DataLayout, lanes: &[Lane], width: u32) -> Lane {
    if !lanes.iter().any(|lane| matches!(lane, Lane::Int(_))) {
        return if lanes.contains(&Lane::Undef) {
            Lane::Undef
        } else {
            lanes[0].clone()
        };
    }
    // A bitcast is a store and a load: lane 0 is at the lowest address.
    let ordered: Vec<&Lane> = if layout.little_endian() {
        lanes.iter().collect()
    } else {
        lanes.iter().rev().collect()
    };
    let mut result = BigInt::zero();
    for (index, lane) in ordered.into_iter().enumerate() {
        if let Lane::Int(bits) = lane {
            result |= bits << (index * width as usize);
        }
    }
    Lane::Int(result)
}

/// A lane as `count` lanes of `width` bits, in memory order; undef and poison split into lanes
/// of their own kind.
fn split(layout: &DataLayout, lane: &Lane, width: u32, count: usize) -> Vec<Lane> {
    let Lane::Int(bits) = lane else {
        return vec![lane.clone(); count];
    };
    let lane_mask = mask(width);
    let mut parts: Vec<Lane> = (0..count)
        .map(|index| Lane::Int((bits >> (index * width as usize)) & &lane_mask))
        .collect();
    if !layout.little_endian() {
        parts.reverse();
    }
    parts
}

fn scalar_constant(lane: &Lane, ty: &LlvmType) -> C {
    match lane {
        Lane::Poison => Const::poison(ty.clone()),
        Lane::Undef => Const::undef(ty.clone()),
        Lane::Int(bits) => match ty {
            // An i1 constant holds 0 or 1, every other one its signed value.
            LlvmType::Integer(width) => {
                let mut value = bits.clone();
                if *width > 1 && value >= BigInt::one() << (width - 1) {
                    value -= BigInt::one() << width;
                }
                Const::int(ty.clone(), value)
            }
            _ => Const::fp(ty.clone(), bits.to_u128().expect("floating bits")),
        },
    }
}

fn lanes_constant(lanes: &[Lane], ty: &LlvmType, element: &LlvmType) -> C {
    if lanes.iter().all(|lane| *lane == Lane::Poison) {
        return Const::poison(ty.clone());
    }
    if lanes.iter().all(IntLane::is_undef) {
        return Const::undef(ty.clone());
    }
    if lanes
        .iter()
        .all(|lane| matches!(lane, Lane::Int(bits) if bits.is_zero()))
    {
        return Const::zero_aggregate(ty.clone());
    }
    Rc::new(Const::Vector {
        ty: ty.clone(),
        lanes: lanes
            .iter()
            .map(|lane| scalar_constant(lane, element))
            .collect(),
    })
}

fn size_in_bits(layout: &DataLayout, ty: &LlvmType) -> Option<u64> {
    {
        let t = ty.to_llvm()?;
        layout.size_in_bits(&t.types, t.get())
    }
    .ok()
}

/// `cast.constant` for bitcasts: the same bits as a constant of `ty`.
///
/// Undefined lanes fold as LLVM's ConstantFolding does: lane by lane where lanes split or keep
/// their width, read as zero where they merge with defined lanes or into a scalar.
pub fn fold_bitcast(layout: &DataLayout, constant: &C, ty: &LlvmType) -> Option<C> {
    if constant.is_poison() {
        return Some(Const::poison(ty.clone()));
    }
    if constant.is_undef_or_poison() {
        return Some(Const::undef(ty.clone()));
    }
    if [constant.ty(), ty]
        .into_iter()
        .any(|t| matches!(t, LlvmType::Vector { scalable: true, .. }))
    {
        return None;
    }
    if size_in_bits(layout, constant.ty())? != size_in_bits(layout, ty)? {
        return None;
    }
    let (source, width) = lanes(constant, constant.ty())?;
    let LlvmType::Vector {
        count,
        scalable,
        element,
    } = ty
    else {
        scalar_bits(ty)?;
        return Some(scalar_constant(&join(layout, &source, width), ty));
    };
    let lane_width = scalar_bits(element)?;
    if *scalable {
        return None;
    }
    let result: Vec<Lane> = if width % lane_width == 0 {
        let count = (width / lane_width) as usize;
        source
            .iter()
            .flat_map(|lane| split(layout, lane, lane_width, count))
            .collect()
    } else if lane_width % width == 0 {
        let count = (lane_width / width) as usize;
        source
            .chunks(count)
            .map(|chunk| join(layout, chunk, width))
            .collect()
    } else if source.iter().all(|lane| matches!(lane, Lane::Int(_))) {
        let whole = join(layout, &source, width);
        split(layout, &whole, lane_width, *count as usize)
    } else {
        return None;
    };
    Some(lanes_constant(&result, ty, element))
}

/// casts.md: `cast.constant`, `cast.identity` and `cast.cancel`.
pub fn simplify_bitcast(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    _properties: Props,
) -> Option<Simplified> {
    // A cast is pure: its only operand is the source, it takes no state.
    let source = &operands[0];
    // cast.constant
    if let Some(constant) = as_constant(sx, source)
        && let Some(folded) = fold_bitcast(sx.layout, &constant, ty)
    {
        return Some(Term::Const(folded));
    }
    // cast.identity: bitcast X : T to T -> X
    if term_type(sx, source).as_ref() == Some(ty) {
        return Some(source.clone());
    }
    // cast.cancel: bitcast (bitcast X : T to U) to T -> X
    if let Some(inner_cast) = producer(sx, source, GenericOp::Bitcast) {
        let inner = sx.operand(inner_cast, 0);
        if logical_type(&sx.mir.value(inner).ty).as_ref() == Some(ty) {
            return Some(Term::Value(inner));
        }
    }
    None
}

/// The ordered cast pairs whose composition from T back to T is an identity, as outer ->
/// inners: casts.md's cast.cancel table. The pointer pairs have width conditions as well, see
/// `cancels()`.
fn cancelling(outer: GenericOp) -> &'static [GenericOp] {
    match outer {
        GenericOp::Trunc => &[GenericOp::Zext, GenericOp::Sext],
        GenericOp::Fptrunc => &[GenericOp::Fpext],
        GenericOp::Inttoptr => &[GenericOp::Ptrtoint],
        GenericOp::Ptrtoint => &[GenericOp::Inttoptr],
        GenericOp::Ptrtoaddr => &[GenericOp::Inttoptr],
        GenericOp::AddrSpaceCast => &[GenericOp::AddrSpaceCast],
        _ => &[],
    }
}

/// The flag of a truncation that an extension undoes (ext.trunc.nowrap).
fn nowrap_flags(outer: GenericOp) -> u32 {
    match outer {
        GenericOp::Zext => FLAG_NUW,
        GenericOp::Sext => FLAG_NSW,
        _ => 0,
    }
}

/// Casts of undef that LLVM folds to zero: their result is bounded.
fn undef_to_zero(name: GenericOp) -> bool {
    matches!(
        name,
        GenericOp::Zext | GenericOp::Sext | GenericOp::Uitofp | GenericOp::Sitofp
    )
}

fn is_null(constant: &Const) -> bool {
    match constant {
        Const::Int { value, .. } => value.is_zero(),
        Const::Fp { bits, .. } => *bits == 0,
        Const::Null { .. } | Const::Zero { .. } => true,
        _ => false,
    }
}

fn null(ty: &LlvmType) -> Option<C> {
    match ty {
        LlvmType::Vector { .. } => Some(Const::zero_aggregate(ty.clone())),
        LlvmType::Integer(_) => Some(Const::int(ty.clone(), 0)),
        LlvmType::Pointer { .. } => Some(Const::null(ty.clone())),
        ty if is_float_format(ty) || *ty == LlvmType::PpcFp128 => Some(Const::fp(ty.clone(), 0)),
        _ => None,
    }
}

/// The signed value of the `bits`-wide integer `unsigned`, an `i1` as 0 or -1.
fn signed_source(unsigned: &BigInt, bits: u32) -> BigInt {
    if bits > 1 {
        signed(unsigned, bits)
    } else {
        -unsigned
    }
}

/// A cast of a defined, non-null scalar constant.
fn fold_scalar_cast(name: GenericOp, constant: &Const, ty: &LlvmType) -> Option<C> {
    if let Const::Int {
        ty: source,
        value: int,
    } = constant
    {
        let LlvmType::Integer(source_bits) = source else {
            panic!("an integer constant of a non-integer type");
        };
        let unsigned = int & mask(*source_bits);
        if let LlvmType::Integer(bits) = ty {
            if name == GenericOp::Zext {
                return Some(Const::int(ty.clone(), signed(&unsigned, *bits)));
            }
            if matches!(name, GenericOp::Sext | GenericOp::Trunc) {
                let value = signed_source(&unsigned, *source_bits);
                return Some(Const::int(ty.clone(), signed(&value, *bits)));
            }
        }
        let fmt = if is_float_format(ty) {
            float_format(ty)
        } else {
            None
        };
        if let Some(fmt) = fmt
            && matches!(name, GenericOp::Uitofp | GenericOp::Sitofp)
        {
            let mut value = unsigned;
            if name == GenericOp::Sitofp {
                value = signed_source(&value, *source_bits);
            }
            let (bits, _exact) =
                encode_magnitude(fmt, value.is_negative(), &Fraction::integer(value.abs()));
            return Some(Const::fp(ty.clone(), bits));
        }
        return None;
    }
    let Const::Fp {
        ty: source,
        bits: source_bits,
    } = constant
    else {
        return None;
    };
    let fmt = float_format(source)?;
    let value = decode_value(fmt, *source_bits);
    if matches!(name, GenericOp::Fpext | GenericOp::Fptrunc) {
        if !is_float_format(ty) {
            return None;
        }
        let target = float_format(ty)?;
        let bits = if value.float_class == FloatClass::Nan {
            // The payload keeps its distance from the quiet bit, losing low bits when
            // narrowed, and a signaling NaN is quieted.
            let shift = target.precision as i32 - fmt.precision as i32;
            let payload = if shift >= 0 {
                value.payload << shift
            } else {
                value.payload >> -shift
            };
            target.nan(value.negative, payload, false)
        } else {
            crate::llvm_text::floating::convert(*source_bits, fmt, target).0
        };
        return Some(Const::fp(ty.clone(), bits));
    }
    if let (GenericOp::Fptosi | GenericOp::Fptoui, LlvmType::Integer(bits)) = (name, ty) {
        if value.float_class != FloatClass::Finite {
            return Some(Const::poison(ty.clone()));
        }
        // Rounds toward zero; a result out of range is poison.
        let mut integer = value.magnitude.truncate();
        if value.negative {
            integer = -integer;
        }
        let (low, high) = if name == GenericOp::Fptosi {
            if *bits == 1 {
                (BigInt::from(-1), BigInt::zero())
            } else {
                (
                    -(BigInt::one() << (bits - 1)),
                    (BigInt::one() << (bits - 1)) - 1,
                )
            }
        } else {
            (BigInt::zero(), mask(*bits))
        };
        if !(low <= integer && integer <= high) {
            return Some(Const::poison(ty.clone()));
        }
        return Some(Const::int(ty.clone(), signed(&integer, *bits)));
    }
    None
}

/// `cast.constant` for casts other than bitcast, after LLVM's ConstantFoldCastInstruction:
/// poison stays poison, undef becomes zero where the result is bounded and undef otherwise,
/// null stays null except across address spaces, vectors fold lane by lane.
pub fn fold_cast(name: GenericOp, constant: &C, ty: &LlvmType) -> Option<C> {
    if constant.is_poison() {
        return Some(Const::poison(ty.clone()));
    }
    if constant.is_undef_or_poison() {
        return if undef_to_zero(name) {
            null(ty)
        } else {
            Some(Const::undef(ty.clone()))
        };
    }
    if name == GenericOp::AddrSpaceCast {
        return None;
    }
    if is_null(constant) {
        return null(ty);
    }
    if let LlvmType::Vector {
        scalable, element, ..
    } = ty
    {
        let Const::Vector { lanes, .. } = &**constant else {
            return None;
        };
        if *scalable {
            return None;
        }
        let mut folded = Vec::with_capacity(lanes.len());
        for lane in lanes {
            folded.push(fold_cast(name, lane, element)?);
        }
        // As LLVM's constants are uniqued: whole poison, undef or zero.
        if folded.iter().all(|lane| lane.is_poison()) {
            return Some(Const::poison(ty.clone()));
        }
        if folded.iter().all(|lane| lane.is_undef_or_poison()) {
            return Some(Const::undef(ty.clone()));
        }
        if folded.iter().all(|lane| is_null(lane)) {
            return Some(Const::zero_aggregate(ty.clone()));
        }
        return Some(Rc::new(Const::Vector {
            ty: ty.clone(),
            lanes: folded,
        }));
    }
    fold_scalar_cast(name, constant, ty)
}

fn integer_bits(ty: &LlvmType) -> Option<u32> {
    match scalar(ty) {
        LlvmType::Integer(bits) => Some(*bits),
        _ => None,
    }
}

fn address_space(ty: &LlvmType) -> Option<u32> {
    match scalar(ty) {
        LlvmType::Pointer { address_space } => Some(*address_space),
        _ => None,
    }
}

/// Whether `outer (inner X : T to U) to T` is X, given T and the names match the cast.cancel
/// table: the pointer pairs keep every bit.
fn cancels(sx: &Sx<'_>, outer: GenericOp, inner: OperationId, ty: &LlvmType) -> bool {
    let result = sx.mir.operation(inner).results()[0];
    let Some(middle) = logical_type(&sx.mir.value(result).ty) else {
        return false;
    };
    let layout = sx.layout;
    if outer == GenericOp::Inttoptr {
        let (Some(bits), Some(space)) = (integer_bits(&middle), address_space(ty)) else {
            return false;
        };
        return layout
            .pointer_size_bits(space)
            .is_ok_and(|size| u64::from(bits) >= size);
    }
    if matches!(outer, GenericOp::Ptrtoint | GenericOp::Ptrtoaddr) {
        let (Some(bits), Some(space)) = (integer_bits(ty), address_space(&middle)) else {
            return false;
        };
        let size = if outer == GenericOp::Ptrtoint {
            layout.pointer_size_bits(space)
        } else {
            layout.index_size_bits(space)
        };
        return size.is_ok_and(|size| size >= u64::from(bits));
    }
    true
}

/// The base and byte offset of a ptradd, which LLVM spells as a GEP over i8.
fn ptradd_parts(sx: &Sx<'_>, value: ValueId) -> Option<(ValueId, ValueId)> {
    let operation = sx.op(value)?;
    let name = GenericOp::from_id(sx.opcode(operation))?;
    if name != GenericOp::PtrAdd && name != GenericOp::Gep {
        return None;
    }
    let operands = sx.operands(operation);
    if name == GenericOp::Gep {
        let GenericProps::Gep(properties) = sx.generic(operation) else {
            return None;
        };
        if operands.len() != 2
            || logical_type(&properties.source_element_type) != Some(LlvmType::Integer(8))
        {
            return None;
        }
    }
    Some((operands[0], operands[1]))
}

/// ptrtoaddr.ptradd.roundtrip: ptrtoaddr (ptradd P, (sub X, (address P))) to iN -> X.
fn ptrtoaddr_roundtrip(sx: &Sx<'_>, source: ValueId, ty: &LlvmType) -> Option<Simplified> {
    let (base, offset) = ptradd_parts(sx, source)?;
    let base_type = logical_type(&sx.mir.value(base).ty).unwrap_or_else(|| ty.clone());
    let space = address_space(&base_type)?;
    let LlvmType::Integer(bits) = ty else {
        return None;
    };
    if sx.layout.index_size_bits(space).ok()? != u64::from(*bits) {
        return None;
    }
    let sub = sx.op(offset)?;
    if sx.opcode(sub) != GenericOp::Sub.id() {
        return None;
    }
    let (x, address) = (sx.operand(sub, 0), sx.operand(sub, 1));
    let to_address = sx.op(address)?;
    if sx.opcode(to_address) != GenericOp::Ptrtoint.id()
        && sx.opcode(to_address) != GenericOp::Ptrtoaddr.id()
    {
        return None;
    }
    if sx.operand(to_address, 0) == base && logical_type(&sx.mir.value(x).ty).as_ref() == Some(ty) {
        return Some(Term::Value(x));
    }
    None
}

/// ext.trunc.known: the truncation of `x` loses nothing that the extension would not restore. The
/// bits above the narrow width are known zero for a zext and copies of the narrow sign bit for a
/// sext, as if the truncation had its nuw or nsw.
fn truncation_keeps(
    sx: &Sx<'_>,
    name: GenericOp,
    truncated: ValueId,
    x: ValueId,
    ty: &LlvmType,
) -> bool {
    let Some(narrow_type) = logical_type(&sx.mir.value(truncated).ty) else {
        return false;
    };
    let (LlvmType::Integer(narrow), LlvmType::Integer(wide)) = (scalar(&narrow_type), scalar(ty))
    else {
        return false;
    };
    let x = Term::Value(x);
    if name == GenericOp::Zext {
        return known_bits(sx, &x, 0)
            .is_some_and(|known| (*narrow..*wide).all(|bit| known.zero.bit(u64::from(bit))));
    }
    num_sign_bits(sx, &x, 0) > wide - narrow
}

/// casts.md for every cast but bitcast: `cast.constant`, `addrspacecast.nonnull.null`,
/// `cast.identity`, `cast.cancel`, `ext.trunc.nowrap`, `ext.trunc.known` and
/// `ptrtoaddr.ptradd.roundtrip`.
fn simplify_cast(
    sx: &mut Sx<'_>,
    name: GenericOp,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    // A cast is pure: its only operand is the source, it takes no state.
    let source = &operands[0];
    if let Some(constant) = as_constant(sx, source) {
        if let Some(folded) = fold_cast(name, &constant, ty) {
            return Some(Term::Const(folded));
        }
        // addrspacecast.nonnull.null: a null operand breaks the promise.
        if name == GenericOp::AddrSpaceCast
            && matches!(*constant, Const::Null { .. })
            && address_space(constant.ty()) == Some(0)
            && !sx.null_pointer_is_valid
            && property_flags(sx, properties) & FLAG_NONNULL != 0
        {
            return Some(Term::Const(Const::poison(ty.clone())));
        }
    }
    // cast.identity: zext, sext, trunc X : T to T -> X; MIR may build them.
    if matches!(name, GenericOp::Zext | GenericOp::Sext | GenericOp::Trunc)
        && term_type(sx, source).as_ref() == Some(ty)
    {
        return Some(source.clone());
    }
    let Term::Value(source) = source else {
        return None;
    };
    let source = *source;
    if let Some(inner) = sx.op(source) {
        let inner_name = GenericOp::from_id(sx.opcode(inner));
        let required = nowrap_flags(name);
        if let Some(inner_name) = inner_name
            && cancelling(name).contains(&inner_name)
        {
            // cast.cancel: cast2 (cast1 X : T to U) to T -> X
            let x = sx.operand(inner, 0);
            if logical_type(&sx.mir.value(x).ty).as_ref() == Some(ty)
                && cancels(sx, name, inner, ty)
            {
                return Some(Term::Value(x));
            }
        } else if inner_name == Some(GenericOp::Trunc) && required != 0 {
            // ext.trunc.nowrap: zext (trunc nuw X) -> X, sext (trunc nsw X) -> X;
            // ext.trunc.known: the same when known bits show the flag would hold.
            let x = sx.operand(inner, 0);
            if logical_type(&sx.mir.value(x).ty).as_ref() == Some(ty)
                && (property_flags(sx, Props::Op(inner)) & required != 0
                    || truncation_keeps(sx, name, source, x, ty))
            {
                return Some(Term::Value(x));
            }
        }
    }
    if name == GenericOp::Ptrtoaddr {
        return ptrtoaddr_roundtrip(sx, source, ty);
    }
    None
}

macro_rules! cast_rules {
    ($($function:ident => $name:ident,)*) => {
        $(
            pub fn $function(
                sx: &mut Sx<'_>,
                operands: &[Term],
                ty: &LlvmType,
                properties: Props,
            ) -> Option<Simplified> {
                simplify_cast(sx, GenericOp::$name, operands, ty, properties)
            }
        )*
    };
}

cast_rules! {
    simplify_trunc => Trunc,
    simplify_zext => Zext,
    simplify_sext => Sext,
    simplify_fptrunc => Fptrunc,
    simplify_fpext => Fpext,
    simplify_uitofp => Uitofp,
    simplify_sitofp => Sitofp,
    simplify_fptoui => Fptoui,
    simplify_fptosi => Fptosi,
    simplify_inttoptr => Inttoptr,
    simplify_ptrtoint => Ptrtoint,
    simplify_ptrtoaddr => Ptrtoaddr,
    simplify_addrspacecast => AddrSpaceCast,
}
