//! The SSE, AVX and AVX-512 target intrinsics that are one instruction: their instructions,
//! features and signatures, for selection (`select/simd.rs`) and vector legalization, which keeps
//! those of 256 bits on YMM pieces and those of 512 on ZMM pieces, or splits a 512-bit one into its
//! `narrower` form on the halves where its graph takes narrower pieces (`narrow_target_intrinsics()`
//! in `vector_zmm.rs`) (Python's `x86/isel/simd_intrinsics.py`).
//!
//! `simd_intrinsic("llvm.x86.avx2.packuswb")` is of kind `Binary`, the 128-bit instruction
//! `PACKUSWBrr` (whose YMM form selection takes for 256 bits), the feature AVX2, the result
//! `<32 x i8>` and two arguments `<16 x i16>`. The kinds:
//!
//! - `Convert`: `op a` of the one argument, the AVX truncating conversions of 256 bits (`op` is
//!   their YMM instruction), which return the x86 indefinite integer on overflow, the conversions
//!   in the current rounding mode and F16C's of `half` bits to `float`; also
//!   `avx512.mask.cvtps2dq.512` and `avx512.mask.vcvtph2ps.512` of all lanes in the current
//!   rounding mode, the form `x86/masked_conversions.rs` gives them.
//! - `ConvertImmediate`: VCVTPS2PH, `float` lanes to the i16 bits of `half` ones, rounding as its
//!   immediate (the intrinsic's second argument) says.
//! - `Binary`: `op a, b` of the two arguments: the packs, PSADBW, PSHUFB, the horizontal additions and
//!   subtractions, PMULHRSW, PSIGN, PAVG, the per-lane shifts of AVX2 and VPERMILPS/PD by a
//!   variable control.
//! - `Permute`: VPERMD, VPERMPS and AVX-512's of other lanes, which take the indices (the
//!   intrinsic's second argument) first.
//! - `TwoTables`: VPERMT2B to VPERMT2PD, lanes of two vectors by the indices between them, or
//!   VPERMI2*, which overwrites the indices instead of the first vector.
//! - `Direct`: the instruction `op` itself on the arguments in their order: VFMADDSUB213,
//!   VDPBF16PS, VCVTNE2PS2BF16, VPMADD52LUQ, VPMULTISHIFTQB, VPCONFLICTD and VNNI dot products.
//! - `Rounded`: the instruction of the arguments before the last, an i32 that is 4 for the current
//!   rounding mode, or 8 or more for a form that suppresses exceptions and, where the instruction
//!   rounds, rounds as given.
//! - `MaskedEvex`: an operation of some sources and maybe an immediate ([`evex_forms()`]), under a
//!   write mask with a pass-through, or none for a mask of all lanes, and maybe a rounding control.
//! - `Classify`: VFPCLASSPS/PD, an integer of one bit for each lane.
//! - `Shift`: a shift of all lanes by the count in the low quadword of an XMM register; the
//!   256-bit forms take their count in an XMM register too.
//! - `ShiftImmediate`: the same by an i32: a constant is the immediate, any other value moves
//!   into an XMM register for the `Shift` form, as LLVM's `getTargetVShiftNode()` does.
//! - `Blend`: BLENDVPS/PD, the second argument where the third's lane has its sign bit set; the
//!   legacy form takes that mask in XMM0.
//! - `Test`: PTEST and VTESTPS/PD, an i32 that is a condition of their flags: ZF for `testz`, CF
//!   for `testc`, neither for `testnzc`.
use crate::hash::HashMap;
use crate::mir::LlvmType;
use crate::x86::features::*;
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;
use std::sync::OnceLock;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SimdKind {
    Convert,
    ConvertImmediate,
    Binary,
    Permute,
    Shift,
    ShiftImmediate,
    Blend,
    Test,
    ScalarUnary,
    BinaryImmediate,
    Rounded,
    MaskedEvex,
    Direct,
    TwoTables,
    Classify,
}

/// An intrinsic of `kind`: `op` is the 128-bit instruction, the YMM form of which selection takes
/// for `bits` 256 (VPERMD and VPERMPS are their 256-bit instructions) and its ZMM form for `bits`
/// 512; `condition` is a `Test`'s. `narrower` names the intrinsic of half the width that does on
/// each half what this one does on the whole, for one that works within 128-bit lanes. `vnni_vex`
/// is the short VNNI form selected with AVX-VNNI. `legacy_arguments` gives a same-width spelling of
/// the operands accepted at the register boundary. `zeroes` says of a `MaskedEvex` that the lanes
/// its mask leaves out are zero whatever the pass-through.
#[derive(Clone, Debug)]
pub struct SimdIntrinsic {
    pub kind: SimdKind,
    pub op: Opcode,
    pub bits: u32,
    pub feature: Feature,
    /// Whether it needs AVX-512VL besides `feature`.
    pub vl: bool,
    /// Another feature it needs: the AVX or AVX-512F of GFNI's wider registers.
    pub besides: Option<Feature>,
    pub spelling: &'static str,
    pub result: LlvmType,
    pub arguments: Vec<LlvmType>,
    pub condition: Option<CondCode>,
    pub narrower: Option<String>,
    pub vnni_vex: Option<Opcode>,
    pub legacy_arguments: Option<Vec<LlvmType>>,
    pub zeroes: bool,
}

impl SimdIntrinsic {
    /// Whether `features` have the instruction.
    pub fn supported(&self, features: &Features) -> bool {
        features.contains(self.feature)
            && (!self.vl || features.contains(FeatureVLX))
            && self
                .besides
                .is_none_or(|besides| features.contains(besides))
    }
}

/// The forms of an EVEX instruction: `plain`, under a write mask that keeps the pass-through
/// (`merge`) or zeroes (`zero`), with suppressed exceptions or a rounding (`sae`), and with its last
/// source in memory.
pub struct EvexForms {
    pub plain: Opcode,
    pub merge: Option<Opcode>,
    pub zero: Option<Opcode>,
    pub sae: Option<Opcode>,
    pub sae_merge: Option<Opcode>,
    pub sae_zero: Option<Opcode>,
    pub memory: Option<Opcode>,
    pub merge_memory: Option<Opcode>,
    pub zero_memory: Option<Opcode>,
}

/// The forms of the instruction on registers of a `MaskedEvex` intrinsic (Python's
/// `_evex_forms`): VRNDSCALEPSZrri has VRNDSCALEPSZrrik and the others there are, and VMINSHZrr_Int
/// those of registers only. With `zeroes`, lanes the mask leaves out are zero whatever the
/// pass-through.
pub fn evex_forms(intrinsic: &SimdIntrinsic) -> EvexForms {
    let plain = intrinsic.op;
    let name = plain.name();
    let (stem, suffix) = match name.strip_suffix("_Int") {
        Some(stem) => (stem, "_Int"),
        None => (name, ""),
    };
    let form = |more: &str| Opcode::by_name(&format!("{stem}{more}{suffix}"));
    let base = [("rri", "rmi"), ("rr", "rm"), ("r", "m")]
        .into_iter()
        .find_map(|(register, memory)| Some((stem.strip_suffix(register)?, memory)));
    let (base, kind) = base.expect("a register form");
    let memory = |more: &str| {
        (suffix.is_empty())
            .then(|| Opcode::by_name(&format!("{base}{kind}{more}")))
            .flatten()
    };
    let merges = if intrinsic.zeroes { "kz" } else { "k" };
    EvexForms {
        plain,
        merge: form(merges),
        zero: form("kz"),
        sae: form("b"),
        sae_merge: form(&format!("b{merges}")),
        sae_zero: form("bkz"),
        memory: memory(""),
        merge_memory: memory(merges),
        zero_memory: memory("kz"),
    }
}

type FeatureName = (Feature, &'static str);
const SSE2: FeatureName = (FeatureSSE2, "sse2");
const SSE3: FeatureName = (FeatureSSE3, "sse3");
const SSSE3: FeatureName = (FeatureSSSE3, "ssse3");
const SSE41: FeatureName = (FeatureSSE41, "sse4.1");
const AVX: FeatureName = (FeatureAVX, "avx");
const AVX2: FeatureName = (FeatureAVX2, "avx2");
const AVX512F: FeatureName = (FeatureAVX512, "avx512f");
const F16C: FeatureName = (FeatureF16C, "f16c");
const AVX512BW: FeatureName = (FeatureBWI, "avx512bw");
const AVX512IFMA: FeatureName = (FeatureIFMA, "avx512ifma");
const AVX512CD: FeatureName = (FeatureCDI, "avx512cd");
const AVX512VBMI: FeatureName = (FeatureVBMI, "avx512vbmi");
const AVX512BF16: FeatureName = (FeatureBF16, "avx512bf16");
const AVX512FP16: FeatureName = (FeatureFP16, "avx512fp16");
/// VNNI implies AVX-512F.
const AVX512VNNI: FeatureName = (FeatureVNNI, "avx512vnni");
const SSE: FeatureName = (FeatureSSE1, "sse");
const AVX512VL: FeatureName = (FeatureVLX, "avx512vl");
const AVX512DQ: FeatureName = (FeatureDQI, "avx512dq");
const FMA: FeatureName = (FeatureFMA, "fma");

fn float4() -> LlvmType {
    vector(LlvmType::Float, 128)
}

fn double2() -> LlvmType {
    vector(LlvmType::Double, 128)
}

/// `<lanes x element>`.
fn lanes(element: LlvmType, count: u64) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(element),
    }
}

