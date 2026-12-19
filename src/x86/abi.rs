//! Plan x86 ABI locations from LLVM types and expose simple register boundaries (Python's
//! `x86/isel/abi_phases.py` with `x86/calling_convention.py`).
//!
//! This is the first slice of ABI conversion: register-only scalar functions, ordinary calls, and
//! returns receive register constraints directly on their arguments, operands and results.
//! Semantic types and incoming extension facts remain attached to values; only required
//! extensions introduce operations. Stack arguments, aggregates, variadics, invokes, and special
//! calling conventions remain generic.
//!
//! The extensions that `signext` and `zeroext` ask of an argument or a result do not depend on
//! that: they are planned and inserted for every call, invoke and return, whatever its locations,
//! since LLVM compiles the other side to rely on them. An `i16 signext` -5 arrives as the 32 bits
//! 0xfffffffb in a register and in a stack slot alike.
use crate::bytes::ByteStrExt;
use crate::hash::HashMap;
use crate::ir::{OperationId, ValueId};
use crate::isel::aggregates::{aggregate_leaves, leaves};
use crate::isel::generic_build::Construction;
use crate::isel::legalize::extend_before;
use crate::isel::rewrite::matchers;
use crate::mir::generic::TailCallKind;
use crate::mir::{Constraint, Context, DataValue, Extension, GenericOp, LlvmType, Module, Type};

const GR_PARAMETERS: [&str; 6] = ["rdi", "rsi", "rdx", "rcx", "r8", "r9"];

/// Where an argument goes: a register, or a byte offset on the stack.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Location {
    Register(String),
    Stack(i64),
    /// A `byval` block: `size` bytes at `offset` from the stack pointer before the call, aligned
    /// to `align`; the caller copies the memory there.
    Block {
        offset: i64,
        size: i64,
        align: i64,
    },
}

#[derive(Clone, Debug)]
pub struct CallingConvention {
    pub argument_locations: Vec<Location>,
    pub return_values: Vec<String>,
    /// The result goes to memory: the caller passes a pointer to it as the first argument.
    pub return_pointer: bool,
    /// The rules are preserve_none's: its callee saves RBP alone, so a call of it changes RBX and
    /// R12 to R15 too.
    pub preserve_none: bool,
}

// LLVM's calling convention numbers that the x86 rules name.
pub const C: u16 = 0;
pub const FAST: u16 = 8;
pub const COLD: u16 = 9;
pub const PRESERVE_MOST: u16 = 14;
pub const PRESERVE_ALL: u16 = 15;
pub const PRESERVE_NONE: u16 = 21;
pub const X86_64_SYSV: u16 = 78;

/// The conventions that CC_X86_64 and RetCC_X86_64 assign as C and whose callees save C's
/// registers: C, fastcc (which changes the ABI only under -tailcallopt) and x86_64_sysvcc.
const AS_C: [u16; 3] = [C, FAST, X86_64_SYSV];
/// Assigned as C, but their callees save more than C's registers: a call may take them for C, a
/// definition would change registers its callers expect it to keep.
const AS_C_CALLS: [u16; 3] = [COLD, PRESERVE_MOST, PRESERVE_ALL];

/// Whether [`convention_rules`] knows the convention.
pub fn supported_convention(convention: u16, for_call: bool) -> bool {
    AS_C.contains(&convention)
        || (for_call && AS_C_CALLS.contains(&convention))
        || convention == PRESERVE_NONE
}

/// The convention whose rules [`decide_calling_conv_full`] applies for an LLVM calling convention
/// number: C or PRESERVE_NONE. A convention with other rules is refused.
pub fn convention_rules(convention: u16, for_call: bool) -> Result<u16, String> {
    if AS_C.contains(&convention) || (for_call && AS_C_CALLS.contains(&convention)) {
        return Ok(C);
    }
    if convention == PRESERVE_NONE {
        return Ok(PRESERVE_NONE);
    }
    let name = crate::llvm_text::calling_convention::KEYWORDS
        .iter()
        .find(|(_, number)| *number == convention)
        .map_or_else(|| format!("cc {convention}"), |(name, _)| name.to_string());
    Err(format!(
        "Unsupported calling convention {name}{}",
        if AS_C_CALLS.contains(&convention) {
            " in a definition"
        } else {
            ""
        }
    ))
}

/// CC_X86_64_Preserve_None's registers for i32 and i64, pointers included: the ones C's callees
/// save first, so that a preserve_none function can call C ones without saving its arguments.
/// Narrower integers fall through to C's rules on the same free registers.
const PRESERVE_NONE_GR_PARAMETERS: [&str; 12] = [
    "r12", "r13", "r14", "r15", "rdi", "rsi", "rdx", "rcx", "r8", "r9", "r11", "rax",
];

/// Whether the registers named `a` and `b` are the same one or a vector register and a part of it.
fn overlap(a: &str, b: &str) -> bool {
    a == b || (is_vector_register(a) && is_vector_register(b) && a[3..] == b[3..])
}

/// The first of `registers` no earlier argument took, nor a part of it, which it takes, as
/// CCAssignToReg allocates.
fn first_free(registers: &[&str], taken: &mut Vec<String>) -> Option<String> {
    let register = registers
        .iter()
        .find(|r| !taken.iter().any(|t| overlap(t, r)))?;
    taken.push(register.to_string());
    Some(register.to_string())
}

/// The registers an integer or pointer part may take: C's, or with preserve_none those of i32
/// and i64 (pointers and integers of 17 to 64 bits) or C's for narrower ones.
fn integer_registers(ty: &LlvmType, preserve_none: bool) -> &'static [&'static str] {
    if preserve_none && !matches!(ty, LlvmType::Integer(bits) if *bits <= 16) {
        &PRESERVE_NONE_GR_PARAMETERS
    } else {
        &GR_PARAMETERS
    }
}

/// Whether the type is one the first slice of the ABI plans: an integer of at most 64 bits, a
/// pointer, a float, a double or void.
fn scalar_type(ty: &LlvmType) -> bool {
    match ty {
        LlvmType::Integer(bits) => *bits <= 64,
        LlvmType::Pointer { .. } | LlvmType::Float | LlvmType::Double | LlvmType::Void => true,
        _ => false,
    }
}

fn is_floating(ty: &LlvmType) -> bool {
    matches!(ty, LlvmType::Float | LlvmType::Double)
}

/// Register and stack locations used to pass arguments and return values (scalar types only).
pub fn decide_calling_conv(
    result: &LlvmType,
    parameters: &[LlvmType],
    convention: u16,
) -> CallingConvention {
    let preserve_none = convention == PRESERVE_NONE;
    let mut taken = Vec::new();
    let mut fp = 0;
    let mut stack_offset = 0i64;
    let mut locations = Vec::new();
    for parameter in parameters {
        if is_floating(parameter) {
            if fp < 8 {
                locations.push(Location::Register(format!("xmm{fp}")));
                fp += 1;
            } else {
                locations.push(Location::Stack(stack_offset));
                stack_offset += 8;
            }
            continue;
        }
        match first_free(integer_registers(parameter, preserve_none), &mut taken) {
            Some(register) => locations.push(Location::Register(register)),
            None => {
                locations.push(Location::Stack(stack_offset));
                stack_offset += 8;
            }
        }
    }
    let return_values = match result {
        LlvmType::Void => Vec::new(),
        ty if is_floating(ty) => vec!["xmm0".to_string()],
        _ => vec!["rax".to_string()],
    };
    CallingConvention {
        argument_locations: locations,
        return_values,
        return_pointer: false,
        preserve_none,
    }
}

const GR_RETURNS: [&str; 3] = ["rax", "rdx", "rcx"];

