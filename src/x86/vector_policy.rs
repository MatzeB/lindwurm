//! x86's choices for vector legalization (Python's `x86/isel/vector.py` and the type actions of
//! `X86VectorLegalization` in `x86/isel/vector_legalize.py`).
//!
//! Vectors of 32, 64 or 128 bits (256 with YMM pieces, 512 with ZMM ones) of 8- to 64-bit lanes
//! are legal, wider
//! ones split into 128-bit pieces, and those of another width widen their last piece to the next
//! legal one, as LLVM widens every short x86 vector.
use super::features::{
    FeatureAVX512, FeatureBWI, FeatureVBMI, FeatureVLX, Features, TuningPrefer256Bit,
};
use super::shuffle_plan::{Plan, plan_shuffle};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{Context, GenericOp, LlvmType};

/// Whether vector legalization may give a graph ZMM pieces.
///
/// AVX-512F supplies the registers. LLVM 23 accepts the old EVEX512 feature spelling but no longer
/// tests it. As in LLVM's `useAVX512Regs()`, a required width above 256 overrides tuning, and a
/// CPU without VL can use the full-width forms.
pub fn zmm_registers(policy: &super::policy::X86Policy) -> bool {
    let features = &policy.features;
    features.contains(FeatureAVX512)
        && (policy.min_legal_vector_width > 256
            || !features.contains(FeatureVLX)
            || if policy.prefer_vector_width != 0 {
                policy.prefer_vector_width >= 512
            } else {
                !features.contains(TuningPrefer256Bit)
            })
}

/// The widest vector register the calling convention passes a vector in for a function of these
/// features: YMM with AVX, ZMM where 512-bit vectors are legal in LLVM (`x86/abi.rs`).
pub fn vector_register_bits(policy: &super::policy::X86Policy) -> u32 {
    if zmm_registers(policy) {
        512
    } else if policy.features.contains(super::features::FeatureAVX) {
        256
    } else {
        128
    }
}

/// Whether `operation` puts a scalar into lane 0 of a vector of zeros (or undefined lanes): the
/// vector a VEX move of the scalar into an XMM register makes of the ZMM register around it.
pub fn zero_lane_insert(context: &Context, operation: OperationId) -> bool {
    if context.opcode(operation) != GenericOp::InsertElement.id() {
        return false;
    }
    let inputs = matchers::data_inputs(context, operation);
    let (vector, index) = (inputs[0], inputs[2]);
    if matchers::int_constant(context, index).is_none_or(|i| *i != 0.into()) {
        return false;
    }
    if matchers::is_undef_or_poison(context, vector)
        || matchers::is_zeroinitializer(context, vector)
    {
        return true;
    }
    let Some(op) = matchers::defining_op(context, vector) else {
        return false;
    };
    let LlvmType::Vector { count, element, .. } = matchers::value_type(context, vector) else {
        return false;
    };
    if context.opcode(op) != GenericOp::Constant.id() {
        return false;
    }
    (0..count as usize).all(|lane| {
        let Some((ty, text)) = matchers::vector_constant_lane(context, vector, lane) else {
            return false;
        };
        match text.as_str() {
            "undef" | "poison" => true,
            _ if matches!(*element, LlvmType::Integer(_)) => text
                .parse::<num_bigint::BigInt>()
                .is_ok_and(|v| v == 0.into()),
            _ if matches!(*element, LlvmType::Float | LlvmType::Double) => {
                let llvm = LlvmType::from_mir_text(&ty).to_llvm();
                llvm.and_then(|llvm| {
                    crate::llvm_text::floating::parse_floating_bits(llvm.get(), &text).or_else(
                        || crate::llvm_text::floating::parse_value_literal(llvm.get(), &text),
                    )
                }) == Some(0)
            }
            _ => false,
        }
    })
}

/// How a shuffle takes 512-bit vectors apart or puts them together (Python's `zmm_subvector()`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ZmmSubvector {
    /// Two 256-bit vectors put together into one of 512 bits (`vinserti64x4`), Python's
    /// `ZMM_JOIN`.
    Join,
    /// Lanes of a 512-bit vector from this one on: its lower or upper half (`vextracti64x4`), or
    /// lanes within one 128-bit part (`vextracti32x4` and a shift within it), as vector
    /// legalization takes the chunks of an operation apart.
    From(usize),
}