fn int(bits: u32) -> LlvmType {
    LlvmType::Integer(bits)
}

fn element(letter: &str) -> LlvmType {
    match letter {
        "b" => int(8),
        "w" => int(16),
        "d" => int(32),
        "q" => int(64),
        "ps" => LlvmType::Float,
        "pd" => LlvmType::Double,
        "ph" => LlvmType::Half,
        _ => unreachable!("an element letter"),
    }
}

fn vector(element: LlvmType, bits: u32) -> LlvmType {
    let width = match element {
        LlvmType::Integer(width) => width,
        LlvmType::Half => 16,
        LlvmType::Float => 32,
        _ => 64,
    };
    LlvmType::Vector {
        count: u64::from(bits / width),
        scalable: false,
        element: Box::new(element),
    }
}

struct Table(HashMap<String, SimdIntrinsic>, crate::hash::HashSet<String>);

impl Table {
    #[allow(clippy::too_many_arguments)] // Python's `_add`.
    fn add(
        &mut self,
        name: &str,
        kind: SimdKind,
        op: Opcode,
        bits: u32,
        feature: FeatureName,
        result: LlvmType,
        arguments: Vec<LlvmType>,
        condition: Option<CondCode>,
    ) {
        self.add_narrowing(
            name, kind, op, bits, feature, result, arguments, condition, None,
        );
    }

    /// `add` with the `narrower` form, by its name without `llvm.x86.`.
    #[allow(clippy::too_many_arguments)] // Python's `_add`.
    fn add_narrowing(
        &mut self,
        name: &str,
        kind: SimdKind,
        op: Opcode,
        bits: u32,
        feature: FeatureName,
        result: LlvmType,
        arguments: Vec<LlvmType>,
        condition: Option<CondCode>,
        narrower: Option<&str>,
    ) {
        self.0.insert(
            format!("llvm.x86.{name}"),
            SimdIntrinsic {
                kind,
                op,
                bits,
                feature: feature.0,
                vl: false,
                besides: None,
                spelling: feature.1,
                result,
                arguments,
                condition,
                narrower: narrower.map(|name| format!("llvm.x86.{name}")),
                vnni_vex: None,
                legacy_arguments: None,
                zeroes: false,
            },
        );
    }

    /// An EVEX instruction named `op` in its 512-bit form `Z`, whose `bits` below 512 need VL.
    #[allow(clippy::too_many_arguments)] // Python's `_add`.
    fn add_evex(
        &mut self,
        name: &str,
        kind: SimdKind,
        (stem, suffix): (&str, &str),
        bits: u32,
        feature: FeatureName,
        result: LlvmType,
        arguments: Vec<LlvmType>,
    ) {
        let width = match bits {
            128 => "Z128",
            256 => "Z256",
            _ => "Z",
        };
        let opcode = op(&format!("{stem}{width}{suffix}"));
        self.add(name, kind, opcode, bits, feature, result, arguments, None);
        if bits < 512 {
            let intrinsic = self.0.get_mut(&format!("llvm.x86.{name}"));
            let intrinsic = intrinsic.expect("the intrinsic");
            intrinsic.vl = true;
            intrinsic.spelling = match feature.1 {
                "avx512f" => "avx512f and avx512vl",
                "avx512bw" => "avx512bw and avx512vl",
                "avx512dq" => "avx512dq and avx512vl",
                "avx512ifma" => "avx512ifma and avx512vl",
                "avx512cd" => "avx512cd and avx512vl",
                "avx512vbmi" => "avx512vbmi and avx512vl",
                "avx512bf16" => "avx512bf16 and avx512vl",
                "avx512fp16" => "avx512fp16 and avx512vl",
                "avx512vnni" => "avxvnni or avx512vnni and avx512vl",
                _ => unreachable!("an AVX-512 feature"),
            };
        }
    }

    /// The 128-bit intrinsic `name128` and the 256-bit `name256` of `op`, with results of
    /// `result` lanes and arguments of `argument` lanes. All of them work within 128-bit lanes:
    /// `name128` is the `narrower` form of `name256`.
    #[allow(clippy::too_many_arguments)] // Python's `_binary`.
    fn binary(
        &mut self,
        name128: &str,
        name256: &str,
        op: Opcode,
        feature128: FeatureName,
        feature256: FeatureName,
        result: &LlvmType,
        argument: &LlvmType,
    ) {
        for (name, bits, feature) in [(name128, 128, feature128), (name256, 256, feature256)] {
            let arg = vector(argument.clone(), bits);
            self.add_narrowing(
                name,
                SimdKind::Binary,
                op,
                bits,
                feature,
                vector(result.clone(), bits),
                vec![arg.clone(), arg],
                None,
                (bits == 256).then_some(name128),
            );
        }
    }
}

/// Whether the masked AVX-512 lane conversion `name` has an integer result that its 512-bit form
/// also rounds down, up or toward zero (9 to 11) by `llvm.floor` and its kin first (Python's
/// `MASKED_CONVERSIONS_ROUND`).
pub fn masked_conversion_rounds(name: &str) -> bool {
    table().rounds.contains(name)
}

struct Tables {
    intrinsics: HashMap<String, SimdIntrinsic>,
    rounds: crate::hash::HashSet<String>,
}

fn table() -> &'static Tables {
    static TABLE: OnceLock<Tables> = OnceLock::new();
    TABLE.get_or_init(|| {
        let t = build_table();
        Tables {
            intrinsics: t.0,
            rounds: t.1,
        }
    })
}

#[cfg(test)]
fn build() -> HashMap<String, SimdIntrinsic> {
    build_table().0
}