/// The scalars a struct or array argument or result passes as, one after the other, down to those in
/// members that are aggregates; anything else is itself. A member of 65 to 128 bits is two i64 parts
/// with nothing to keep them together: CC_X86_64_I128 holds for an argument that is an i128 itself. An
/// integer wider than 128 bits passes as the i64 parts of its store size.
pub fn aggregate_members(ty: &LlvmType) -> Result<Vec<LlvmType>, String> {
    let ty = &*ty.resolved();
    match ty {
        LlvmType::Integer(bits) if *bits > 128 => {
            return Ok(vec![LlvmType::Integer(64); bits.div_ceil(64) as usize]);
        }
        LlvmType::Struct { .. } | LlvmType::Array { .. } => {}
        other => return Ok(vec![other.clone()]),
    }
    let members = aggregate_leaves(ty);
    if members
        .iter()
        .any(|m| matches!(m, LlvmType::Integer(bits) if *bits > 128))
    {
        return Err(format!("Unsupported aggregate argument or result: {ty:?}"));
    }
    Ok(members.into_iter().flat_map(limbs_or_self).collect())
}

/// The [`scalar_parts`] of a wide integer, or the scalar or vector itself.
fn limbs_or_self(leaf: LlvmType) -> Vec<LlvmType> {
    scalar_parts(&leaf).unwrap_or_else(|| vec![leaf])
}

/// The scalar types of a struct, array or wide integer value selected into several values: the
/// i64 limbs of `isel/wide_integers` for an integer.
pub fn scalar_parts(ty: &LlvmType) -> Option<Vec<LlvmType>> {
    match &*ty.resolved() {
        LlvmType::Integer(bits) if *bits > 64 => {
            let limbs = (128u32.max(1 << (32 - (bits - 1).leading_zeros())) / 64) as usize;
            Some(vec![LlvmType::Integer(64); limbs])
        }
        aggregate @ (LlvmType::Array { .. } | LlvmType::Struct { .. }) => {
            let leaves = aggregate_leaves(aggregate);
            Some(leaves.into_iter().flat_map(limbs_or_self).collect())
        }
        _ => None,
    }
}

fn part_count(ty: &LlvmType) -> usize {
    scalar_parts(ty).map_or(1, |parts| parts.len())
}

/// Where the parts of the member at `indices` are among the [`scalar_parts`] of a struct, array or
/// wide integer.
pub fn member_parts(ty: &LlvmType, indices: &[i64]) -> Option<std::ops::Range<usize>> {
    let mut ty = ty.clone();
    let mut start = 0;
    for &index in indices {
        let index = usize::try_from(index).ok()?;
        let member = match &*ty.resolved() {
            LlvmType::Struct { fields, .. } => {
                let before = fields.get(..index)?.iter();
                start += before.map(part_count).sum::<usize>();
                fields.get(index)?.clone()
            }
            LlvmType::Array { element, .. } => {
                start += index * part_count(element);
                (**element).clone()
            }
            // A limb of a wide integer.
            _ => return Some(start + index..start + index + 1),
        };
        ty = member;
    }
    Some(start..start + part_count(&ty))
}

/// The parts a value passes as at a call or return: those of [`scalar_parts`], but for an
/// integer wider than 128 bits the i64 parts of its store size.
pub fn abi_parts(ty: &LlvmType) -> Option<Vec<LlvmType>> {
    if matches!(ty, LlvmType::Integer(bits) if *bits > 128) {
        return aggregate_members(ty).ok();
    }
    scalar_parts(ty)
}

/// The bits of a vector of lanes a register holds: halves, floats, doubles, pointers or integers of
/// whole bytes.
fn vector_bits_of(ty: &LlvmType) -> Option<u64> {
    let LlvmType::Vector {
        count,
        scalable: false,
        element,
    } = ty
    else {
        return None;
    };
    let width = match &**element {
        LlvmType::Half | LlvmType::BFloat => 16,
        LlvmType::Float => 32,
        LlvmType::Double | LlvmType::Pointer { .. } => 64,
        LlvmType::Integer(bits @ (8 | 16 | 32 | 64)) => u64::from(*bits),
        _ => return None,
    };
    Some(width * count)
}

/// Such a vector of up to 16 bytes, or an fp128: SysV's SSE class, one XMM register.
fn sse_vector(ty: &LlvmType) -> bool {
    *ty == LlvmType::Fp128 || vector_bits_of(ty).is_some_and(|bits| bits <= 128)
}

/// The vector a mask `<N x i1>` passes and returns as: lanes that fill an XMM register, bytes at
/// least, as CC_X86_64_C promotes one; the bits above the lowest of each lane mean nothing. None for
/// any other type.
pub fn promoted_mask(ty: &LlvmType) -> Option<LlvmType> {
    let LlvmType::Vector {
        count: count @ (2 | 4 | 8 | 16 | 32 | 64),
        scalable: false,
        element,
    } = ty
    else {
        return None;
    };
    (**element == LlvmType::Integer(1)).then(|| LlvmType::Vector {
        count: *count,
        scalable: false,
        element: Box::new(LlvmType::Integer((128 / *count as u32).max(8))),
    })
}

/// The registers, `ymm` or `zmm`, of a vector of 32 or 64 bytes, as CC_X86_64_C passes and
/// RetCC_X86_64_C returns it. None for any other type.
fn wide_vector(ty: &LlvmType) -> Option<&'static str> {
    let bits = vector_bits_of(ty).filter(|&bits| bits > 128)?;
    Some(if bits > 256 { "zmm" } else { "ymm" })
}

/// What a vector passes and returns as in a function whose vector registers have `vector_bits` bits, as
/// LLVM's getVectorTypeBreakdownForCallingConv() and the x86 hooks around it have it: a vector that
/// fills a register itself; a shorter one the low lanes of an XMM register; one of a number of lanes
/// that is no power of two the low lanes of the next one that fills a register; a wider one its halves,
/// quarters and so on; and each lane as a scalar where there is a single one, other than a `half` or
/// `bfloat`, or where the vector of the next power of two fills no register, as that of `<3 x i8>` or,
/// without AVX, of `<3 x i64>`. A mask `<N x i1>` is `promoted_mask()`, or a scalar for each lane where
/// no register holds that or N is no power of two.
fn vector_members(ty: &LlvmType, vector_bits: u32) -> Result<Vec<LlvmType>, String> {
    let LlvmType::Vector {
        count,
        scalable: false,
        element,
    } = ty
    else {
        return Err(format!("Unsupported vector argument or result {ty}"));
    };
    let (count, element, vector_bits) = (*count, &**element, u64::from(vector_bits));
    let vector = |lanes: u64| LlvmType::Vector {
        count: lanes,
        scalable: false,
        element: Box::new(element.clone()),
    };
    let scalars = || vec![element.clone(); count as usize];
    if *element == LlvmType::Integer(1) {
        return Ok(match promoted_mask(ty) {
            Some(promoted) if vector_bits_of(&promoted) <= Some(vector_bits) => vec![promoted],
            _ => scalars(),
        });
    }
    let Some(size) = vector_bits_of(ty).filter(|&size| size != 0) else {
        return Err(format!("Unsupported vector argument or result {ty}"));
    };
    let half = matches!(element, LlvmType::Half | LlvmType::BFloat);
    if count == 1 && !half {
        return Ok(scalars());
    }
    let bits = size / count;
    if count.is_power_of_two() {
        if size < 128 {
            return Ok(vec![vector(128 / bits)]);
        }
        let parts = (size / vector_bits).max(1);
        return Ok(vec![vector(count / parts); parts as usize]);
    }
    let mut widened = count.next_power_of_two();
    if half {
        widened = widened.max(8); // Three of them take a register too.
    }
    Ok(if (128..=vector_bits).contains(&(bits * widened)) {
        vec![vector(widened)]
    } else {
        scalars()
    })
}

