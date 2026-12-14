//! The AVX-512 scatter intrinsics: their shapes and instructions (Python's
//! `x86/isel/scatter_intrinsics.py`).
//!
//! `llvm.x86.avx512.mask.scatter.dps.512(base, mask, index, data, scale)` stores lane `i` of `data`
//! to `base + sext(index[i]) * scale` where lane `i` of the `<N x i1>` mask is set, lane 0 first:
//! `vscatterdps` under a mask register, which the instruction clears. The names say the index lanes
//! (`d`, `q`) and the data lanes (`s`, `d` floating-point, `i`, `q` integers) of 512 bits for the
//! wider of the two; those below 512 bits are `scattersiv4.df`, dword indices (`siv`, qword ones are
//! `div`) and data of two `double` (`df`, `sf`, `di`, `si`). The narrower of index and data has more
//! lanes than are stored where it fills 128 bits: the low ones count.
//!
//! The call stays as it is through vector legalization, which gives its graph pieces that hold the
//! index and the data (`intrinsic_needs()` in `x86/vector_zmm.rs`). Its mask becomes integer lanes
//! (`MaskTarget::mask_argument()`), whose sign bits selection moves to the mask register.
use super::features::{FeatureAVX512, FeatureBWI, FeatureDQI, FeatureVLX};
use super::instructions::Opcode;
use super::policy::X86Policy;
use crate::ir::OperationId;
use crate::isel::rewrite::{RewriteContext, matchers};
use crate::mir::{Context, GenericOp, LlvmType, Type};

/// The argument that is the mask.
pub const MASK_INDEX: usize = 1;

const PREFIX: &str = "llvm.x86.avx512.mask.scatter";

/// A scatter of `lanes` lanes: the instruction, the vectors the intrinsic takes, and the bits of the
/// wider lanes, which with `lanes` are the register's.
#[derive(Clone, Debug)]
pub struct ScatterIntrinsic {
    pub op: Opcode,
    pub lanes: u32,
    pub index: LlvmType,
    pub data: LlvmType,
    pub wide: u32,
}

impl ScatterIntrinsic {
    pub fn bits(&self) -> u32 {
        self.lanes * self.wide
    }
}

fn vector(element: LlvmType, count: u32) -> LlvmType {
    LlvmType::Vector {
        count: u64::from(count),
        scalable: false,
        element: Box::new(element),
    }
}

/// The scatter of `bits` bits with indices of `index_bits` and data lanes `data`.
fn scatter(index_bits: u32, data: char, bits: u32) -> ScatterIntrinsic {
    let (packed, letters, element, data_bits) = match data {
        's' => ("V", "PS", LlvmType::Float, 32),
        'i' => ("VP", "D", LlvmType::Integer(32), 32),
        'd' => ("V", "PD", LlvmType::Double, 64),
        _ => ("VP", "Q", LlvmType::Integer(64), 64),
    };
    let wide = index_bits.max(data_bits);
    let lanes = bits / wide;
    let index_letter = if index_bits == 32 { "D" } else { "Q" };
    let width = match bits {
        128 => "Z128",
        256 => "Z256",
        _ => "Z",
    };
    let name = format!("{packed}SCATTER{index_letter}{letters}{width}mr");
    ScatterIntrinsic {
        op: Opcode::by_name(&name).expect("a scatter instruction"),
        lanes,
        index: vector(LlvmType::Integer(index_bits), lanes.max(128 / index_bits)),
        data: vector(element, lanes.max(128 / data_bits)),
        wide,
    }
}