fn build_table() -> Table {
    let mut t = Table(HashMap::default(), crate::hash::HashSet::default());
    t.1.insert("llvm.x86.avx512.mask.cvtps2dq.512".to_string());
    // AVX truncating conversions return the x86 indefinite integer on overflow.
    t.add(
        "avx.cvtt.pd2dq.256",
        SimdKind::Convert,
        VCVTTPD2DQYrr,
        256,
        AVX,
        vector(int(32), 128),
        vec![vector(LlvmType::Double, 256)],
        None,
    );
    t.add(
        "avx.cvtt.ps2dq.256",
        SimdKind::Convert,
        VCVTTPS2DQYrr,
        256,
        AVX,
        vector(int(32), 256),
        vec![vector(LlvmType::Float, 256)],
        None,
    );
    // Conversions in the current rounding mode, also with the indefinite integer.
    t.add(
        "sse2.cvtps2dq",
        SimdKind::Convert,
        CVTPS2DQrr,
        128,
        SSE2,
        vector(int(32), 128),
        vec![vector(LlvmType::Float, 128)],
        None,
    );
    t.add_narrowing(
        "avx.cvt.ps2dq.256",
        SimdKind::Convert,
        VCVTPS2DQYrr,
        256,
        AVX,
        vector(int(32), 256),
        vec![vector(LlvmType::Float, 256)],
        None,
        Some("sse2.cvtps2dq"),
    );
    t.add_narrowing(
        "avx512.mask.cvtps2dq.512",
        SimdKind::Convert,
        VCVTPS2DQZrr,
        512,
        AVX512F,
        vector(int(32), 512),
        vec![
            vector(LlvmType::Float, 512),
            vector(int(32), 512),
            int(16),
            int(32),
        ],
        None,
        Some("avx.cvt.ps2dq.256"),
    );
    // F16C: `half` bits to `float` lanes, the 128-bit form from the low four of eight
    // (`x86/half_conversions.rs` names these, as LLVM once did).
    for (bits, op) in [(128, VCVTPH2PSrr), (256, VCVTPH2PSYrr)] {
        t.add_narrowing(
            &format!("vcvtph2ps.{bits}"),
            SimdKind::Convert,
            op,
            bits,
            F16C,
            vector(LlvmType::Float, bits),
            vec![vector(int(16), 128)],
            None,
            (bits == 256).then_some("vcvtph2ps.128"),
        );
    }
    t.add_narrowing(
        "avx512.mask.vcvtph2ps.512",
        SimdKind::Convert,
        VCVTPH2PSZrr,
        512,
        AVX512F,
        vector(LlvmType::Float, 512),
        vec![
            vector(int(16), 256),
            vector(LlvmType::Float, 512),
            int(16),
            int(32),
        ],
        None,
        Some("vcvtph2ps.256"),
    );
    // F16C: `float` lanes to `half` bits, the upper half of a 128-bit result zero.
    for (bits, op) in [(128, VCVTPS2PHrr), (256, VCVTPS2PHYrr)] {
        t.add(
            &format!("vcvtps2ph.{bits}"),
            SimdKind::ConvertImmediate,
            op,
            bits,
            F16C,
            vector(int(16), 128),
            vec![vector(LlvmType::Float, bits), int(32)],
            None,
        );
    }
    t.intrinsics_of_immintrin();
    t.galois_fields();
    t.masked_conversions();
    t.evex_intrinsics();
    // Packs: signed words to signed or unsigned bytes, dwords to words.
    for (stem, op, from, to, feature) in [
        ("packsswb", PACKSSWBrr, 16, 8, SSE2),
        ("packssdw", PACKSSDWrr, 32, 16, SSE2),
        ("packuswb", PACKUSWBrr, 16, 8, SSE2),
        ("packusdw", PACKUSDWrr, 32, 16, SSE41),
    ] {
        let name128 = if feature.0 == FeatureSSE41 {
            format!("sse41.{stem}")
        } else {
            format!("sse2.{stem}.128")
        };
        t.binary(
            &name128,
            &format!("avx2.{stem}"),
            op,
            feature,
            AVX2,
            &int(to),
            &int(from),
        );
    }
    t.binary(
        "sse2.psad.bw",
        "avx2.psad.bw",
        PSADBWrr,
        SSE2,
        AVX2,
        &int(64),
        &int(8),
    );
    for (direction, suffix, op, element, feature) in [
        ("min", "ps", MINPSrr, LlvmType::Float, (FeatureSSE1, "sse")),
        ("max", "ps", MAXPSrr, LlvmType::Float, (FeatureSSE1, "sse")),
        ("min", "pd", MINPDrr, LlvmType::Double, SSE2),
        ("max", "pd", MAXPDrr, LlvmType::Double, SSE2),
    ] {
        let family = if suffix == "ps" { "sse" } else { "sse2" };
        t.binary(
            &format!("{family}.{direction}.{suffix}"),
            &format!("avx.{direction}.{suffix}.256"),
            op,
            feature,
            AVX,
            &element,
            &element,
        );
    }
    t.binary(
        "ssse3.pshuf.b.128",
        "avx2.pshuf.b",
        PSHUFBrr,
        SSSE3,
        AVX2,
        &int(8),
        &int(8),
    );
    // Unsigned bytes times signed bytes, pairs added with signed saturation;
    // x86/pmaddubsw.rs folds literal lanes.
    t.binary(
        "ssse3.pmadd.ub.sw.128",
        "avx2.pmadd.ub.sw",
        PMADDUBSWrr,
        SSSE3,
        AVX2,
        &int(16),
        &int(8),
    );
    t.binary(
        "ssse3.pmul.hr.sw.128",
        "avx2.pmul.hr.sw",
        PMULHRSWrr,
        SSSE3,
        AVX2,
        &int(16),
        &int(16),
    );
    for (letter, average, sign) in [
        ("b", Some(PAVGBrr), PSIGNBrr),
        ("w", Some(PAVGWrr), PSIGNWrr),
        ("d", None, PSIGNDrr),
    ] {
        let e = element(letter);
        if let Some(average) = average {
            t.binary(
                &format!("sse2.pavg.{letter}"),
                &format!("avx2.pavg.{letter}"),
                average,
                SSE2,
                AVX2,
                &e,
                &e,
            );
        }
        t.binary(
            &format!("ssse3.psign.{letter}.128"),
            &format!("avx2.psign.{letter}"),
            sign,
            SSSE3,
            AVX2,
            &e,
            &e,
        );
    }
    // Horizontal additions and subtractions, of integers with or without signed saturation and
    // of floating point.
    for (kind, letter, op) in [
        ("add.w", "w", PHADDWrr),
        ("add.d", "d", PHADDDrr),
        ("add.sw", "w", PHADDSWrr),
        ("sub.w", "w", PHSUBWrr),
        ("sub.d", "d", PHSUBDrr),
        ("sub.sw", "w", PHSUBSWrr),
    ] {
        let e = element(letter);
        t.binary(
            &format!("ssse3.ph{kind}.128"),
            &format!("avx2.ph{kind}"),
            op,
            SSSE3,
            AVX2,
            &e,
            &e,
        );
    }
    for (kind, precision, op) in [
        ("hadd", "ps", HADDPSrr),
        ("hadd", "pd", HADDPDrr),
        ("hsub", "ps", HSUBPSrr),
        ("hsub", "pd", HSUBPDrr),
    ] {
        let e = element(precision);
        t.binary(
            &format!("sse3.{kind}.{precision}"),
            &format!("avx.{kind}.{precision}.256"),
            op,
            SSE3,
            AVX,
            &e,
            &e,
        );
    }
    // The per-lane shifts of AVX2; out-of-range counts give zero, or the sign for `psrav`,
    // unlike LLVM's shifts.
    for (kind, letter, op) in [
        ("psllv", "d", VPSLLVDrr),
        ("psllv", "q", VPSLLVQrr),
        ("psrlv", "d", VPSRLVDrr),
        ("psrlv", "q", VPSRLVQrr),
        ("psrav", "d", VPSRAVDrr),
    ] {
        let e = element(letter);
        t.binary(
            &format!("avx2.{kind}.{letter}"),
            &format!("avx2.{kind}.{letter}.256"),
            op,
            AVX2,
            AVX2,
            &e,
            &e,
        );
    }
    // Permutes by a variable control: in each 128-bit lane (VPERMILPS/PD), or across the
    // register (VPERMD/PS).
    for (precision, index, op) in [("ps", 32, VPERMILPSrr), ("pd", 64, VPERMILPDrr)] {
        for (bits, suffix) in [(128, ""), (256, ".256")] {
            let data = vector(element(precision), bits);
            let narrower = format!("avx.vpermilvar.{precision}");
            t.add_narrowing(
                &format!("avx.vpermilvar.{precision}{suffix}"),
                SimdKind::Binary,
                op,
                bits,
                AVX,
                data.clone(),
                vec![data, vector(int(index), bits)],
                None,
                (bits == 256).then_some(narrower.as_str()),
            );
        }
    }
    t.add(
        "avx2.permd",
        SimdKind::Permute,
        VPERMDYrr,
        256,
        AVX2,
        vector(int(32), 256),
        vec![vector(int(32), 256), vector(int(32), 256)],
        None,
    );
    t.add(
        "avx2.permps",
        SimdKind::Permute,
        VPERMPSYrr,
        256,
        AVX2,
        vector(LlvmType::Float, 256),
        vec![vector(LlvmType::Float, 256), vector(int(32), 256)],
        None,
    );
    // Lanes from anywhere in the whole vector, chosen by the indices of the second operand:
    // AVX-512's, bytes with VBMI, the dwords of 256 bits being AVX2's above. The same from two
    // vectors, the first and the third operand.
    for bits in [128, 256, 512] {
        for (one, two, stem, lane, index, feature) in [
            ("qi", "qi", "B", int(8), int(8), AVX512VBMI),
            ("hi", "hi", "W", int(16), int(16), AVX512BW),
            ("si", "d", "D", int(32), int(32), AVX512F),
            ("sf", "ps", "PS", LlvmType::Float, int(32), AVX512F),
            ("di", "q", "Q", int(64), int(64), AVX512F),
            ("df", "pd", "PD", LlvmType::Double, int(64), AVX512F),
        ] {
            let (data, indices) = (vector(lane, bits), vector(index, bits));
            t.add_evex(
                &format!("avx512.vpermi2var.{two}.{bits}"),
                SimdKind::TwoTables,
                (&format!("VPERMT2{stem}"), "rr"),
                bits,
                feature,
                data.clone(),
                vec![data.clone(), indices.clone(), data.clone()],
            );
            if matches!(stem, "B" | "W")
                || bits == 512
                || (bits == 256 && matches!(stem, "Q" | "PD"))
            {
                t.add_evex(
                    &format!("avx512.permvar.{one}.{bits}"),
                    SimdKind::Permute,
                    (&format!("VPERM{stem}"), "rr"),
                    bits,
                    feature,
                    data.clone(),
                    vec![data, indices],
                );
            }
        }
    }
    // BF16: `float` lanes to `bfloat` ones, of one vector and of two, the second's in the lower
    // half, and sums of products of pairs of them.
    for bits in [128, 256, 512] {
        let floats = vector(LlvmType::Float, bits);
        let bfloats = lanes(LlvmType::BFloat, u64::from(bits / 16));
        // Either spelling of 256 bits; the masked one of 128 (`x86/masked_conversions.rs`)
        // becomes the first.
        for (name, widths) in [
            (format!("vcvtneps2bf16{bits}"), [128, 256]),
            (format!("avx512bf16.cvtneps2bf16.{bits}"), [256, 512]),
        ] {
            if widths.contains(&bits) {
                t.add_evex(
                    &name,
                    SimdKind::Convert,
                    ("VCVTNEPS2BF16", "rr"),
                    bits,
                    AVX512BF16,
                    lanes(LlvmType::BFloat, u64::from(bits / 32).max(8)),
                    vec![floats.clone()],
                );
            }
        }
        t.add_evex(
            &format!("avx512bf16.cvtne2ps2bf16.{bits}"),
            SimdKind::Direct,
            ("VCVTNE2PS2BF16", "rr"),
            bits,
            AVX512BF16,
            bfloats.clone(),
            vec![floats.clone(), floats.clone()],
        );
        t.add_evex(
            &format!("avx512bf16.dpbf16ps.{bits}"),
            SimdKind::Direct,
            ("VDPBF16PS", "r"),
            bits,
            AVX512BF16,
            floats.clone(),
            vec![floats, bfloats.clone(), bfloats],
        );
    }
    // Bytes of each qword of the second operand from the bit offsets the first gives:
    // `vpmultishiftqb`, which needs VBMI. The EVEX instruction of 128 bits, whose ZMM form
    // selection takes.
    t.add(
        "avx512.pmultishift.qb.512",
        SimdKind::Binary,
        VPMULTISHIFTQBZ128rr,
        512,
        AVX512VBMI,
        vector(int(8), 512),
        vec![vector(int(8), 512), vector(int(8), 512)],
        None,
    );
    for bits in [128, 256] {
        let data = vector(int(8), bits);
        t.add_evex(
            &format!("avx512.pmultishift.qb.{bits}"),
            SimdKind::Direct,
            ("VPMULTISHIFTQB", "rr"),
            bits,
            AVX512VBMI,
            data.clone(),
            vec![data.clone(), data],
        );
    }
    for bits in [128, 256, 512] {
        // Add the low or high half of each 52-bit product to the first input.
        for half in ["l", "h"] {
            let data = vector(int(64), bits);
            t.add_evex(
                &format!("avx512.vpmadd52{half}.uq.{bits}"),
                SimdKind::Direct,
                (&format!("VPMADD52{}UQ", half.to_uppercase()), "r"),
                bits,
                AVX512IFMA,
                data.clone(),
                vec![data; 3],
            );
        }
        for letter in ["d", "q"] {
            let data = vector(element(letter), bits);
            t.add_evex(
                &format!("avx512.conflict.{letter}.{bits}"),
                SimdKind::Direct,
                (&format!("VPCONFLICT{}", letter.to_uppercase()), "rr"),
                bits,
                AVX512CD,
                data.clone(),
                vec![data],
            );
        }
    }
    // Shifts of all lanes by one count.
    for (kind, ops) in [
        (
            "psll",
            &[("w", PSLLWrr), ("d", PSLLDrr), ("q", PSLLQrr)][..],
        ),
        (
            "psrl",
            &[("w", PSRLWrr), ("d", PSRLDrr), ("q", PSRLQrr)][..],
        ),
        ("psra", &[("w", PSRAWrr), ("d", PSRADrr)][..]),
    ] {
        for &(letter, op) in ops {
            let e = element(letter);
            for (bits, prefix, feature) in [(128, "sse2", SSE2), (256, "avx2", AVX2)] {
                let data = vector(e.clone(), bits);
                t.add(
                    &format!("{prefix}.{kind}.{letter}"),
                    SimdKind::Shift,
                    op,
                    bits,
                    feature,
                    data.clone(),
                    vec![data.clone(), vector(e.clone(), 128)],
                    None,
                );
                t.add(
                    &format!("{prefix}.{kind}i.{letter}"),
                    SimdKind::ShiftImmediate,
                    op,
                    bits,
                    feature,
                    data.clone(),
                    vec![data, int(32)],
                    None,
                );
            }
        }
    }
    // Variable blends of floating-point lanes; `pblendvb` is a target instruction of its own.
    for (precision, op) in [("ps", BLENDVPSrr0), ("pd", BLENDVPDrr0)] {
        for (bits, name, feature) in [
            (128, format!("sse41.blendv{precision}"), SSE41),
            (256, format!("avx.blendv.{precision}.256"), AVX),
        ] {
            let data = vector(element(precision), bits);
            t.add(
                &name,
                SimdKind::Blend,
                op,
                bits,
                feature,
                data.clone(),
                vec![data.clone(), data.clone(), data],
                None,
            );
        }
    }
    // Bit tests into flags.
    for (test, condition) in [
        ("testz", CondCode::EQUAL),
        ("testc", CondCode::BELOW),
        ("testnzc", CondCode::ABOVE),
    ] {
        for (bits, name, feature) in [
            (128, format!("sse41.p{test}"), SSE41),
            (256, format!("avx.p{test}.256"), AVX),
        ] {
            let data = vector(int(64), bits);
            t.add(
                &name,
                SimdKind::Test,
                PTESTrr,
                bits,
                feature,
                int(32),
                vec![data.clone(), data],
                Some(condition),
            );
        }
        for (precision, op) in [("ps", VTESTPSrr), ("pd", VTESTPDrr)] {
            for (bits, suffix) in [(128, ""), (256, ".256")] {
                let data = vector(element(precision), bits);
                t.add(
                    &format!("avx.v{test}.{precision}{suffix}"),
                    SimdKind::Test,
                    op,
                    bits,
                    AVX,
                    int(32),
                    vec![data.clone(), data],
                    Some(condition),
                );
            }
        }
    }
    // The AVX-512 forms of those that work within 128-bit lanes: bytes and words need BW.
    for stem in ["packsswb", "packssdw", "packuswb", "packusdw"] {
        t.zmm(
            &format!("avx512.{stem}.512"),
            &format!("avx2.{stem}"),
            AVX512BW,
        );
    }
    t.zmm("avx512.pshuf.b.512", "avx2.pshuf.b", AVX512BW);
    t.zmm("avx512.pmaddubs.w.512", "avx2.pmadd.ub.sw", AVX512BW);
    t.zmm("avx512.psad.bw.512", "avx2.psad.bw", AVX512BW);
    t.zmm("avx512.pmul.hr.sw.512", "avx2.pmul.hr.sw", AVX512BW);
    t.zmm("avx512.pavg.b.512", "avx2.pavg.b", AVX512BW);
    t.zmm("avx512.pavg.w.512", "avx2.pavg.w", AVX512BW);
    for kind in ["psllv", "psrlv"] {
        for letter in ["d", "q"] {
            t.zmm(
                &format!("avx512.{kind}.{letter}.512"),
                &format!("avx2.{kind}.{letter}.256"),
                AVX512F,
            );
        }
    }
    t.zmm("avx512.psrav.d.512", "avx2.psrav.d.256", AVX512F);
    for precision in ["ps", "pd"] {
        t.zmm(
            &format!("avx512.vpermilvar.{precision}.512"),
            &format!("avx.vpermilvar.{precision}.256"),
            AVX512F,
        );
    }
    t
}