/// The scalars and vectors an argument or result passes as, each with a place of its own:
/// [`aggregate_members`], and of each vector among them the [`vector_members`].
/// `x86/boundary_values.rs` gives the values these types.
pub fn boundary_members(ty: &LlvmType, vector_bits: u32) -> Result<Vec<LlvmType>, String> {
    let mut result = Vec::new();
    for member in aggregate_members(ty)? {
        if matches!(member, LlvmType::Vector { .. }) {
            result.extend(vector_members(&member, vector_bits)?);
        } else {
            result.push(member);
        }
    }
    Ok(result)
}

/// The offsets and widths, 8, 4, 2 or 1, of the moves that cover `size` bytes once, the widest first,
/// as LLVM splits a store of an odd width.
fn piece_widths(size: u64) -> Vec<(u64, u64)> {
    let mut result = Vec::new();
    let mut offset = 0;
    for width in [8, 4, 2, 1] {
        while size - offset >= width {
            result.push((offset, width));
            offset += width;
        }
    }
    result
}

/// [`memory_pieces`] of a scalar or vector.
fn scalar_pieces(ty: &LlvmType) -> Result<Vec<(u64, LlvmType)>, String> {
    let (count, element) = match ty {
        LlvmType::Half | LlvmType::BFloat => return Ok(vec![(0, LlvmType::Integer(16))]),
        LlvmType::Integer(bits) => {
            let widths = piece_widths(u64::from(bits.div_ceil(8)));
            return Ok(widths
                .into_iter()
                .map(|(offset, width)| (offset, LlvmType::Integer(8 * width as u32)))
                .collect());
        }
        LlvmType::Vector {
            count: 1, element, ..
        } => return scalar_pieces(element),
        LlvmType::Vector { count, element, .. } if **element == LlvmType::Integer(1) => {
            return scalar_pieces(&LlvmType::Integer(*count as u32));
        }
        LlvmType::Vector { count, element, .. } => (*count, &**element),
        _ => return Ok(vec![(0, ty.clone())]),
    };
    let size = vector_bits_of(ty).unwrap_or(0) / 8;
    if size == 0 {
        return Err(format!("Unsupported vector in a result in memory: {ty}"));
    }
    let whole = size & !15;
    let mut pieces: Vec<(u64, LlvmType)> = (0..whole)
        .step_by(16)
        .map(|offset| {
            let vector = LlvmType::Vector {
                count: 16 * count / size,
                scalable: false,
                element: Box::new(element.clone()),
            };
            (offset, vector)
        })
        .collect();
    if size > whole && matches!(element, LlvmType::Pointer { .. }) {
        pieces.push((whole, element.clone())); // One pointer lane: no float stands for it.
    } else {
        pieces.extend(
            piece_widths(size - whole)
                .into_iter()
                .map(|(offset, width)| {
                    let piece = match width {
                        8 => LlvmType::Double,
                        4 => LlvmType::Float,
                        width => LlvmType::Integer(8 * width as u32),
                    };
                    (whole + offset, piece)
                }),
        );
    }
    Ok(pieces)
}

/// The offset and type of each store that writes a result returned in memory, as LLVM stores each
/// member with the bytes of its type and no more: an integer zero-extended to whole bytes, in pieces
/// where its width is no power of two, `half` as its bits, a vector 16 bytes at a time and the rest as
/// `double`, `float` and integers. An integer wider than 128 bits has the i64 parts
/// [`aggregate_members`] passes it in.
pub fn memory_pieces(
    ty: &LlvmType,
    layout: &crate::llvm_ir::DataLayout,
) -> Result<Vec<(u64, LlvmType)>, String> {
    if matches!(ty, LlvmType::Integer(bits) if *bits > 128) {
        return Ok((0..).step_by(8).zip(aggregate_members(ty)?).collect());
    }
    let mut result = Vec::new();
    for leaf in leaves(layout, ty)? {
        let pieces = scalar_pieces(&leaf.ty)?;
        result.extend(
            pieces
                .into_iter()
                .map(|(offset, piece)| (leaf.offset + offset, piece)),
        );
    }
    Ok(result)
}

/// Whether the register `name` is one of those that vectors pass in: what a variadic call counts in
/// AL.
pub fn is_vector_register(name: &str) -> bool {
    ["xmm", "ymm", "zmm"]
        .iter()
        .any(|prefix| name.starts_with(prefix))
}

/// The registers one member of a result may return in, best first.
fn return_candidates(ty: &LlvmType, convention: u16) -> Result<&'static [&'static str], String> {
    Ok(match ty {
        LlvmType::X86Fp80 => &["st0", "st1"],
        LlvmType::Float | LlvmType::Double if convention == FAST => {
            &["xmm0", "xmm1", "xmm2", "st0", "st1"]
        }
        LlvmType::Float | LlvmType::Double => &["xmm0", "xmm1", "st0", "st1"],
        LlvmType::Half | LlvmType::BFloat => &["xmm0", "xmm1", "xmm2"],
        ty if sse_vector(ty) => &["xmm0", "xmm1", "xmm2", "xmm3"],
        ty if wide_vector(ty) == Some("ymm") => &["ymm0", "ymm1", "ymm2", "ymm3"],
        ty if wide_vector(ty) == Some("zmm") => &["zmm0", "zmm1", "zmm2", "zmm3"],
        LlvmType::Integer(_) | LlvmType::Pointer { .. } => &GR_RETURNS,
        other => return Err(format!("Unsupported result type {other:?}")),
    })
}

/// The registers of RetCC_X86_64_C for the [`boundary_members`] of a result, or none when they do not
/// fit (the result then goes to memory). Each member takes the first register left for its type: RAX,
/// RDX and RCX for integers, XMM0 and XMM1 for float and double, then ST0 and ST1, XMM0 to XMM2 for half
/// and bfloat, and to XMM3 for a vector, or the YMM or ZMM register around one of them for one of 256 or
/// 512 bits. fastcc also returns a float or double in XMM2.
fn return_registers(
    ty: &LlvmType,
    vector_bits: u32,
    convention: u16,
) -> Result<Option<Vec<String>>, String> {
    if *ty == LlvmType::Void {
        return Ok(Some(Vec::new()));
    }
    let mut taken = Vec::new();
    for member in boundary_members(ty, vector_bits)? {
        let pair = matches!(member, LlvmType::Integer(bits) if bits > 64 && bits <= 128);
        for _ in 0..if pair { 2 } else { 1 } {
            if first_free(return_candidates(&member, convention)?, &mut taken).is_none() {
                return Ok(None);
            }
        }
    }
    // In the order the members took them.
    Ok(Some(taken))
}

/// Whether a result of `ty` finds no registers: LLVM returns it through a hidden pointer then.
pub fn returns_in_memory(ty: &LlvmType, vector_bits: u32, convention: u16) -> Result<bool, String> {
    Ok(return_registers(ty, vector_bits, convention)?.is_none())
}

/// The register of the static-chain pointer, the `nest` parameter.
const STATIC_CHAIN: &str = "r10";

impl CallingConvention {
    /// Whether an argument is the static-chain pointer in R10.
    pub fn passes_static_chain(&self) -> bool {
        self.argument_locations
            .iter()
            .any(|l| matches!(l, Location::Register(name) if name == STATIC_CHAIN))
    }
}

