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
//! - `Permute`: VPERMD and VPERMPS, which take the indices (the intrinsic's second argument)
//!   first.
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
}

/// An intrinsic of `kind`: `op` is the 128-bit instruction, the YMM form of which selection takes
/// for `bits` 256 (VPERMD and VPERMPS are their 256-bit instructions) and its ZMM form for `bits`
/// 512; `condition` is a `Test`'s. `narrower` names the intrinsic of half the width that does on
/// each half what this one does on the whole, for one that works within 128-bit lanes.
#[derive(Clone, Debug)]
pub struct SimdIntrinsic {
    pub kind: SimdKind,
    pub op: Opcode,
    pub bits: u32,
    pub feature: Feature,
    pub spelling: &'static str,
    pub result: LlvmType,
    pub arguments: Vec<LlvmType>,
    pub condition: Option<CondCode>,
    pub narrower: Option<String>,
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
const AVX512VBMI: FeatureName = (FeatureVBMI, "avx512vbmi");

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
        _ => unreachable!("an element letter"),
    }
}

fn vector(element: LlvmType, bits: u32) -> LlvmType {
    let width = match element {
        LlvmType::Integer(width) => width,
        LlvmType::Float => 32,
        _ => 64,
    };
    LlvmType::Vector {
        count: u64::from(bits / width),
        scalable: false,
        element: Box::new(element),
    }
}

struct Table(HashMap<String, SimdIntrinsic>);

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
                spelling: feature.1,
                result,
                arguments,
                condition,
                narrower: narrower.map(|name| format!("llvm.x86.{name}")),
            },
        );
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

fn build() -> HashMap<String, SimdIntrinsic> {
    let mut t = Table(HashMap::default());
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
    t.add(
        "avx.cvt.ps2dq.256",
        SimdKind::Convert,
        VCVTPS2DQYrr,
        256,
        AVX,
        vector(int(32), 256),
        vec![vector(LlvmType::Float, 256)],
        None,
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
        t.add(
            &format!("vcvtph2ps.{bits}"),
            SimdKind::Convert,
            op,
            bits,
            F16C,
            vector(LlvmType::Float, bits),
            vec![vector(int(16), 128)],
            None,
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
    // AVX-512's of 512 bits, bytes with VBMI.
    for (suffix, op, lane, index, feature) in [
        ("qi", VPERMBZrr, int(8), int(8), AVX512VBMI),
        ("hi", VPERMWZrr, int(16), int(16), AVX512BW),
        ("si", VPERMDZrr, int(32), int(32), AVX512F),
        ("sf", VPERMPSZrr, LlvmType::Float, int(32), AVX512F),
        ("di", VPERMQZrr, int(64), int(64), AVX512F),
        ("df", VPERMPDZrr, LlvmType::Double, int(64), AVX512F),
    ] {
        t.add(
            &format!("avx512.permvar.{suffix}.512"),
            SimdKind::Permute,
            op,
            512,
            feature,
            vector(lane.clone(), 512),
            vec![vector(lane, 512), vector(index, 512)],
            None,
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
    t.0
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

/// The entry of the target intrinsic `name`, if it is one of these.
pub fn simd_intrinsic(name: &str) -> Option<&'static SimdIntrinsic> {
    static TABLE: OnceLock<HashMap<String, SimdIntrinsic>> = OnceLock::new();
    TABLE.get_or_init(build).get(name)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_table_has_its_158_calls() {
        assert_eq!(build().len(), 158);
        let pack = simd_intrinsic("llvm.x86.avx2.packuswb").unwrap();
        assert_eq!(
            (pack.kind, pack.op, pack.bits),
            (SimdKind::Binary, PACKUSWBrr, 256)
        );
        assert_eq!(pack.result, vector(int(8), 256));
        assert_eq!(pack.arguments, [vector(int(16), 256), vector(int(16), 256)]);
    }
}