fn double(ty: &LlvmType) -> LlvmType {
    let LlvmType::Vector {
        count,
        scalable,
        element,
    } = ty
    else {
        unreachable!("a vector type");
    };
    LlvmType::Vector {
        count: count * 2,
        scalable: *scalable,
        element: element.clone(),
    }
}

impl Table {
    /// The 512-bit intrinsic `name` of the instruction of the 256-bit `narrower`, with twice its
    /// lanes: one that works within 128-bit lanes.
    fn zmm(&mut self, name: &str, narrower: &str, feature: FeatureName) {
        let half = self.0[&format!("llvm.x86.{narrower}")].clone();
        assert!(half.kind == SimdKind::Binary && half.bits == 256);
        self.add_narrowing(
            name,
            half.kind,
            half.op,
            512,
            feature,
            double(&half.result),
            half.arguments.iter().map(double).collect(),
            None,
            Some(narrower),
        );
    }
}

fn op(name: &str) -> Opcode {
    Opcode::by_name(name).unwrap_or_else(|| panic!("the instruction {name}"))
}

fn half_vector(ty: &LlvmType) -> LlvmType {
    let LlvmType::Vector { count, element, .. } = ty else {
        unreachable!("a vector type");
    };
    lanes((**element).clone(), count / 2)
}

fn lane_count(ty: &LlvmType) -> u64 {
    let LlvmType::Vector { count, .. } = ty else {
        unreachable!("a vector type");
    };
    *count
}