/// Register and stack locations used to pass arguments and return values, for integers,
/// pointers, floats and doubles and the structs, arrays and wide integers made of them
/// (Python's `decide_calling_conv`). The `nest` parameter carries the static-chain pointer in R10,
/// beside the ordinary integer argument registers.
#[allow(clippy::too_many_arguments)] // Python's parameters
pub fn decide_calling_conv_full(
    result: &LlvmType,
    parameters: &[LlvmType],
    vector_bits: u32,
    byval: &[Option<(i64, i64)>],
    returns_sret: bool,
    nest: Option<usize>,
    convention: u16,
    for_call: bool,
    variadic: bool,
) -> Result<CallingConvention, String> {
    let preserve_none = convention_rules(convention, for_call)? == PRESERVE_NONE;
    if preserve_none && variadic {
        return Err("Unsupported variadic preserve_none function".into());
    }
    let result = &*result.resolved();
    // A struct or array of scalars returns member by member, as LLVM's RetCC_X86_64_C does:
    // integers and pointers in RAX, RDX and RCX, float and double in XMM0 and XMM1. C's
    // `_Complex double` is one.
    let (mut return_values, return_pointer) =
        match return_registers(result, vector_bits, convention)? {
            Some(values) => (values, false),
            // Too many members for the registers: LLVM demotes the result to an sret argument in
            // front of the others, which the callee returns in RAX.
            None => (vec!["rax".to_string()], true),
        };
    if returns_sret && matches!(result, LlvmType::Void) {
        return_values.push("rax".to_string());
    }
    let (mut fp, mut stack) = (0usize, 0i64);
    let mut taken: Vec<String> = Vec::new();
    let mut locations = Vec::new();
    if return_pointer {
        let pointer = first_free(
            integer_registers(&LlvmType::Pointer { address_space: 0 }, preserve_none),
            &mut taken,
        )
        .expect("a register for the result pointer");
        locations.push(Location::Register(pointer));
    }
    let general =
        |locations: &mut Vec<Location>, taken: &mut Vec<String>, stack: &mut i64, ty: &LlvmType| {
            match first_free(integer_registers(ty, preserve_none), taken) {
                Some(register) => locations.push(Location::Register(register)),
                None => {
                    locations.push(Location::Stack(*stack));
                    *stack += 8;
                }
            }
        };
    for (index, parameter) in parameters.iter().enumerate() {
        if nest == Some(index) {
            if matches!(byval.get(index), Some(Some(_)))
                || !matches!(parameter, LlvmType::Pointer { .. })
            {
                return Err("The nest parameter must be a pointer without byval".into());
            }
            taken.push(STATIC_CHAIN.to_string());
            locations.push(Location::Register(STATIC_CHAIN.to_string()));
            continue;
        }
        if let Some(Some((size, align))) = byval.get(index) {
            stack = (stack + align - 1) / align * align;
            locations.push(Location::Block {
                offset: stack,
                size: *size,
                align: *align,
            });
            // The next argument's 8-byte slot comes after it.
            stack = (stack + size + 7) & -8;
            continue;
        }
        for member in boundary_members(parameter, vector_bits)? {
            match member {
                LlvmType::Half | LlvmType::BFloat | LlvmType::Float | LlvmType::Double => {
                    if fp < 8 {
                        locations.push(Location::Register(format!("xmm{fp}")));
                        fp += 1;
                    } else {
                        locations.push(Location::Stack(stack));
                        stack += 8;
                    }
                }
                LlvmType::X86Fp80 => {
                    stack = (stack + 15) & -16;
                    locations.push(Location::Block {
                        offset: stack,
                        size: 16,
                        align: 16,
                    });
                    stack += 16;
                }
                LlvmType::Integer(128) if preserve_none => {
                    // Each word takes a register of its own, as the i64 rule of
                    // CC_X86_64_Preserve_None comes first. Words that find none fall through to
                    // CC_X86_64_I128, which puts both in a 16-byte block on the stack.
                    let low = first_free(&PRESERVE_NONE_GR_PARAMETERS, &mut taken);
                    let high = first_free(&PRESERVE_NONE_GR_PARAMETERS, &mut taken);
                    match (low, high) {
                        (Some(_), None) => {
                            // The low word in RAX, the high one on the stack: llc 23 crashes on
                            // it, so there is no ABI to match.
                            return Err("Unsupported preserve_none i128 argument split between RAX and the stack".into());
                        }
                        (None, _) => {
                            stack = (stack + 15) & -16;
                            locations.push(Location::Stack(stack));
                            locations.push(Location::Stack(stack + 8));
                            stack += 16;
                        }
                        (Some(low), Some(high)) => {
                            locations.push(Location::Register(low));
                            locations.push(Location::Register(high));
                        }
                    }
                }
                LlvmType::Integer(128) => {
                    // The pair is wholly in registers or wholly on a 16-byte-aligned stack slot.
                    let free: Vec<&str> = GR_PARAMETERS
                        .iter()
                        .copied()
                        .filter(|r| !taken.iter().any(|t| t == r))
                        .collect();
                    if free.len() >= 2 {
                        for register in &free[..2] {
                            taken.push(register.to_string());
                            locations.push(Location::Register(register.to_string()));
                        }
                    } else {
                        stack = (stack + 15) & -16;
                        locations.push(Location::Stack(stack));
                        locations.push(Location::Stack(stack + 8));
                        stack += 16;
                    }
                }
                LlvmType::Integer(bits) if bits > 64 && bits < 128 => {
                    // Nonstandard widths legalize as independent i64 pieces.
                    for _ in 0..2 {
                        general(
                            &mut locations,
                            &mut taken,
                            &mut stack,
                            &LlvmType::Integer(64),
                        );
                    }
                }
                ref ty @ (LlvmType::Integer(_) | LlvmType::Pointer { .. }) => {
                    general(&mut locations, &mut taken, &mut stack, ty)
                }
                ref vector @ (LlvmType::Vector { .. } | LlvmType::Fp128)
                    if sse_vector(vector) || wide_vector(vector).is_some() =>
                {
                    let wide = wide_vector(vector);
                    if wide.is_some() && variadic {
                        return Err("Unsupported vector argument of 32 bytes or more of a variadic function: LLVM passes it on the stack, in an area aligned to its size".into());
                    }
                    if fp >= 8 {
                        if wide.is_some() {
                            return Err("Unsupported vector argument of 32 bytes or more on the stack: it needs an area aligned to its size".into());
                        }
                        // A 16-byte slot of its own alignment.
                        stack = (stack + 15) & -16;
                        locations.push(Location::Block {
                            offset: stack,
                            size: 16,
                            align: 16,
                        });
                        stack += 16;
                        continue;
                    }
                    locations.push(Location::Register(format!("{}{fp}", wide.unwrap_or("xmm"))));
                    fp += 1;
                }
                other => return Err(format!("Unsupported argument type {other:?}")),
            }
        }
    }
    Ok(CallingConvention {
        argument_locations: locations,
        return_values,
        return_pointer,
        preserve_none,
    })
}

#[derive(Clone, Debug)]
pub struct CallPlan {
    pub convention: CallingConvention,
    pub materialized: bool,
}

#[derive(Clone, Debug, Default)]
pub struct AbiPlan {
    pub function: Option<CallingConvention>,
    /// Why the function has no planned convention.
    pub unplanned: String,
    /// The declared result and parameter types, whether it is variadic, and whether an
    /// attribute that changes placement (`byval`, `sret`, ...) is on a parameter or the result.
    pub signature: Option<(LlvmType, Vec<LlvmType>, bool, bool)>,
    /// The function's LLVM calling convention number.
    pub calling_convention: u16,
    pub entry_extensions: Vec<Option<Extension>>,
    pub return_extension: Option<Extension>,
    pub calls: Vec<(OperationId, CallPlan)>,
    /// What every call and invoke with such an argument has to extend, by argument; `calls` has
    /// only those whose registers are planned here.
    pub argument_extensions: Vec<(OperationId, Vec<Option<Extension>>)>,
    /// What the result of a call or invoke promises.
    pub result_extensions: HashMap<OperationId, Extension>,
    /// Whether materialization ran; individual boundaries may remain generic.
    pub materialized: bool,
    pub entry_materialized: bool,
    pub returns_materialized: bool,
}