/// What a shuffle joins or takes apart of 512-bit vectors, None for any other operation.
pub fn zmm_subvector(context: &Context, operation: OperationId) -> Option<ZmmSubvector> {
    if context.opcode(operation) != GenericOp::ShuffleVector.id() {
        return None;
    }
    let a = matchers::data_inputs(context, operation)[0];
    let result = context.operation(operation).results()[0];
    let source = matchers::value_type(context, a);
    let mask = matchers::vector_mask(context, result)?;
    let LlvmType::Vector { count: lanes, .. } = &source else {
        return None;
    };
    let lanes = *lanes as usize;
    let width = element_bits(&source) as usize;
    let defined: Vec<(usize, usize)> = mask
        .iter()
        .enumerate()
        .filter_map(|(i, lane)| lane.map(|l| (i, l)))
        .collect();
    let &(index, lane) = defined.first()?;
    let bits = width * lanes;
    if bits == 256 && mask.len() == 2 * lanes {
        return defined
            .iter()
            .all(|&(i, l)| l == i)
            .then_some(ZmmSubvector::Join);
    }
    if bits != 512 || lane < index {
        return None;
    }
    let first = lane - index;
    if defined.iter().any(|&(i, l)| l != first + i) {
        return None;
    }
    let part = 128 / width;
    if width * mask.len() == 256 {
        return (first == 0 || first == lanes / 2).then_some(ZmmSubvector::From(first));
    }
    if width * mask.len() <= 128 && first % part + mask.len() <= part {
        return Some(ZmmSubvector::From(first));
    }
    None
}

/// The width of the wider lanes a shuffle truncates, where it takes every second, fourth or eighth
/// lane of one 512-bit vector, from the first: the low part of each lane of that width, which one
/// AVX-512 `vpmov*` keeps (`vpmovwb` needs BW). The qword truncations that
/// `truncation_as_shuffle()` in `x86/vector_legalize.rs` makes even lanes of dwords are such a
/// shuffle:
///
/// ```text
/// shufflevector <16 x i32> %v, <16 x i32> poison,
///               <8 x i32> <0, 2, 4, 6, 8, 10, 12, 14>
/// ```
///
/// is `vpmovqd` of `%v`. None for any other operation.
pub fn zmm_truncation(
    context: &Context,
    operation: OperationId,
    features: &Features,
) -> Option<u32> {
    if context.opcode(operation) != GenericOp::ShuffleVector.id() {
        return None;
    }
    let a = matchers::data_inputs(context, operation)[0];
    let source = matchers::value_type(context, a);
    let result = context.operation(operation).results()[0];
    let mask = matchers::vector_mask(context, result)?;
    let LlvmType::Vector { count: lanes, .. } = &source else {
        return None;
    };
    let lanes = *lanes as usize;
    let width = element_bits(&source);
    if width as usize * lanes != 512
        || ![8, 16, 32].contains(&width)
        || mask.is_empty()
        || !lanes.is_multiple_of(mask.len())
    {
        return None;
    }
    let step = lanes / mask.len();
    let wide = width * step as u32;
    if ![2, 4, 8].contains(&step)
        || wide > 64
        || (wide == 16 && !features.contains(FeatureBWI))
        || mask
            .iter()
            .enumerate()
            .any(|(i, lane)| lane.is_some_and(|l| l != step * i))
        || mask.iter().all(Option::is_none)
    {
        return None;
    }
    Some(wide)
}

/// The plan (`x86/shuffle_plan.rs`) of a shuffle that puts lanes of one or two 512-bit vectors
/// anywhere in a 512-bit result. Bytes and words need BW. None for any other operation.
pub fn zmm_shuffle_plan(
    context: &Context,
    operation: OperationId,
    features: &Features,
) -> Option<Plan> {
    if context.opcode(operation) != GenericOp::ShuffleVector.id() {
        return None;
    }
    let inputs = matchers::data_inputs(context, operation);
    let source = matchers::value_type(context, inputs[0]);
    let result = context.operation(operation).results()[0];
    let mask = matchers::vector_mask(context, result)?;
    let LlvmType::Vector { count, element, .. } = &source else {
        return None;
    };
    let count = *count as usize;
    if **element == LlvmType::Integer(1) {
        return None;
    }
    let width = element_bits(&source);
    if width as usize * count != 512 || mask.len() != count || ![8, 16, 32, 64].contains(&width) {
        return None;
    }
    let undefined = [0, 1].map(|index| matchers::is_undef_or_poison(context, inputs[index]));
    let mask: Vec<Option<usize>> = mask
        .iter()
        .map(|lane| lane.filter(|lane| !undefined[lane / count]))
        .collect();
    plan_shuffle(&mask, width, features)
}