impl Table {
    /// The SSE to AVX2 intrinsics of `immintrin.h` that are one instruction each, VEX with AVX.
    fn intrinsics_of_immintrin(&mut self) {
        // Approximate reciprocals and reciprocal square roots of float lanes.
        for (stem, narrow, wide) in [("rcp", RCPPSr, VRCPPSYr), ("rsqrt", RSQRTPSr, VRSQRTPSYr)] {
            self.add(
                &format!("sse.{stem}.ps"),
                SimdKind::Convert,
                narrow,
                128,
                SSE,
                float4(),
                vec![float4()],
                None,
            );
            self.add(
                &format!("avx.{stem}.ps.256"),
                SimdKind::Convert,
                wide,
                256,
                AVX,
                lanes(LlvmType::Float, 8),
                vec![lanes(LlvmType::Float, 8)],
                None,
            );
        }
        // Their scalar forms: lane 0 of the result, the others of the operand.
        for (stem, opcode) in [("rcp", RCPSSr_Int), ("rsqrt", RSQRTSSr_Int)] {
            self.add(
                &format!("sse.{stem}.ss"),
                SimdKind::ScalarUnary,
                opcode,
                128,
                SSE,
                float4(),
                vec![float4()],
                None,
            );
        }
        // Lane conversions in the current rounding mode or truncating, the x86 indefinite
        // integer on overflow.
        for (name, opcode, bits, feature, result, source) in [
            (
                "sse2.cvtpd2dq",
                CVTPD2DQrr,
                128,
                SSE2,
                lanes(int(32), 4),
                double2(),
            ),
            (
                "sse2.cvttpd2dq",
                CVTTPD2DQrr,
                128,
                SSE2,
                lanes(int(32), 4),
                double2(),
            ),
            (
                "sse2.cvttps2dq",
                CVTTPS2DQrr,
                128,
                SSE2,
                lanes(int(32), 4),
                float4(),
            ),
            ("sse2.cvtpd2ps", CVTPD2PSrr, 128, SSE2, float4(), double2()),
            (
                "avx.cvt.pd2dq.256",
                VCVTPD2DQYrr,
                256,
                AVX,
                lanes(int(32), 4),
                lanes(LlvmType::Double, 4),
            ),
            (
                "avx.cvt.pd2.ps.256",
                VCVTPD2PSYrr,
                256,
                AVX,
                float4(),
                lanes(LlvmType::Double, 4),
            ),
            (
                "sse41.phminposuw",
                PHMINPOSUWrr,
                128,
                SSE41,
                lanes(int(16), 8),
                lanes(int(16), 8),
            ),
        ] {
            self.add(
                name,
                SimdKind::Convert,
                opcode,
                bits,
                feature,
                result,
                vec![source],
                None,
            );
        }
        // Lane 0 to a general-purpose register.
        for (family, feature, source, precision) in [
            ("sse", SSE, float4(), "SS"),
            ("sse2", SSE2, double2(), "SD"),
        ] {
            let p = precision.to_lowercase();
            for truncate in ["", "t"] {
                for (suffix, result) in [("", int(32)), ("64", int(64))] {
                    self.add(
                        &format!("{family}.cvt{truncate}{p}2si{suffix}"),
                        SimdKind::Convert,
                        op(&format!(
                            "CVT{}{precision}2SI{suffix}rr_Int",
                            truncate.to_uppercase()
                        )),
                        128,
                        feature,
                        result,
                        vec![source.clone()],
                        None,
                    );
                }
            }
        }
        // Lane 0 of two operands, the other lanes of the first.
        for (name, opcode, feature, ty, second) in [
            ("sse.max.ss", MAXSSrr_Int, SSE, float4(), float4()),
            ("sse.min.ss", MINSSrr_Int, SSE, float4(), float4()),
            ("sse2.max.sd", MAXSDrr_Int, SSE2, double2(), double2()),
            ("sse2.min.sd", MINSDrr_Int, SSE2, double2(), double2()),
            ("sse2.cvtsd2ss", CVTSD2SSrr_Int, SSE2, float4(), double2()),
        ] {
            self.add(
                name,
                SimdKind::Binary,
                opcode,
                128,
                feature,
                ty.clone(),
                vec![ty, second],
                None,
            );
        }
        // Subtract in even lanes, add in odd ones.
        self.binary(
            "sse3.addsub.ps",
            "avx.addsub.ps.256",
            ADDSUBPSrr,
            SSE3,
            AVX,
            &LlvmType::Float,
            &LlvmType::Float,
        );
        self.binary(
            "sse3.addsub.pd",
            "avx.addsub.pd.256",
            ADDSUBPDrr,
            SSE3,
            AVX,
            &LlvmType::Double,
            &LlvmType::Double,
        );
        // Rounding by an immediate (the round modes of llvm.floor and its kin).
        for (p, narrow, wide) in [
            ("ps", ROUNDPSri, VROUNDPSYri),
            ("pd", ROUNDPDri, VROUNDPDYri),
        ] {
            for (name, bits, opcode, feature) in [
                (format!("sse41.round.{p}"), 128, narrow, SSE41),
                (format!("avx.round.{p}.256"), 256, wide, AVX),
            ] {
                let v = vector(element(p), bits);
                self.add(
                    &name,
                    SimdKind::ConvertImmediate,
                    opcode,
                    bits,
                    feature,
                    v.clone(),
                    vec![v, int(32)],
                    None,
                );
            }
        }
        // a * b - c in the even lanes, a * b + c in the odd ones, rounded once.
        for p in ["ps", "pd"] {
            for (bits, width) in [(128, ""), (256, "Y")] {
                let v = vector(element(p), bits);
                self.add(
                    &format!("fma.vfmaddsub.{p}{}", if bits == 256 { ".256" } else { "" }),
                    SimdKind::Direct,
                    op(&format!("VFMADDSUB213{}{width}r", p.to_uppercase())),
                    bits,
                    FMA,
                    v.clone(),
                    vec![v.clone(), v.clone(), v],
                    None,
                );
            }
        }
        // Two operands and an immediate: scalar rounding, dot products, sums of absolute
        // differences, scalar compares (whose immediate is a predicate).
        for (name, opcode, bits, feature, result, source, immediate, narrower) in [
            (
                "sse41.round.ss",
                ROUNDSSri_Int,
                128,
                SSE41,
                float4(),
                float4(),
                int(32),
                None,
            ),
            (
                "sse41.round.sd",
                ROUNDSDri_Int,
                128,
                SSE41,
                double2(),
                double2(),
                int(32),
                None,
            ),
            (
                "sse41.dpps",
                DPPSrri,
                128,
                SSE41,
                float4(),
                float4(),
                int(8),
                None,
            ),
            (
                "sse41.dppd",
                DPPDrri,
                128,
                SSE41,
                double2(),
                double2(),
                int(8),
                None,
            ),
            (
                "avx.dp.ps.256",
                DPPSrri,
                256,
                AVX,
                lanes(LlvmType::Float, 8),
                lanes(LlvmType::Float, 8),
                int(8),
                Some("sse41.dpps"),
            ),
            (
                "sse41.mpsadbw",
                MPSADBWrri,
                128,
                SSE41,
                lanes(int(16), 8),
                lanes(int(8), 16),
                int(8),
                None,
            ),
            (
                "avx2.mpsadbw",
                MPSADBWrri,
                256,
                AVX2,
                lanes(int(16), 16),
                lanes(int(8), 32),
                int(8),
                Some("sse41.mpsadbw"),
            ),
            (
                "sse.cmp.ss",
                CMPSSrri_Int,
                128,
                SSE,
                float4(),
                float4(),
                int(8),
                None,
            ),
            (
                "sse2.cmp.sd",
                CMPSDrri_Int,
                128,
                SSE2,
                double2(),
                double2(),
                int(8),
                None,
            ),
        ] {
            self.add_narrowing(
                name,
                SimdKind::BinaryImmediate,
                opcode,
                bits,
                feature,
                result,
                vec![source.clone(), source, immediate],
                None,
                narrower,
            );
        }
    }