/// The boundaries with these attributes use the full ABI classifier, even with scalar LLVM types;
/// `nest` uses it to add the fixed R10 argument beside the ordinary ones.
const UNSUPPORTED_ATTRIBUTES: [&str; 10] = [
    "byval",
    "byref",
    "sret",
    "nest",
    "swifterror",
    "swiftself",
    "swiftasync",
    "inalloca",
    "preallocated",
    "returned",
];

/// The name and whether it is a string attribute, of each attribute.
type Names = Vec<(String, bool)>;

fn supported_attributes(attributes: &Names) -> bool {
    !attributes
        .iter()
        .any(|(name, string)| !string && UNSUPPORTED_ATTRIBUTES.contains(&name.as_str()))
}

fn llvm_names(attributes: &[crate::llvm_ir::Attribute]) -> Names {
    attributes
        .iter()
        .map(|a| match a {
            crate::llvm_ir::Attribute::String { name, .. } => (name.to_text(), true),
            other => (
                other.kind().map(|k| k.to_string()).unwrap_or_default(),
                false,
            ),
        })
        .collect()
}

/// The names of a call's attributes.
pub(super) fn data_names(attributes: &[DataValue]) -> Names {
    attributes
        .iter()
        .filter_map(|attribute| {
            let DataValue::Constructor(_, fields) = attribute else {
                return None;
            };
            let field = |name: &str| fields.iter().find(|(k, _)| k == name).map(|(_, v)| v);
            let Some(DataValue::String(name)) = field("name") else {
                return None;
            };
            let string = field("is_string") == Some(&DataValue::Bool(true));
            Some((name.to_text(), string))
        })
        .collect()
}

/// What `signext`/`zeroext` promise of an integer: the extension to 32 bits, none for wider ones.
fn extension(ty: &LlvmType, attributes: &Names) -> Result<Option<Extension>, String> {
    let LlvmType::Integer(bits) = ty else {
        return Ok(None);
    };
    let has = |wanted: &str| {
        attributes
            .iter()
            .any(|(name, string)| !string && name == wanted)
    };
    let (sign, zero) = (has("signext"), has("zeroext"));
    if sign && zero {
        return Err("ABI value cannot be both signext and zeroext".into());
    }
    // LLVM's x86-64 signext/zeroext parameter and result contract reaches 32 bits.
    let extent = if *bits < 32 { Some(32) } else { None };
    Ok(match (sign || zero, extent) {
        (true, Some(extent_bits)) => Some(Extension {
            kind: if sign {
                crate::mir::ExtensionKind::Sign
            } else {
                crate::mir::ExtensionKind::Zero
            },
            source_bits: *bits,
            extent_bits,
        }),
        _ => None,
    })
}

/// What a `signext`/`zeroext` result promises, after LLVM's x86 getTypeForExtReturn: outside
/// Darwin, the ABI does not extend `i8` and `i16` results at all, and an `i1` only to 8 bits;
/// Darwin extends `i8` and `i16` to 32 bits for code relying on clang's old behaviour.
fn return_extension(
    ty: &LlvmType,
    attributes: &Names,
    darwin: bool,
) -> Result<Option<Extension>, String> {
    let Some(extension) = extension(ty, attributes)? else {
        return Ok(None);
    };
    if extension.source_bits == 1 {
        return Ok(Some(Extension {
            kind: extension.kind,
            source_bits: 1,
            extent_bits: 8,
        }));
    }
    if matches!(extension.source_bits, 8 | 16) && !darwin {
        return Ok(None);
    }
    Ok(Some(extension))
}

fn is_darwin(triple: &str) -> bool {
    triple.to_lowercase().split('-').skip(1).any(|c| {
        [
            "darwin",
            "macos",
            "ios",
            "tvos",
            "watchos",
            "xros",
            "driverkit",
        ]
        .iter()
        .any(|p| c.starts_with(p))
    })
}

const WIDE: &str = "plan_x86_abi";

/// Raise if a wide integer computation is left for `before`, a pass that has to run after
/// `lower_wide_integers`.
pub fn check_wide_integers_lowered(
    context: &Context,
    function: &crate::mir::MIFunction,
    before: &str,
) {
    use GenericOp::*;
    for &block in function.blocks(context) {
        for &operation in context.block(block).operations() {
            let opcode = context.opcode(operation);
            if [
                Call,
                BuiltinCall,
                InlineAsmCall,
                Invoke,
                Return,
                InsertValue,
                ExtractValue,
                JoinIntegers,
                ExtractInteger,
                Arbitrary,
            ]
            .iter()
            .any(|o| o.id() == opcode)
            {
                continue;
            }
            let values = context
                .operation(operation)
                .results()
                .iter()
                .copied()
                .chain(matchers::data_inputs(context, operation));
            for value in values {
                if let Type::Llvm(text) = &context.value(value).ty
                    && let LlvmType::Integer(bits) = LlvmType::from_mir_text(text)
                    && bits > 64
                {
                    panic!(
                        "@{}: {} on a wide integer reached {before}; lower_wide_integers has to run first",
                        function.name.escaped(),
                        context.op_name(context.opcode(operation)).name
                    );
                }
            }
        }
    }
    let _ = WIDE;
}

/// The declaration of `name` in the module's data.
fn declared<'a>(module: &'a Module, name: &[u8]) -> Option<&'a crate::llvm_ir::Function> {
    let data = module.data.as_ref()?;
    let value = data.named_global(name)?;
    match data.value(value).ok()?.kind {
        crate::llvm_ir::ValueKind::Function(id) => data.function(id).ok(),
        _ => None,
    }
}

/// The declared result type and the calling convention of the function `name`, if the module's data
/// has its declaration.
pub(super) fn declared_result(module: &Module, name: &[u8]) -> Option<(LlvmType, u16)> {
    let source = declared(module, name)?;
    let data = module.data.as_ref()?;
    let result = LlvmType::from_llvm_identified(Some(data))(data.ty(source.return_type))
        .unwrap_or(LlvmType::Other(String::new()));
    Some((result, source.calling_convention.number()))
}

/// The scalar signature the block arguments of a function stand for, for one whose module data
/// holds no declaration (Python `_synthetic_source`): the types of the entry block's arguments
/// and of the exit's first, with the extensions their registers promise as attributes.
fn synthetic_signature(
    context: &Context,
    function: &crate::mir::MIFunction,
) -> (LlvmType, Vec<LlvmType>, bool, u16, Vec<Names>, Names) {
    let carried = |ty: &Type| matches!(ty.unconstrained(), Type::Llvm(_) | Type::Scalar { .. });
    let logical = |ty: &Type| match ty.unconstrained() {
        Type::Llvm(text) => LlvmType::from_mir_text(text),
        Type::Scalar {
            source: None, bits, ..
        } => LlvmType::Integer(*bits),
        Type::Scalar {
            source: Some(source),
            ..
        } => LlvmType::from_mir_text(source),
        _ => LlvmType::Other(String::new()),
    };
    let mut parameters = Vec::new();
    let mut names = Vec::new();
    if let Some(entry) = function.entry(context) {
        for &argument in context.block(entry).arguments() {
            let ty = &context.value(argument).ty;
            if *ty == Type::State {
                continue;
            }
            if !carried(ty) {
                break;
            }
            parameters.push(logical(ty));
            names.push(match ty {
                Type::Fixed(_, constraint) => match constraint.extension {
                    Some(extension) => vec![(format!("{}ext", extension.kind.text()), false)],
                    None => Vec::new(),
                },
                _ => Vec::new(),
            });
        }
    }
    let mut result = LlvmType::Void;
    if let Some(exit) = function.exit(context) {
        for &argument in context.block(exit).arguments() {
            let ty = &context.value(argument).ty;
            if *ty == Type::State {
                continue;
            }
            if carried(ty) {
                result = logical(ty);
            }
            break;
        }
    }
    (result, parameters, false, 0, names, Vec::new())
}