/// The bits of the unit a shuffle repeats in a 512-bit result: the first 8, 16, 32, 64 or 128
/// bits of a source of at most 128 bits, in every unit of that width where the result's lanes
/// are defined, the smallest such unit (`vpbroadcastb` to `vpbroadcastq`, `vshufi64x2 $0` or
/// `vbroadcasti32x4`; bytes and words need BW). For example the dword of
///
/// ```text
/// shufflevector <4 x i8> %v, <4 x i8> poison,
///               <64 x i32> <0, 1, 2, 3, poison x 12, 0, 1, 2, 3, ...>
/// ```
///
/// at the bottom of every 128-bit lane is `vpbroadcastd`. None for any other operation, and for a
/// shuffle whose defined lanes all lie in the first unit: that only widens its source, which a
/// broadcast would serve but is no reason to take ZMM pieces for (a reduction tree that widens a
/// `<4 x i32>` sum to 16 lanes stays cheaper on YMM).
pub fn zmm_unit_broadcast(
    context: &Context,
    operation: OperationId,
    features: &Features,
) -> Option<u32> {
    if context.opcode(operation) != GenericOp::ShuffleVector.id() {
        return None;
    }
    let source = matchers::value_type(context, matchers::data_inputs(context, operation)[0]);
    let result = context.operation(operation).results()[0];
    let mask = matchers::vector_mask(context, result)?;
    let LlvmType::Vector { count, element, .. } = &source else {
        return None;
    };
    if **element == LlvmType::Integer(1) {
        return None;
    }
    let width = element_bits(&source);
    let lanes = *count as usize;
    if ![8, 16, 32, 64].contains(&width)
        || width as usize * lanes > 128
        || width as usize * mask.len() != 512
    {
        return None;
    }
    let defined: Vec<(usize, usize)> = mask
        .iter()
        .enumerate()
        .filter_map(|(i, lane)| lane.map(|lane| (i, lane)))
        .collect();
    if defined.is_empty() || defined.iter().any(|&(_, lane)| lane >= lanes) {
        return None;
    }
    for unit in [8, 16, 32, 64, 128] {
        if unit < width {
            continue;
        }
        let step = (unit / width) as usize;
        if defined.iter().all(|&(i, lane)| lane == i % step) {
            if defined.iter().all(|&(i, _)| i < step) {
                return None;
            }
            if unit < 32 && !features.contains(FeatureBWI) {
                return None;
            }
            return Some(unit);
        }
    }
    None
}

/// The lane of a vector of at most 256 bits that a shuffle repeats in all lanes of a 512-bit
/// result, such as lane 1 of
///
/// ```text
/// shufflevector <2 x float> %pair, <2 x float> poison, <16 x i32> splat (i32 1)
/// ```
///
/// which is a shuffle of the XMM register and a broadcast, or a broadcast of the lane from memory;
/// one of the upper half of a YMM register is taken out first. None for any other operation, and
/// where only lanes of the first 128 bits are defined, as for `zmm_unit_broadcast()`.
pub fn zmm_lane_splat(
    context: &Context,
    operation: OperationId,
    features: &Features,
) -> Option<usize> {
    if context.opcode(operation) != GenericOp::ShuffleVector.id() {
        return None;
    }
    let source = matchers::value_type(context, matchers::data_inputs(context, operation)[0]);
    let result = context.operation(operation).results()[0];
    let mask = matchers::vector_mask(context, result)?;
    let LlvmType::Vector { count, element, .. } = &source else {
        return None;
    };
    if **element == LlvmType::Integer(1) {
        return None;
    }
    let width = element_bits(&source);
    let lanes = *count as usize;
    if ![8, 16, 32, 64].contains(&width)
        || width as usize * lanes > 256
        || width as usize * mask.len() != 512
        || (width < 32 && !features.contains(FeatureBWI))
        || mask[128 / width as usize..].iter().all(Option::is_none)
    {
        return None;
    }
    let mut used = mask.iter().flatten().copied();
    let lane = used.next()?;
    (used.all(|other| other == lane) && lane < lanes).then_some(lane)
}

const LANE_BITS: [(&str, u32); 4] = [("b", 8), ("w", 16), ("d", 32), ("q", 64)];