    /// The 512-bit shifts by a common count, minima and maxima, the masked operations with their
    /// rounding controls, and the dot products of bytes and words.
    fn evex_intrinsics(&mut self) {
        // EVEX packed shifts with a common count, either in an XMM register or an immediate. Qword
        // arithmetic right shift has no VEX form.
        for (kind, forms) in [
            ("psll", [VPSLLWZrr, VPSLLDZrr, VPSLLQZrr]),
            ("psrl", [VPSRLWZrr, VPSRLDZrr, VPSRLQZrr]),
            ("psra", [VPSRAWZrr, VPSRADZrr, VPSRAQZrr]),
        ] {
            for (letter, opcode) in ["w", "d", "q"].into_iter().zip(forms) {
                let data = vector(element(letter), 512);
                let feature = if letter == "w" { AVX512BW } else { AVX512F };
                for (suffix, kind_of, count) in [
                    ("", SimdKind::Shift, vector(element(letter), 128)),
                    ("i", SimdKind::ShiftImmediate, int(32)),
                ] {
                    self.add(
                        &format!("avx512.{kind}{suffix}.{letter}.512"),
                        kind_of,
                        opcode,
                        512,
                        feature,
                        data.clone(),
                        vec![data.clone(), count],
                        None,
                    );
                }
            }
        }
        for stem in ["max", "min"] {
            for p in ["ps", "pd", "ph"] {
                let data = vector(element(p), 512);
                let (family, feature) = if p == "ph" {
                    ("avx512fp16", AVX512FP16)
                } else {
                    ("avx512", AVX512F)
                };
                let name = format!("V{}{}", stem.to_uppercase(), p.to_uppercase());
                self.add(
                    &format!("{family}.{stem}.{p}.512"),
                    SimdKind::Rounded,
                    op(&format!("{name}Zrr")),
                    512,
                    feature,
                    data.clone(),
                    vec![data.clone(), data, int(32)],
                    None,
                );
            }
            for bits in [128, 256] {
                let data = vector(LlvmType::Half, bits);
                self.add_evex(
                    &format!("avx512fp16.{stem}.ph.{bits}"),
                    SimdKind::Direct,
                    (&format!("V{}PH", stem.to_uppercase()), "rr"),
                    bits,
                    AVX512FP16,
                    data.clone(),
                    vec![data.clone(), data],
                );
            }
        }
        // Operations under a write mask, `(sources..., [immediate], pass-through, mask[, rounding])`:
        // the instruction, the operands of its plain register form, the lanes of sources and
        // result, whether there is a rounding at 512 bits, the feature, and the widths.
        let (half, float, double) = (LlvmType::Half, LlvmType::Float, LlvmType::Double);
        let all = &[128, 256, 512][..];
        let wide = &[512][..];
        for (name, stem, operands, source, result, rounding, feature, widths) in [
            (
                "rndscale.ps",
                "VRNDSCALEPS",
                "rri",
                &float,
                &float,
                true,
                AVX512F,
                all,
            ),
            (
                "rndscale.pd",
                "VRNDSCALEPD",
                "rri",
                &double,
                &double,
                true,
                AVX512F,
                all,
            ),
            (
                "rndscale.ph",
                "VRNDSCALEPH",
                "rri",
                &half,
                &half,
                true,
                AVX512FP16,
                wide,
            ),
            (
                "getexp.ps",
                "VGETEXPPS",
                "r",
                &float,
                &float,
                true,
                AVX512F,
                all,
            ),
            (
                "getexp.pd",
                "VGETEXPPD",
                "r",
                &double,
                &double,
                true,
                AVX512F,
                all,
            ),
            (
                "getmant.ps",
                "VGETMANTPS",
                "rri",
                &float,
                &float,
                true,
                AVX512F,
                all,
            ),
            (
                "getmant.pd",
                "VGETMANTPD",
                "rri",
                &double,
                &double,
                true,
                AVX512F,
                all,
            ),
            (
                "reduce.ps",
                "VREDUCEPS",
                "rri",
                &float,
                &float,
                true,
                AVX512DQ,
                all,
            ),
            (
                "reduce.pd",
                "VREDUCEPD",
                "rri",
                &double,
                &double,
                true,
                AVX512DQ,
                all,
            ),
            (
                "range.ps", "VRANGEPS", "rri", &float, &float, true, AVX512DQ, all,
            ),
            (
                "range.pd", "VRANGEPD", "rri", &double, &double, true, AVX512DQ, all,
            ),
            (
                "scalef.ps",
                "VSCALEFPS",
                "rr",
                &float,
                &float,
                true,
                AVX512F,
                all,
            ),
            (
                "scalef.pd",
                "VSCALEFPD",
                "rr",
                &double,
                &double,
                true,
                AVX512F,
                all,
            ),
            (
                "scalef.ph",
                "VSCALEFPH",
                "rr",
                &half,
                &half,
                true,
                AVX512FP16,
                wide,
            ),
            (
                "vcvtps2ph",
                "VCVTPS2PH",
                "rr",
                &float,
                &int(16),
                false,
                AVX512F,
                all,
            ),
            (
                "pmovs.db",
                "VPMOVSDB",
                "rr",
                &int(32),
                &int(8),
                false,
                AVX512F,
                wide,
            ),
            (
                "vcvtph2psx",
                "VCVTPH2PSX",
                "rr",
                &half,
                &float,
                true,
                AVX512FP16,
                wide,
            ),
            (
                "vcvtps2phx",
                "VCVTPS2PHX",
                "rr",
                &float,
                &half,
                true,
                AVX512FP16,
                wide,
            ),
            (
                "rcp.ph", "VRCPPH", "r", &half, &half, false, AVX512FP16, wide,
            ),
            (
                "rsqrt.ph", "VRSQRTPH", "r", &half, &half, false, AVX512FP16, wide,
            ),
        ] {
            let family = if feature == AVX512FP16 {
                "avx512fp16"
            } else {
                "avx512"
            };
            for &bits in widths {
                let count = if name == "vcvtph2psx" {
                    16
                } else {
                    lane_count(&vector(source.clone(), bits))
                };
                let data = lanes(source.clone(), count);
                // VCVTPS2PH of four lanes gives eight, the upper ones zero.
                let packs = name == "vcvtps2ph";
                let out = lanes(result.clone(), if packs { count.max(8) } else { count });
                let mut arguments = vec![data.clone()];
                if name.starts_with("range") || name.starts_with("scale") {
                    arguments.push(data);
                }
                if operands == "rri" || packs {
                    arguments.push(int(32));
                }
                arguments.extend([out.clone(), int(8.max(count as u32))]);
                if rounding && bits == 512 {
                    arguments.push(int(32));
                }
                self.add_evex(
                    &format!("{family}.mask.{name}.{bits}"),
                    SimdKind::MaskedEvex,
                    (stem, operands),
                    bits,
                    feature,
                    out,
                    arguments,
                );
            }
        }
        // Scalar-half min/max carry the upper lanes of the first source.
        for (name, opcode) in [("min", VMINSHZrr_Int), ("max", VMAXSHZrr_Int)] {
            let data = vector(LlvmType::Half, 128);
            self.add(
                &format!("avx512fp16.mask.{name}.sh.round"),
                SimdKind::MaskedEvex,
                opcode,
                128,
                AVX512FP16,
                data.clone(),
                vec![data.clone(), data.clone(), data, int(8), int(32)],
                None,
            );
        }
        self.more_evex_intrinsics();
        // LLVM 21 describes both multiplicands as dword vectors. LLVM 23 describes their byte or
        // word lanes. Both have the same register bits.
        for (name, input, vex) in [
            ("vpdpbusd", 8, [VPDPBUSDrr, VPDPBUSDYrr]),
            ("vpdpbusds", 8, [VPDPBUSDSrr, VPDPBUSDSYrr]),
            ("vpdpwssd", 16, [VPDPWSSDrr, VPDPWSSDYrr]),
            ("vpdpwssds", 16, [VPDPWSSDSrr, VPDPWSSDSYrr]),
        ] {
            let [vex128, vex256] = vex;
            for (bits, vex) in [(128, Some(vex128)), (256, Some(vex256)), (512, None)] {
                let data = vector(int(32), bits);
                let input = vector(int(input), bits);
                let full = format!("avx512.{name}.{bits}");
                self.add_evex(
                    &full,
                    SimdKind::Direct,
                    (&name.to_uppercase(), "rr"),
                    bits,
                    AVX512VNNI,
                    data.clone(),
                    vec![data.clone(), input.clone(), input],
                );
                let intrinsic = self.0.get_mut(&format!("llvm.x86.{full}"));
                let intrinsic = intrinsic.expect("the intrinsic");
                intrinsic.vnni_vex = vex;
                intrinsic.legacy_arguments = Some(vec![data; 3]);
            }
        }
    }