/// Classify boundaries before value types lose their source ABI identity, from the signature of
/// the function's declaration.
pub fn plan_x86_abi(module: &mut Module, index: usize) -> Result<(), String> {
    check_wide_integers_lowered(
        &module.contexts[index],
        &module.functions[index],
        "plan_x86_abi",
    );
    let name = module.functions[index].name.clone();
    let darwin = is_darwin(&module.target.triple);
    let (result_type, parameter_types, variadic, convention_number, argument_names, return_names) =
        if let Some(source) = declared(module, &name) {
            let data = module.data.as_ref().unwrap();
            let parameter_types: Vec<LlvmType> = source
                .arguments()
                .iter()
                .map(|&a| {
                    LlvmType::from_llvm_identified(Some(data))(data.value_type(a).unwrap())
                        .unwrap_or(LlvmType::Other(String::new()))
                })
                .collect();
            let argument_names: Vec<Names> = (0..source.arguments().len())
                .map(|i| llvm_names(source.argument_attributes(i).unwrap_or(&[])))
                .collect();
            (
                LlvmType::from_llvm_identified(Some(data))(data.ty(source.return_type))
                    .unwrap_or(LlvmType::Other(String::new())),
                parameter_types,
                source.variadic,
                source.calling_convention.number(),
                argument_names,
                llvm_names(source.return_attributes()),
            )
        } else {
            synthetic_signature(&module.contexts[index], &module.functions[index])
        };
    let convention = (supported_convention(convention_number, false)
        && !variadic
        && argument_names.iter().all(supported_attributes)
        && supported_attributes(&return_names)
        && parameter_types.iter().all(scalar_type)
        && scalar_type(&result_type))
    .then(|| decide_calling_conv(&result_type, &parameter_types, convention_number));
    let reason = if !supported_convention(convention_number, false) {
        "calling convention".to_string()
    } else if variadic {
        "variadic".to_string()
    } else if !argument_names.iter().all(supported_attributes)
        || !supported_attributes(&return_names)
    {
        "attributes".to_string()
    } else if let Some(bad) = parameter_types
        .iter()
        .chain(std::iter::once(&result_type))
        .find(|t| !scalar_type(t))
    {
        format!(
            "type {}",
            match bad {
                LlvmType::Integer(bits) => format!("i{bits}"),
                LlvmType::Vector { .. } => "vector".to_string(),
                LlvmType::X86Fp80 => "fp80".to_string(),
                other => format!("{other:?}").chars().take(12).collect(),
            }
        )
    } else {
        String::new()
    };
    let placement_attributes =
        !argument_names.iter().all(supported_attributes) || !supported_attributes(&return_names);
    let mut plan = AbiPlan {
        signature: Some((
            result_type.clone(),
            parameter_types.clone(),
            variadic,
            placement_attributes,
        )),
        unplanned: reason,
        calling_convention: convention_number,
        function: convention,
        entry_extensions: parameter_types
            .iter()
            .zip(&argument_names)
            .map(|(ty, names)| extension(ty, names))
            .collect::<Result<_, _>>()?,
        return_extension: return_extension(&result_type, &return_names, darwin)?,
        ..AbiPlan::default()
    };
    let function = &module.functions[index];
    for &block in function.blocks(&module.contexts[index]) {
        for &operation in module.contexts[index].block(block).operations() {
            let opcode = module.contexts[index].opcode(operation);
            if opcode != GenericOp::Call.id() && opcode != GenericOp::Invoke.id() {
                continue;
            }
            let context = &module.contexts[index];
            let Some(view) = matchers::call_view(context, operation) else {
                continue;
            };
            let Type::Llvm(text) = view.function_type else {
                continue;
            };
            let LlvmType::Function {
                result, variadic, ..
            } = LlvmType::from_mir_text(text)
            else {
                continue;
            };
            let arguments: Vec<ValueId> = matchers::call_arguments(context, operation);
            let callee = matchers::called_function(context, operation).cloned();
            let callee_function = callee.as_deref().and_then(|n| declared(module, n));
            let mut argument_attribute_names: Vec<Names> = Vec::new();
            for index in 0..arguments.len() {
                let mut names = view
                    .argument_attributes
                    .get(index)
                    .map_or(Vec::new(), |a| data_names(a));
                if let Some(f) = callee_function {
                    names.extend(llvm_names(f.argument_attributes(index).unwrap_or(&[])));
                }
                argument_attribute_names.push(names);
            }
            let mut return_attribute_names = data_names(view.return_attributes);
            if let Some(f) = callee_function {
                return_attribute_names.extend(llvm_names(f.return_attributes()));
            }
            let argument_types: Vec<LlvmType> = arguments
                .iter()
                .map(|&a| matchers::value_type(context, a))
                .collect();
            let extensions: Vec<Option<Extension>> = argument_types
                .iter()
                .zip(&argument_attribute_names)
                .map(|(ty, names)| extension(ty, names))
                .collect::<Result<_, _>>()?;
            if extensions.iter().any(Option::is_some) {
                plan.argument_extensions.push((operation, extensions));
            }
            if let Some(extension) = return_extension(&result, &return_attribute_names, darwin)? {
                plan.result_extensions.insert(operation, extension);
            }
            if opcode != GenericOp::Call.id()
                || !view.bundles.is_empty()
                || view.forwards_variadic_arguments
                || variadic
                || !supported_attributes(&return_attribute_names)
                || argument_attribute_names
                    .iter()
                    .any(|n| !supported_attributes(n))
                || view.tail_kind == TailCallKind::Musttail
                || !supported_convention(view.calling_convention as u16, true)
                || !scalar_type(&result)
                || !argument_types.iter().all(scalar_type)
            {
                continue;
            }
            plan.calls.push((
                operation,
                CallPlan {
                    convention: decide_calling_conv(
                        &result,
                        &argument_types,
                        view.calling_convention as u16,
                    ),
                    materialized: false,
                },
            ));
        }
    }
    module.functions[index].abi_plan = Some(plan);
    Ok(())
}

fn constrain_result(
    context: &mut Context,
    value: ValueId,
    register: &str,
    extension: Option<Extension>,
) {
    let mut ty = context.value(value).ty.unconstrained().clone();
    if let Type::Scalar { extension, .. } = &mut ty {
        // The constraint declares it.
        *extension = None;
    }
    context.set_value_type(
        value,
        Type::Fixed(
            Box::new(ty),
            Constraint {
                register: register.to_string(),
                extension,
            },
        ),
    );
}

fn entry_registers(
    context: &mut Context,
    function: &crate::mir::MIFunction,
    plan: &AbiPlan,
) -> bool {
    let Some(convention) = &plan.function else {
        return false;
    };
    let entry = function.entry(context).expect("an entry block");
    let arguments = context.block(entry).arguments().to_vec();
    if convention.argument_locations.len() != arguments.len() - 1
        || convention
            .argument_locations
            .iter()
            .any(|l| !matches!(l, Location::Register(_)))
    {
        return false;
    }
    for ((&argument, location), extension) in arguments[1..]
        .iter()
        .zip(&convention.argument_locations)
        .zip(&plan.entry_extensions)
    {
        let Location::Register(register) = location else {
            unreachable!()
        };
        constrain_result(context, argument, register, *extension);
    }
    true
}

fn returns(context: &mut Context, function: &crate::mir::MIFunction, plan: &AbiPlan) -> bool {
    let Some(convention) = &plan.function else {
        return false;
    };
    if convention.return_values.is_empty() {
        return true;
    }
    if convention.return_values.len() != 1 {
        return false;
    }
    let Some(exit) = function.exit(context) else {
        return false;
    };
    if context.block(exit).arguments().len() != 2 {
        return false;
    }
    let register = &convention.return_values[0];
    let edges = context.block(exit).incoming().to_vec();
    for edge in edges {
        let source = context.edge(edge).source;
        let terminator = context.block(source).terminator();
        if context.edge(edge).operands().len() != 2
            || terminator.is_none_or(|t| context.opcode(t) != GenericOp::Return.id())
        {
            return false;
        }
    }
    let exit_value = context.block(exit).arguments()[1];
    constrain_result(context, exit_value, register, None);
    true
}