/// The masked truncating stores by name: the lane width of the data, the width each lane is stored
/// with, the saturation of the instruction (`vpmovdb`, `vpmovsdb`, `vpmovusdb`) and the bits of the
/// data, below 512 with VL (Python's `TRUNCATING_STORES`). For example
/// `llvm.x86.avx512.mask.pmov.db.mem.512(ptr %p, <16 x i32> %v, i16 %m)` stores the low byte of
/// each lane of `%v` whose bit of `%m` is set: `vpmovdb %zmm0, (%rdi) {%k1}`. Words need BW.
pub fn truncating_store(name: &str) -> Option<(u32, u32, &'static str, u32)> {
    let rest = name.strip_prefix("llvm.x86.avx512.mask.pmov")?;
    let (rest, size) = rest.split_once(".mem.")?;
    let size = match size {
        "128" => 128,
        "256" => 256,
        "512" => 512,
        _ => return None,
    };
    let (kind, pair) = rest.split_once('.')?;
    let saturation = match kind {
        "" => "",
        "s" => "S",
        "us" => "US",
        _ => return None,
    };
    let bits = |letter: &str| {
        LANE_BITS
            .iter()
            .find(|(l, _)| *l == letter)
            .map(|&(_, b)| b)
    };
    if pair.len() != 2 || !pair.is_ascii() {
        return None;
    }
    let (wide, narrow) = (bits(&pair[..1])?, bits(&pair[1..])?);
    // qb, qw, qd, db, dw and wb.
    (narrow < wide).then_some((wide, narrow, saturation, size))
}

/// Whether lane `index` of the vector constant `value` is zero or undefined (Python's
/// `_zero_lane()`).
fn zero_lane(context: &Context, value: ValueId, index: usize) -> bool {
    if matchers::is_zeroinitializer(context, value) {
        return true;
    }
    let Some((ty, text)) = matchers::vector_constant_lane(context, value, index) else {
        return false;
    };
    if text == "undef" || text == "poison" {
        return true;
    }
    if ty.starts_with('i') {
        return text == "0";
    }
    if let Some(hex) = text.strip_prefix("0x") {
        // `0xK`, `0xL`, `0xM`, `0xH` and `0xR` name the formats beside double.
        let digits = hex.trim_start_matches(['K', 'L', 'M', 'H', 'R']);
        return digits.chars().all(|c| c == '0');
    }
    !text.starts_with('-') && text.parse::<f64>().is_ok_and(|v| v == 0.0)
}

/// Whether `value` is a constant vector with its lanes written out, or `zeroinitializer`
/// (Python's `ConstantVector` and `ConstantAggregateZero`).
fn lane_constant(context: &Context, value: ValueId) -> bool {
    matchers::is_zeroinitializer(context, value)
        || matchers::vector_constant_lane(context, value, 0).is_some()
}

/// The bits, 128 or 256, of a 512-bit vector that a shuffle keeps in place while it takes zeros
/// for the other lanes from a constant, as `vmovdqa` of its XMM or YMM register zeroes the ZMM
/// register above it; None for any other operation. For example
///
/// ```text
/// shufflevector <16 x i32> %v, <16 x i32> zeroinitializer,
///               <16 x i32> <0, 1, 2, 3, 16, 16, ...>
/// ```
///
/// keeps 128 bits.
pub fn zmm_zero_upper(context: &Context, operation: OperationId) -> Option<u32> {
    if context.opcode(operation) != GenericOp::ShuffleVector.id() {
        return None;
    }
    let inputs = matchers::data_inputs(context, operation);
    let (a, b) = (inputs[0], inputs[1]);
    let source = matchers::value_type(context, a);
    let result = context.operation(operation).results()[0];
    let mask = matchers::vector_mask(context, result)?;
    let LlvmType::Vector { count: lanes, .. } = &source else {
        return None;
    };
    let lanes = *lanes as usize;
    let width = element_bits(&source) as usize;
    if width * lanes != 512 || mask.len() != lanes {
        return None;
    }
    let undefined = matchers::is_undef_or_poison(context, b);
    if !undefined && !lane_constant(context, b) {
        return None;
    }
    for bits in [128, 256] {
        let kept = bits / width;
        if mask[..kept]
            .iter()
            .enumerate()
            .all(|(i, lane)| lane.is_none_or(|l| l == i))
            && mask[kept..].iter().all(|lane| {
                lane.is_none_or(|l| l >= lanes && (undefined || zero_lane(context, b, l - lanes)))
            })
        {
            return Some(bits as u32);
        }
    }
    None
}