    /// Arithmetic and conversions with explicit rounding. The last argument selects
    /// the current mode or the register form with embedded rounding.
    fn rounded_arithmetic(&mut self) {
        for (p, family, feature) in [
            ("ps", "avx512", AVX512F),
            ("pd", "avx512", AVX512F),
            ("ph", "avx512fp16", AVX512FP16),
        ] {
            let data = vector(element(p), 512);
            for (name, stem, form, arity) in [
                ("add", "ADD", "rr", 2),
                ("sub", "SUB", "rr", 2),
                ("mul", "MUL", "rr", 2),
                ("div", "DIV", "rr", 2),
                ("sqrt", "SQRT", "r", 1),
                ("vfmadd", "FMADD213", "r", 3),
                ("vfmaddsub", "FMADDSUB213", "r", 3),
            ] {
                let mut arguments = vec![data.clone(); arity];
                arguments.push(int(32));
                self.add(
                    &format!("{family}.{name}.{p}.512"),
                    SimdKind::Rounded,
                    op(&format!("V{stem}{}Z{form}", p.to_uppercase())),
                    512,
                    feature,
                    data.clone(),
                    arguments,
                    None,
                );
            }
        }
        for (width, source, p, float, count, feature) in [
            (32, "DQ", "ps", 32, 16, AVX512F),
            (64, "QQ", "ps", 32, 8, AVX512DQ),
            (64, "QQ", "pd", 64, 8, AVX512DQ),
            (16, "W", "ph", 16, 32, AVX512FP16),
            (32, "DQ", "ph", 16, 16, AVX512FP16),
            (64, "QQ", "ph", 16, 8, AVX512FP16),
        ] {
            for (kind, unsigned) in [("sitofp", ""), ("uitofp", "U")] {
                self.add(
                    &format!("avx512.{kind}.round.v{count}f{float}.v{count}i{width}"),
                    SimdKind::Rounded,
                    op(&format!("VCVT{unsigned}{source}2{}Zrr", p.to_uppercase())),
                    512,
                    feature,
                    lanes(element(p), count),
                    vec![lanes(int(width), count), int(32)],
                    None,
                );
            }
        }
    }

    /// VFIXUPIMM, VFPCLASS and the instructions that are EVEX alone: shifts of words by a count in
    /// each lane, and of qwords with the sign, the upper half of word products, and sums of absolute
    /// differences of four bytes at offsets the immediate chooses.
    fn more_evex_intrinsics(&mut self) {
        self.rounded_arithmetic();
        for p in ["ps", "pd"] {
            let big = p.to_uppercase();
            for bits in [128, 256, 512] {
                let data = vector(element(p), bits);
                let mask = int(8.max(lane_count(&data) as u32));
                // Lanes of the second operand, or of the first, or constants, by the class of the
                // second and the table in the third. The first is the pass-through of `mask`;
                // `maskz` gives zeros.
                for family in ["mask", "maskz"] {
                    let table = vector(int(if p == "ps" { 32 } else { 64 }), bits);
                    let mut arguments =
                        vec![data.clone(), data.clone(), table, int(32), mask.clone()];
                    if bits == 512 {
                        arguments.push(int(32));
                    }
                    let name = format!("avx512.{family}.fixupimm.{p}.{bits}");
                    self.add_evex(
                        &name,
                        SimdKind::MaskedEvex,
                        (&format!("VFIXUPIMM{big}"), "rri"),
                        bits,
                        AVX512F,
                        data.clone(),
                        arguments,
                    );
                    let intrinsic = self.0.get_mut(&format!("llvm.x86.{name}"));
                    intrinsic.expect("the intrinsic").zeroes = family == "maskz";
                }
                // The classes of the lanes into a mask register. The intrinsic `avx512.fpclass.*`
                // of `<N x i1>` is a bitcast of this one's integer, which is named as LLVM once
                // did, without the mask it had (`x86/masked_conversions.rs`).
                self.add_evex(
                    &format!("avx512.mask.fpclass.{p}.{bits}"),
                    SimdKind::Classify,
                    (&format!("VFPCLASS{big}"), "ri"),
                    bits,
                    AVX512DQ,
                    mask,
                    vec![data, int(32)],
                );
            }
        }
        for bits in [128, 256, 512] {
            for (name, stem, letter, feature) in [
                ("psllv.w", "VPSLLVW", "w", AVX512BW),
                ("psrlv.w", "VPSRLVW", "w", AVX512BW),
                ("psrav.w", "VPSRAVW", "w", AVX512BW),
                ("psrav.q", "VPSRAVQ", "q", AVX512F),
                ("pmulh.w", "VPMULHW", "w", AVX512BW),
                ("pmulhu.w", "VPMULHUW", "w", AVX512BW),
            ] {
                let product = name.starts_with("pmulh");
                if product && bits != 512 {
                    continue; // SSE2's and AVX2's, in TARGET_INSTRUCTIONS.
                }
                let data = vector(element(letter), bits);
                let full = format!("avx512.{name}.{bits}");
                self.add_evex(
                    &full,
                    SimdKind::Direct,
                    (stem, "rr"),
                    bits,
                    feature,
                    data.clone(),
                    vec![data.clone(), data],
                );
                if bits > 128 && !product {
                    self.set_narrower(&full, &format!("avx512.{name}.{}", bits / 2));
                }
            }
            let full = format!("avx512.dbpsadbw.{bits}");
            let bytes = vector(int(8), bits);
            self.add_evex(
                &full,
                SimdKind::BinaryImmediate,
                ("VDBPSADBW", "rri"),
                bits,
                AVX512BW,
                vector(int(16), bits),
                vec![bytes.clone(), bytes, int(32)],
            );
            if bits > 128 {
                self.set_narrower(&full, &format!("avx512.dbpsadbw.{}", bits / 2));
            }
            if bits < 512 {
                let data = vector(int(64), bits);
                for (suffix, kind, count) in [
                    ("", SimdKind::Shift, vector(int(64), 128)),
                    ("i", SimdKind::ShiftImmediate, int(32)),
                ] {
                    self.add_evex(
                        &format!("avx512.psra{suffix}.q.{bits}"),
                        kind,
                        ("VPSRAQ", "rr"),
                        bits,
                        AVX512F,
                        data.clone(),
                        vec![data.clone(), count],
                    );
                }
            }
        }
    }

    /// Both names without `llvm.x86.`.
    fn set_narrower(&mut self, name: &str, narrower: &str) {
        let intrinsic = self.0.get_mut(&format!("llvm.x86.{name}"));
        intrinsic.expect("the intrinsic").narrower = Some(format!("llvm.x86.{narrower}"));
    }

    /// A masked AVX-512 lane conversion (Python's `_masked`): `(source, passthru, mask[, i32
    /// rounding])`, of `prefix` and `name`.
    #[allow(clippy::too_many_arguments)] // Python's keyword arguments
    fn masked(
        &mut self,
        name: &str,
        opcode: &str,
        bits: u32,
        source: LlvmType,
        result: LlvmType,
        dq: bool,
        rounds: bool,
        prefix: &str,
        narrower: Option<&str>,
    ) {
        let mask = int(8.max(lane_count(&source) as u32));
        let feature = if dq {
            AVX512DQ
        } else if bits < 512 {
            AVX512VL
        } else {
            AVX512F
        };
        let full = format!("{prefix}{name}");
        let mut arguments = vec![source, result.clone(), mask];
        if bits == 512 {
            arguments.push(int(32));
        }
        self.add_narrowing(
            &full,
            SimdKind::Convert,
            op(opcode),
            bits,
            feature,
            result,
            arguments,
            None,
            narrower,
        );
        if rounds {
            self.1.insert(format!("llvm.x86.{full}"));
        }
    }