/// Extend what calls and invokes send, as their attributes ask.
fn extend_arguments(context: &mut Context, scope: &Construction<'_>, plan: &AbiPlan) {
    for (call, extensions) in &plan.argument_extensions {
        let block = context.operation(*call).block.expect("a placed call");
        for (index, extension) in extensions.iter().enumerate() {
            let Some(e) = extension else { continue };
            let operand = context.operation(*call).operands()[index + 1];
            let value = matchers::operand_value(context, operand);
            let extended = extend_before(context, scope, block, value, e.kind, e.extent_bits);
            context.set_operand(operand, Some(extended));
        }
    }
}

/// Give the results of calls and invokes the extension they arrive with.
fn declare_results(context: &mut Context, plan: &AbiPlan) {
    for (&call, &promised) in &plan.result_extensions {
        let result = context.operation(call).results()[0];
        let mut ty = context.value(result).ty.clone();
        let Type::Scalar { extension, .. } = &mut ty else {
            unreachable!("a narrow integer is a legalized scalar");
        };
        *extension = Some(promised);
        context.set_value_type(result, ty);
    }
}

/// Extend what the function returns, as its attributes ask. Nothing may come between a `musttail`
/// call and its return; the callee has the same contract.
fn extend_result(
    context: &mut Context,
    scope: &Construction<'_>,
    function: &crate::mir::MIFunction,
    plan: &AbiPlan,
) {
    let Some(extension) = plan.return_extension else {
        return;
    };
    let exit = function.exit(context).expect("an exit block");
    if let &[_, result] = context.block(exit).arguments() {
        // A narrow integer comes back in RAX whatever the arguments are. The register marks the
        // boundary, which takes the extended carrier.
        constrain_result(context, result, "rax", None);
    }
    for edge in context.block(exit).incoming().to_vec() {
        let source = context.edge(edge).source;
        let terminator = context.block(source).terminator();
        if terminator.is_none_or(|t| context.opcode(t) != GenericOp::Return.id()) {
            continue;
        }
        let operand = context.edge(edge).operands()[1];
        let value = matchers::operand_value(context, operand);
        if matchers::defining_op(context, value).is_some_and(|owner| {
            matchers::call_record(context, owner).is_some_and(|call| {
                context.opcode(owner) == GenericOp::Call.id()
                    && call.tail_kind == TailCallKind::Musttail
            })
        }) {
            continue;
        }
        let (kind, width) = (extension.kind, extension.extent_bits);
        let extended = extend_before(context, scope, source, value, kind, width);
        context.set_operand(operand, Some(extended));
    }
}

/// Assign register constraints and insert required outgoing extensions.
pub fn materialize_x86_abi(module: &mut Module, index: usize) -> Result<(), String> {
    let Some(mut plan) = module.functions[index].abi_plan.take() else {
        return Err("ABI locations must be planned before materialization".into());
    };
    if plan.materialized {
        module.functions[index].abi_plan = Some(plan);
        return Ok(());
    }
    let function = &module.functions[index];
    let layout = crate::isel::rewrite::module_layout(&module.target, module.data.as_ref());
    let scope = Construction::new(function, module.data.as_ref(), &layout);
    let context = &mut module.contexts[index];
    if plan.function.is_some() {
        plan.entry_materialized = entry_registers(context, function, &plan);
    }
    extend_arguments(context, &scope, &plan);
    declare_results(context, &plan);
    extend_result(context, &scope, function, &plan);
    for (call, call_plan) in &mut plan.calls {
        if call_plan.materialized {
            continue;
        }
        let call = *call;
        let arguments = matchers::call_arguments(context, call).len();
        let convention = call_plan.convention.clone();
        if convention.return_values.len() > 1
            || convention
                .argument_locations
                .iter()
                .any(|l| !matches!(l, Location::Register(_)))
            || context.operation(call).operands().len() < 1 + arguments
        {
            continue;
        }
        {
            let properties = context
                .properties_mut::<crate::mir::OperationProperties>(call)
                .expect("MIR properties");
            if properties.operand_constraints.is_empty() {
                let count = context.operation(call).operands().len();
                context
                    .properties_mut::<crate::mir::OperationProperties>(call)
                    .unwrap()
                    .operand_constraints = crate::mir::OperandConstraints::Unconstrained(count);
            }
        }
        for (position, location) in convention.argument_locations.iter().enumerate() {
            let Location::Register(register) = location else {
                unreachable!()
            };
            context
                .properties_mut::<crate::mir::OperationProperties>(call)
                .unwrap()
                .operand_constraints[position + 1] = Some(Type::Register(fixed_register(register)));
        }
        if let Some(register) = convention.return_values.first() {
            let result = context.operation(call).results()[0];
            let extension = plan.result_extensions.get(&call).copied();
            constrain_result(context, result, register, extension);
        }
        call_plan.materialized = true;
    }
    if plan.function.is_some() {
        plan.returns_materialized = returns(context, function, &plan);
    }
    plan.materialized = true;
    module.functions[index].abi_plan = Some(plan);
    Ok(())
}