/// What a vector type becomes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TypeAction {
    /// The value stays whole.
    Legal,
    /// The value becomes the pieces, which hold its lanes in order.
    Split,
    /// The value becomes pieces that hold more lanes than it has.
    Widen,
    /// The value becomes its lanes.
    Scalarize,
}

/// Lanes no x86 vector register holds, including x86_fp80 and integers of odd widths or wider
/// than 64 bits: they go lane by lane.
pub fn lane_only(ty: &LlvmType) -> bool {
    matches!(ty, LlvmType::Vector { element, .. }
        if matches!(**element, LlvmType::X86Fp80)
            || matches!(**element, LlvmType::Integer(bits) if bits != 1 && ![8, 16, 32, 64].contains(&bits)))
}

/// Refuse input with a scalable vector.
pub(super) fn refuse_scalable() -> ! {
    crate::raise::raise(crate::raise::Raised::RefusedInput(
        "x86 does not support scalable vectors".into(),
    ))
}

/// The bits of a lane of an x86 vector.
pub fn element_bits(ty: &LlvmType) -> u32 {
    let LlvmType::Vector {
        element, scalable, ..
    } = ty
    else {
        panic!("a vector type")
    };
    if *scalable {
        refuse_scalable();
    }
    // Python's ValueErrors, which the drivers report.
    match **element {
        LlvmType::Float => 32,
        LlvmType::Double => 64,
        // Only at calls and returns, which pass them as they are, and the bitcasts to their bits:
        // `isel/half_promotion.rs` has converted every other `half` lane.
        LlvmType::Half | LlvmType::BFloat => 16,
        LlvmType::Integer(bits) if [8, 16, 32, 64].contains(&bits) => bits,
        LlvmType::Pointer { address_space: 0 } => 64,
        ref other => {
            crate::raise::value_error(format!("Unsupported X86 vector element type: {other}"))
        }
    }
}

/// A shuffle of at most 128 bits of byte or word lanes from one or two vectors of 256 bits, with
/// AVX-512VL's permute of such lanes across YMM registers (`vpermw` and `vpermt2w` with BW,
/// `vpermb` with VBMI), whose low XMM half is the result: one instruction, where taking the halves
/// apart costs two more. Dword and qword lanes keep their halves, whose shuffles are as cheap and
/// need no YMM register.
pub fn narrowing_permute(result: &LlvmType, source: &LlvmType, features: &Features) -> bool {
    let (
        LlvmType::Vector { count: lanes, .. },
        LlvmType::Vector {
            count: source_lanes,
            element,
            ..
        },
    ) = (result, source)
    else {
        return false;
    };
    if **element == LlvmType::Integer(1)
        || !(features.contains(FeatureAVX512) && features.contains(FeatureVLX))
    {
        return false;
    }
    let bits = element_bits(source);
    if u64::from(bits) * source_lanes != 256 || u64::from(bits) * lanes > 128 {
        return false;
    }
    match bits {
        8 => features.contains(FeatureVBMI),
        16 => features.contains(FeatureBWI),
        _ => false,
    }
}

pub fn legal_bits(bits: u32, ymm: bool, zmm: bool) -> bool {
    [32, 64, 128].contains(&bits) || (ymm && bits == 256) || (zmm && bits == 512)
}

/// The x86 vector legalization policy; `ymm` allows 256-bit pieces, `zmm` 512-bit ones (and
/// 256-bit vectors: `ymm` is set with it).
#[derive(Clone, Copy, Debug, Default)]
pub struct X86VectorPolicy {
    pub ymm: bool,
    pub zmm: bool,
}

impl X86VectorPolicy {
    /// YMM pieces.
    pub const YMM: Self = Self {
        ymm: true,
        zmm: false,
    };
    /// ZMM pieces, and YMM ones for vectors of 256 bits.
    pub const ZMM: Self = Self {
        ymm: true,
        zmm: true,
    };

    /// The legal pieces of a vector type, in lane order, or the type itself for a legal one.
    pub fn pieces(&self, ty: &LlvmType) -> Vec<LlvmType> {
        let LlvmType::Vector {
            count,
            scalable,
            element,
        } = ty
        else {
            panic!("a vector type")
        };
        if **element == LlvmType::Integer(1) {
            // A compare's mask, which only its extensions read.
            return vec![ty.clone()];
        }
        let bits = element_bits(ty);
        let total = bits as u64 * count;
        if legal_bits(total as u32, self.ymm, self.zmm) {
            return vec![ty.clone()];
        }
        let lanes = u64::from(
            if self.zmm {
                512
            } else if self.ymm {
                256
            } else {
                128
            } / bits,
        );
        let mut parts = Vec::new();
        let mut start = 0;
        while start < *count {
            let mut piece = lanes.min(count - start);
            // Padding up to the next legal width.
            while !legal_bits((piece * u64::from(bits)) as u32, self.ymm, self.zmm) {
                piece += 1;
            }
            parts.push(LlvmType::Vector {
                count: piece,
                scalable: *scalable,
                element: element.clone(),
            });
            start += lanes;
        }
        parts
    }