    /// The masked AVX-512 lane conversions, all lanes of whose result come from the lanes of the
    /// source under the same bit of the mask: `x86/masked_conversions.rs` brings them to all lanes
    /// in the current rounding mode, `(source, passthru, -1[, 4])`, which these select.
    fn masked_conversions(&mut self) {
        const MASK: &str = "avx512.mask.";
        for bits in [128, 256, 512] {
            let w = match bits {
                128 => "Z128",
                256 => "Z256",
                _ => "Z",
            };
            let floats = vector(LlvmType::Float, bits);
            let doubles = vector(LlvmType::Double, bits);
            for t in ["", "t"] {
                let big = t.to_uppercase();
                // float to u32 lanes, double to i64 and u64 lanes, of one width.
                self.masked(
                    &format!("cvt{t}ps2udq.{bits}"),
                    &format!("VCVT{big}PS2UDQ{w}rr"),
                    bits,
                    floats.clone(),
                    vector(int(32), bits),
                    false,
                    t.is_empty(),
                    MASK,
                    None,
                );
                for u in ["", "u"] {
                    self.masked(
                        &format!("cvt{t}pd2{u}qq.{bits}"),
                        &format!("VCVT{big}PD2{}QQ{w}rr", u.to_uppercase()),
                        bits,
                        doubles.clone(),
                        vector(int(64), bits),
                        true,
                        t.is_empty(),
                        MASK,
                        None,
                    );
                }
                if bits >= 256 {
                    // Half as many float lanes to i64 and u64, double to u32.
                    let half = vector(LlvmType::Float, bits / 2);
                    for u in ["", "u"] {
                        self.masked(
                            &format!("cvt{t}ps2{u}qq.{bits}"),
                            &format!("VCVT{big}PS2{}QQ{w}rr", u.to_uppercase()),
                            bits,
                            half.clone(),
                            vector(int(64), bits),
                            true,
                            t.is_empty(),
                            MASK,
                            None,
                        );
                    }
                    self.masked(
                        &format!("cvt{t}pd2udq.{bits}"),
                        &format!("VCVT{big}PD2UDQ{w}rr"),
                        bits,
                        doubles.clone(),
                        lanes(int(32), lane_count(&doubles)),
                        false,
                        t.is_empty(),
                        MASK,
                        None,
                    );
                }
            }
            // Approximate reciprocals and reciprocal square roots, 14 bits exact.
            if bits != 512 {
                for stem in ["rcp14", "rsqrt14"] {
                    for (p, ty) in [("ps", &floats), ("pd", &doubles)] {
                        self.masked(
                            &format!("{stem}.{p}.{bits}"),
                            &format!("V{}{}{w}r", stem.to_uppercase(), p.to_uppercase()),
                            bits,
                            ty.clone(),
                            ty.clone(),
                            false,
                            false,
                            "avx512.",
                            None,
                        );
                    }
                }
            }
        }
        for stem in ["rcp14", "rsqrt14"] {
            for p in ["ps", "pd"] {
                let v = vector(element(p), 512);
                self.add(
                    &format!("avx512.{stem}.{p}.512"),
                    SimdKind::Convert,
                    op(&format!("V{}{}Zr", stem.to_uppercase(), p.to_uppercase())),
                    512,
                    AVX512F,
                    v.clone(),
                    vec![v.clone(), v.clone(), int(8.max(lane_count(&v) as u32))],
                    None,
                );
            }
        }
        // The 512-bit conversions of the SSE2 and AVX ones.
        self.masked(
            "cvttps2dq.512",
            "VCVTTPS2DQZrr",
            512,
            lanes(LlvmType::Float, 16),
            lanes(int(32), 16),
            false,
            false,
            MASK,
            Some("avx.cvtt.ps2dq.256"),
        );
        for t in ["", "t"] {
            self.masked(
                &format!("cvt{t}pd2dq.512"),
                &format!("VCVT{}PD2DQZrr", t.to_uppercase()),
                512,
                lanes(LlvmType::Double, 8),
                lanes(int(32), 8),
                false,
                t.is_empty(),
                MASK,
                Some(&format!("avx.cvt{t}.pd2dq.256")),
            );
        }
        self.masked(
            "cvtpd2ps.512",
            "VCVTPD2PSZrr",
            512,
            lanes(LlvmType::Double, 8),
            lanes(LlvmType::Float, 8),
            false,
            false,
            MASK,
            Some("avx.cvt.pd2.ps.256"),
        );
        self.masked(
            "cvtps2pd.512",
            "VCVTPS2PDZrr",
            512,
            lanes(LlvmType::Float, 8),
            lanes(LlvmType::Double, 8),
            false,
            false,
            MASK,
            None,
        );
        self.truncations();
        // Each masked conversion splits into the one of half its width on the halves of its
        // source and pass-through, where there is one (`x86/wide_intrinsics.rs`).
        let mut narrowed = Vec::new();
        for (name, intrinsic) in &self.0 {
            if !name.starts_with("llvm.x86.avx512.")
                || intrinsic.narrower.is_some()
                || intrinsic.kind != SimdKind::Convert
                || intrinsic.arguments.len() < 3
            {
                continue;
            }
            let candidate_name = if intrinsic.bits == 512 {
                name.replace(".512", ".256")
            } else {
                name.replace(".256", ".128")
            };
            let Some(candidate) = self.0.get(&candidate_name) else {
                continue;
            };
            if candidate.result == half_vector(&intrinsic.result)
                && candidate.arguments.len() >= 2
                && candidate.arguments[..2]
                    == [
                        half_vector(&intrinsic.arguments[0]),
                        half_vector(&intrinsic.arguments[1]),
                    ]
            {
                let narrower = if intrinsic.bits == 256 {
                    name.replace(".512", ".256").replace(".256", ".128")
                } else {
                    name.replace(".512", ".256")
                };
                narrowed.push((name.clone(), narrower));
            }
        }
        for (name, narrower) in narrowed {
            self.0.get_mut(&name).expect("the intrinsic").narrower = Some(narrower);
        }
    }
}

impl Table {
    /// Truncations, also with signed or unsigned saturation. The lanes of a 128-bit result above
    /// those of the source are zero, whatever the mask.
    fn truncations(&mut self) {
        for kind in ["", "s", "us"] {
            for (from, to) in [
                ("q", "b"),
                ("q", "w"),
                ("q", "d"),
                ("d", "b"),
                ("d", "w"),
                ("w", "b"),
            ] {
                for bits in [128, 256, 512] {
                    let source = vector(element(from), bits);
                    let count = lane_count(&source);
                    let least = lane_count(&vector(element(to), 128));
                    let result = lanes(element(to), count.max(least));
                    let mask = int(8.max(count as u32));
                    let stem = format!(
                        "VPMOV{}{}{}",
                        kind.to_uppercase(),
                        from.to_uppercase(),
                        to.to_uppercase()
                    );
                    self.add_evex(
                        &format!("avx512.mask.pmov{kind}.{from}{to}.{bits}"),
                        SimdKind::Convert,
                        (&stem, "rr"),
                        bits,
                        if from == "w" { AVX512BW } else { AVX512F },
                        result.clone(),
                        vec![source, result, mask],
                    );
                }
            }
        }
    }

    /// Galois field products and affine transforms of bytes, eight to a qword.
    fn galois_fields(&mut self) {
        for (bits, spelling, besides) in [
            (128, "gfni", None),
            (256, "gfni and avx", Some(FeatureAVX)),
            (512, "gfni and avx512f", Some(FeatureAVX512)),
        ] {
            let v = vector(int(8), bits);
            for (stem, op, immediate) in [
                ("vgf2p8mulb", GF2P8MULBrr, false),
                ("vgf2p8affineqb", GF2P8AFFINEQBrri, true),
                ("vgf2p8affineinvqb", GF2P8AFFINEINVQBrri, true),
            ] {
                let mut arguments = vec![v.clone(), v.clone()];
                let mut kind = SimdKind::Binary;
                if immediate {
                    arguments.push(int(8));
                    kind = SimdKind::BinaryImmediate;
                }
                let name = format!("{stem}.{bits}");
                let narrower = (bits > 128).then(|| format!("{stem}.{}", bits / 2));
                self.add_narrowing(
                    &name,
                    kind,
                    op,
                    bits,
                    (FeatureGFNI, spelling),
                    v.clone(),
                    arguments,
                    None,
                    narrower.as_deref(),
                );
                let intrinsic = self.0.get_mut(&format!("llvm.x86.{name}"));
                intrinsic.expect("the intrinsic").besides = besides;
            }
        }
    }
}

/// The entry of the target intrinsic `name`, if it is one of these.
pub fn simd_intrinsic(name: &str) -> Option<&'static SimdIntrinsic> {
    table().intrinsics.get(name)
}

/// The names of the `Classify` intrinsics.
pub fn classifications() -> Vec<&'static str> {
    crate::x86::gen_tables::folds::CLASSIFICATIONS.to_vec()
}

/// Every intrinsic of the table, in no particular order.
#[cfg(test)]
pub(crate) fn simd_intrinsics() -> impl Iterator<Item = &'static SimdIntrinsic> {
    table().intrinsics.values()
}

/// The names of the masked AVX-512 conversions: the `Convert` intrinsics with a pass-through and
/// a mask after the source (Python's `_CONVERSIONS` of `x86/isel/masked_conversions.py`).
pub fn masked_conversions() -> Vec<&'static str> {
    crate::x86::gen_tables::folds::MASKED_CONVERSIONS.to_vec()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rewrite_names_match_the_simd_table() {
        let mut classes = Vec::new();
        let mut conversions = Vec::new();
        for (name, intrinsic) in &table().intrinsics {
            if intrinsic.kind == SimdKind::Classify {
                classes.push(name.as_str());
            }
            if intrinsic.kind == SimdKind::Convert && intrinsic.arguments.len() >= 3 {
                conversions.push(name.as_str());
            }
        }
        classes.sort_unstable();
        conversions.sort_unstable();
        assert_eq!(classifications(), classes);
        assert_eq!(masked_conversions(), conversions);
    }

    #[test]
    fn the_table_has_its_522_calls() {
        assert_eq!(build().len(), 522);
        assert_eq!(table().rounds.len(), 17);
        let pack = simd_intrinsic("llvm.x86.avx2.packuswb").unwrap();
        assert_eq!(
            (pack.kind, pack.op, pack.bits),
            (SimdKind::Binary, PACKUSWBrr, 256)
        );
        assert_eq!(pack.result, vector(int(8), 256));
        assert_eq!(pack.arguments, [vector(int(16), 256), vector(int(16), 256)]);
    }
}