/// The machine register constraint for an ABI register named as the text writes it (`rdi`).
fn fixed_register(name: &str) -> crate::mir::FixedRegister {
    let register = crate::x86::registers::Register::by_text_name(name)
        .unwrap_or_else(|| panic!("the ABI names an unknown register '{name}'"));
    crate::mir::FixedRegister {
        register,
        subregister: None,
        early_clobber: false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn convention(
        result: &str,
        parameters: &[&str],
        vector_bits: u32,
        for_call: bool,
    ) -> Result<CallingConvention, String> {
        let parameters: Vec<LlvmType> = parameters
            .iter()
            .map(|text| LlvmType::from_mir_text(text))
            .collect();
        let byval = vec![None; parameters.len()];
        decide_calling_conv_full(
            &LlvmType::from_mir_text(result),
            &parameters,
            vector_bits,
            &byval,
            false,
            None,
            C,
            for_call,
            false,
        )
    }

    /// Python's `test_wide_vectors_and_masks_pass_in_zmm_registers`: one ZMM register each, a mask in
    /// the vector of its promoted lanes, `<8 x i1>` as `<8 x i16>`.
    #[test]
    fn wide_vectors_and_masks_pass_in_zmm_registers() {
        let parameters = ["<8 x i1>", "<8 x i64>", "<4 x i64>", "<64 x i1>"];
        let convention = convention("<8 x i64>", &parameters, 512, false).unwrap();
        let expected = ["xmm0", "zmm1", "ymm2", "zmm3"];
        assert_eq!(
            convention.argument_locations,
            expected.map(|name| Location::Register(name.into()))
        );
        assert_eq!(convention.return_values, ["zmm0"]);
    }

    /// Python's `test_result_members_take_the_first_free_register`: as llc 23.1 returns them.
    #[test]
    fn result_members_take_the_first_free_register() {
        let returned = |members: &str, convention: u16| {
            let result = LlvmType::from_mir_text(&format!("{{ {members} }}"));
            let found = decide_calling_conv_full(
                &result,
                &[],
                128,
                &[],
                false,
                None,
                convention,
                false,
                false,
            )
            .unwrap();
            if found.return_pointer {
                "memory".to_string()
            } else {
                found.return_values.join(" ")
            }
        };
        let vector = "<2 x double>";
        for (members, c, fast) in [
            (vec!["double"; 3], "xmm0 xmm1 st0", "xmm0 xmm1 xmm2"),
            (vec!["float"; 4], "xmm0 xmm1 st0 st1", "xmm0 xmm1 xmm2 st0"),
            (vec!["double"; 5], "memory", "xmm0 xmm1 xmm2 st0 st1"),
            (vec!["half"; 3], "xmm0 xmm1 xmm2", "xmm0 xmm1 xmm2"),
            (vec!["bfloat"; 4], "memory", "memory"),
            (
                vec![vector; 4],
                "xmm0 xmm1 xmm2 xmm3",
                "xmm0 xmm1 xmm2 xmm3",
            ),
            (vec![vector; 5], "memory", "memory"),
            (
                vec!["double", vector, "double"],
                "xmm0 xmm1 st0",
                "xmm0 xmm1 xmm2",
            ),
            (
                vec!["double", "double", "half"],
                "xmm0 xmm1 xmm2",
                "xmm0 xmm1 xmm2",
            ),
            (
                vec!["x86_fp80", "double", "double", "double"],
                "st0 xmm0 xmm1 st1",
                "st0 xmm0 xmm1 xmm2",
            ),
            (
                vec!["i64", "double", "i64", "i64"],
                "rax xmm0 rdx rcx",
                "rax xmm0 rdx rcx",
            ),
        ] {
            let members = members.join(", ");
            assert_eq!(returned(&members, C), c, "{members}");
            assert_eq!(returned(&members, FAST), fast, "fastcc {members}");
        }
    }

    /// Python's `test_variadic_functions_refuse_wide_vectors`.
    #[test]
    fn variadic_functions_refuse_wide_vectors() {
        let decide = |parameter: &str, variadic| {
            decide_calling_conv_full(
                &LlvmType::Void,
                &[LlvmType::from_mir_text(parameter)],
                256,
                &[None],
                false,
                None,
                C,
                true,
                variadic,
            )
        };
        let error = decide("<4 x i64>", true).unwrap_err();
        assert!(error.contains("variadic function"), "{error}");
        decide("<4 x i64>", false).unwrap();
        decide("<2 x i64>", true).unwrap();
    }

    fn short(ty: &LlvmType) -> String {
        match ty {
            LlvmType::Vector { count, element, .. } => format!("{count}x{element}"),
            other => other.to_string(),
        }
    }

    /// Python's `test_vectors_pass_as_llc_takes_them_apart`: as llc 23.1 -mcpu=x86-64, x86-64-v3 and
    /// x86-64-v4 pass and return each, alone and as the member of a struct.
    #[test]
    fn vectors_pass_as_llc_takes_them_apart() {
        let times = |scalar: &str, count: usize| vec![scalar; count].join(" ");
        let same = |text: &str| [text.to_string(), text.to_string(), text.to_string()];
        for (ty, expected) in [
            ("<1 x i64>", same("i64")),
            ("<1 x ptr>", same("ptr")),
            ("<2 x float>", same("4xfloat")),
            ("<3 x float>", same("4xfloat")),
            ("<2 x i8>", same("16xi8")),
            ("<3 x i8>", same("i8 i8 i8")),
            ("<3 x i16>", same("i16 i16 i16")),
            ("<6 x i16>", same("8xi16")),
            ("<1 x half>", same("8xhalf")),
            ("<3 x half>", same("8xhalf")),
            (
                "<3 x i64>",
                [times("i64", 3), "4xi64".into(), "4xi64".into()],
            ),
            (
                "<8 x float>",
                [times("4xfloat", 2), "8xfloat".into(), "8xfloat".into()],
            ),
            (
                "<12 x float>",
                [times("float", 12), times("float", 12), "16xfloat".into()],
            ),
            (
                "<16 x float>",
                [times("4xfloat", 4), times("8xfloat", 2), "16xfloat".into()],
            ),
            (
                "<32 x float>",
                [
                    times("4xfloat", 8),
                    times("8xfloat", 4),
                    times("16xfloat", 2),
                ],
            ),
            ("<1 x i1>", same("i1")),
            ("<3 x i1>", same("i1 i1 i1")),
            ("<4 x i1>", same("4xi32")),
            (
                "<32 x i1>",
                [times("i1", 32), "32xi8".into(), "32xi8".into()],
            ),
        ] {
            for (bits, expected) in [128, 256, 512].into_iter().zip(expected) {
                for whole in [ty.to_string(), format!("{{ {ty} }}")] {
                    let members = boundary_members(&LlvmType::from_mir_text(&whole), bits).unwrap();
                    let members: Vec<String> = members.iter().map(short).collect();
                    assert_eq!(members.join(" "), expected, "{whole} at {bits}");
                }
            }
        }
    }

    /// Python's `test_vectors_of_odd_lanes_are_refused`.
    #[test]
    fn vectors_of_odd_lanes_are_refused() {
        let error = boundary_members(&LlvmType::from_mir_text("<4 x i7>"), 128).unwrap_err();
        assert!(error.contains("Unsupported vector"), "{error}");
    }

    /// Python's `test_results_in_memory_have_the_bytes_of_their_members`.
    #[test]
    fn results_in_memory_have_the_bytes_of_their_members() {
        let ty = LlvmType::from_mir_text(
            "{ half, i24, i1, i96, <2 x float>, <7 x float>, <3 x i8>, <4 x i1>, <3 x ptr> }",
        );
        let layout =
            crate::llvm_parse::parse_data_layout("e-m:e-i64:64-i128:128-f80:128-n8:16:32:64-S128")
                .unwrap();
        let pieces = memory_pieces(&ty, &layout).unwrap();
        let pieces: Vec<(u64, String)> = pieces.iter().map(|(at, p)| (*at, short(p))).collect();
        let expected = [
            (0, "i16"),
            (4, "i16"),
            (6, "i8"),
            (8, "i8"),
            (16, "i64"),
            (24, "i32"),
            (32, "double"),
            (64, "4xfloat"),
            (80, "double"),
            (88, "float"),
            (96, "i16"),
            (98, "i8"),
            (100, "i8"),
            (128, "2xptr"),
            (144, "ptr"),
        ];
        assert_eq!(pieces, expected.map(|(at, piece)| (at, piece.to_string())));
    }

    /// Python's `test_nested_aggregates_pass_as_their_scalars`.
    #[test]
    fn nested_aggregates_pass_as_their_scalars() {
        let members = |text: &str| aggregate_members(&LlvmType::from_mir_text(text));
        let scalars = |texts: &[&str]| texts.iter().map(|t| LlvmType::from_mir_text(t)).collect();
        assert_eq!(
            members("{ i64, [2 x { float, ptr }], i64 }"),
            Ok(scalars(&["i64", "float", "ptr", "float", "ptr", "i64"]))
        );
        assert_eq!(members("{ {}, i64 }"), Ok(scalars(&["i64"])));
        assert_eq!(
            members("{ float, i128 }"),
            Ok(scalars(&["float", "i64", "i64"]))
        );
        let error = members("{ { i192 }, i64 }").unwrap_err();
        assert!(error.contains("aggregate"), "{error}");
        let ty = LlvmType::from_mir_text("{ i64, [2 x { float, ptr }], i64 }");
        assert_eq!(member_parts(&ty, &[1, 1]), Some(3..5));
        assert_eq!(member_parts(&ty, &[1, 0, 1]), Some(2..3));
        assert_eq!(member_parts(&ty, &[2]), Some(5..6));
    }

    /// Python's `test_unsupported_wide_vector_boundaries_are_rejected`.
    #[test]
    fn unsupported_wide_vector_boundaries_are_rejected() {
        for (parameters, vector_bits, message) in [
            (vec!["<4 x i64>"; 9], 256, "aligned to its size"),
            (vec!["<8 x i64>"; 9], 512, "aligned to its size"),
        ] {
            let error = convention("void", &parameters, vector_bits, true).unwrap_err();
            assert!(error.contains(message), "{error}");
        }
    }
}