    /// The lanes a lane-wise operation on vectors of `types` handles at once when split: the most
    /// that never cross a piece of any of them.
    pub fn chunk_lanes(&self, types: &[LlvmType]) -> u64 {
        types
            .iter()
            .map(|t| match &self.pieces(t)[0] {
                LlvmType::Vector { count, .. } => *count,
                _ => unreachable!(),
            })
            .min()
            .expect("a type")
    }

    /// What vector type `ty` becomes, whatever the operations around.
    pub fn type_action(&self, ty: &LlvmType) -> TypeAction {
        let LlvmType::Vector { count, element, .. } = ty else {
            panic!("a vector type")
        };
        if **element == LlvmType::Integer(1) {
            return TypeAction::Legal;
        }
        if lane_only(ty) {
            return TypeAction::Scalarize;
        }
        let parts = self.pieces(ty);
        if parts.len() == 1 && parts[0] == *ty {
            return TypeAction::Legal;
        }
        let lanes: u64 = parts
            .iter()
            .filter_map(|p| {
                if let LlvmType::Vector { count, .. } = p {
                    Some(*count)
                } else {
                    None
                }
            })
            .sum();
        if lanes == *count {
            TypeAction::Split
        } else {
            TypeAction::Widen
        }
    }
}

/// Carry-less multiplication of a qword of each operand per 128-bit lane, by vector width:
/// PCLMULQDQ, and VPCLMULQDQ's YMM and ZMM forms. Those of 512 bits stay whole where vector
/// legalization gives their graph ZMM pieces, and are split into YMM halves otherwise
/// (`x86/wide_intrinsics.rs`); Python's `CARRYLESS_MULTIPLY`.
pub fn carryless_multiply_bits(name: &str) -> Option<u32> {
    match name {
        "llvm.x86.pclmulqdq" => Some(128),
        "llvm.x86.pclmulqdq.256" => Some(256),
        "llvm.x86.pclmulqdq.512" => Some(512),
        _ => None,
    }
}

/// AVX-512's ternary logic of three vectors under an 8-bit truth table, by vector width:
/// VPTERNLOGD and VPTERNLOGQ with VL, the same bits unmasked (Python's `TERNARY_LOGIC`).
pub fn ternary_logic_bits(name: &str) -> Option<u32> {
    match name {
        "llvm.x86.avx512.pternlog.d.128" | "llvm.x86.avx512.pternlog.q.128" => Some(128),
        "llvm.x86.avx512.pternlog.d.256" | "llvm.x86.avx512.pternlog.q.256" => Some(256),
        "llvm.x86.avx512.pternlog.d.512" | "llvm.x86.avx512.pternlog.q.512" => Some(512),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn vector(count: u64, element: LlvmType) -> LlvmType {
        LlvmType::Vector {
            count,
            scalable: false,
            element: Box::new(element),
        }
    }

    #[test]
    fn actions() {
        let policy = X86VectorPolicy::default();
        assert_eq!(
            policy.type_action(&vector(4, LlvmType::Float)),
            TypeAction::Legal
        );
        assert_eq!(
            policy.type_action(&vector(8, LlvmType::Float)),
            TypeAction::Split
        );
        assert_eq!(
            policy.type_action(&vector(3, LlvmType::Float)),
            TypeAction::Widen
        );
        assert_eq!(
            policy.type_action(&vector(2, LlvmType::Integer(24))),
            TypeAction::Scalarize
        );
        assert_eq!(
            policy.pieces(&vector(6, LlvmType::Integer(32))),
            vec![
                vector(4, LlvmType::Integer(32)),
                vector(2, LlvmType::Integer(32))
            ]
        );
        assert_eq!(
            policy.pieces(&vector(3, LlvmType::Integer(8))),
            vec![vector(4, LlvmType::Integer(8))]
        );
        assert_eq!(
            X86VectorPolicy::YMM.type_action(&vector(8, LlvmType::Float)),
            TypeAction::Legal
        );
    }
}