/// The shape of the scatter intrinsic `name` (Python's `SCATTER_INTRINSICS`).
fn shape(name: &str) -> Option<ScatterIntrinsic> {
    let rest = name.strip_prefix(PREFIX)?;
    if let Some(rest) = rest.strip_prefix('.') {
        let mut letters = rest.strip_suffix(".512")?.chars();
        let index_bits = match letters.next()? {
            'd' => 32,
            'q' => 64,
            _ => return None,
        };
        let data = (letters.next()? == 'p').then(|| letters.next()).flatten()?;
        return (letters.next().is_none() && "sidq".contains(data))
            .then(|| scatter(index_bits, data, 512));
    }
    let (index_bits, rest) = match rest.strip_prefix("siv") {
        Some(rest) => (32, rest),
        None => (64, rest.strip_prefix("div")?),
    };
    let (count, short) = rest.split_once('.')?;
    let (data, data_bits) = match short {
        "sf" => ('s', 32),
        "si" => ('i', 32),
        "df" => ('d', 64),
        "di" => ('q', 64),
        _ => return None,
    };
    // The lanes of a register of the narrower kind name it.
    [128, 256]
        .into_iter()
        .find(|bits| count == (bits / data_bits).to_string())
        .map(|bits| scatter(index_bits, data, bits))
}

/// The shape of `call` if it is a scatter intrinsic, else none.
pub fn scatter_intrinsic(context: &Context, call: OperationId) -> Option<ScatterIntrinsic> {
    if context.opcode(call) != GenericOp::BuiltinCall.id() {
        return None;
    }
    shape(&matchers::callee_name(context, call)?)
}

/// Check the signatures of the scatter intrinsics, before their masks become integers, and refuse
/// those whose features are missing.
pub fn require_scatters(cx: &RewriteContext<'_, ()>, policy: &X86Policy) -> Result<(), String> {
    for block in cx.blocks() {
        for &call in cx.context.block(block).operations() {
            let Some(scatter) = scatter_intrinsic(cx.context, call) else {
                continue;
            };
            let name = cx.callee_name(call).unwrap_or_default();
            let expected = LlvmType::Function {
                result: Box::new(LlvmType::Void),
                parameters: vec![
                    LlvmType::Pointer { address_space: 0 },
                    vector(LlvmType::Integer(1), scatter.lanes),
                    scatter.index.clone(),
                    scatter.data.clone(),
                    LlvmType::Integer(32),
                ],
                variadic: false,
            };
            let function_type =
                match matchers::call_view(cx.context, call).map(|view| view.function_type) {
                    Some(Type::Llvm(text)) => Some(LlvmType::from_mir_text(text)),
                    _ => None,
                };
            if function_type != Some(expected) {
                return Err(format!("Invalid signature for {name}"));
            }
            let arguments = cx.call_arguments(call);
            if !matchers::int_constant(cx.context, arguments[4])
                .is_some_and(|scale| [1, 2, 4, 8].iter().any(|&s| *scale == s.into()))
            {
                return Err(format!("{name} needs a constant scale of 1, 2, 4 or 8"));
            }
            let has = |feature| policy.features.contains(feature);
            if !has(FeatureAVX512) {
                return Err(format!("{name} requires the avx512f target feature"));
            }
            if scatter.bits() < 512 && !has(FeatureVLX) {
                return Err(format!("{name} requires the avx512vl target feature"));
            }
            // What moves a vector's sign bits into a mask register (`zmm_mask_lanes()` in
            // `x86/vector_zmm.rs`).
            let constant =
                matchers::matches(cx.context, arguments[MASK_INDEX], &[GenericOp::Constant]);
            let moves = has(FeatureBWI) && has(FeatureDQI);
            if !constant && !moves {
                return Err(format!(
                    "{name} under a variable mask requires the avx512bw and avx512dq target \
                     features"
                ));
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_scatter_has_its_instruction() {
        let name = |name: &str| shape(&format!("{PREFIX}{name}")).map(|s| s.op.name());
        assert_eq!(name(".dps.512"), Some("VSCATTERDPSZmr"));
        assert_eq!(name("div8.si"), Some("VPSCATTERQDZ256mr"));
        assert_eq!(name("siv2.df"), Some("VSCATTERDPDZ128mr"));
        assert_eq!(name("siv8.df"), None);
        assert_eq!(name(".dpx.512"), None);
        for index in ["siv", "div"] {
            for (count, data) in [(4, "sf"), (8, "si"), (2, "df"), (4, "di")] {
                assert!(name(&format!("{index}{count}.{data}")).is_some());
            }
        }
        let wide = shape(&format!("{PREFIX}div8.sf")).unwrap();
        assert_eq!((wide.lanes, wide.bits()), (4, 256));
    }
}
