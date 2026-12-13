//! What a module's profile summary calls hot and cold, as LLVM's ProfileSummaryInfo (Python
//! `llvm_analysis/profile_summary.py`).
//!
//! [`profile_thresholds`] reads the `ProfileSummary` module flag (the context-sensitive one first)
//! into the counts that decide: a count of at least `hot` is hot, one of at most `cold` is cold.
//! For
//!
//! ```text
//! !{!"DetailedSummary", !{!{i32 990000, i64 1190, i32 2908},
//!                         !{i32 999999, i64 1, i32 2698}}}
//! ```
//!
//! `hot` is 1190, the smallest count among those that make up 99% of all executions, and `cold` is
//! 1, the smallest among those that make up 99.9999%.
//!
//! A sample profile may undercount a function's entries, so there the calls the function was seen
//! to make count too ([`sampled_calls`]).
use crate::llvm_analysis::branch_probability::{
    COLD_CUTOFF, HOT_CUTOFF, branch_weights, metadata_int, profile_count_at_cutoff,
    profile_summary, tuple_of, tuple_operands,
};
use crate::llvm_ir::{FunctionId, MetadataValue, Module, Opcode};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ProfileThresholds {
    pub hot: Option<u64>,
    pub cold: Option<u64>,
    /// The profile comes from sampling rather than from instrumentation.
    pub sample: bool,
}

/// The thresholds of `module`'s profile summary, None without one.
pub fn profile_thresholds(module: &Module) -> Option<ProfileThresholds> {
    let summary = profile_summary(module, b"CSProfileSummary")
        .or_else(|| profile_summary(module, b"ProfileSummary"))?;
    let mut hot = profile_count_at_cutoff(module, summary, HOT_CUTOFF);
    let mut cold = profile_count_at_cutoff(module, summary, COLD_CUTOFF);
    // No count is both: ProfileSummaryInfo::computeThresholds().
    if let (Some(hot), Some(cold)) = (&mut hot, &mut cold)
        && hot == cold
    {
        if *cold > 0 {
            *cold -= 1;
        } else {
            *hot += 1;
        }
    }
    let sample = summary.iter().any(|node| {
        matches!(
            tuple_operands(module, node),
            Some([MetadataValue::String(name), MetadataValue::String(value)])
                if **name == *b"ProfileFormat" && **value == *b"SampleProfile"
        )
    });
    Some(ProfileThresholds { hot, cold, sample })
}

/// Sample PGO may count calls in a function with a low entry count.
pub fn sampled_calls(module: &Module, function: FunctionId) -> u128 {
    let mut total: u128 = 0;
    let Ok(function) = module.function(function) else {
        return 0;
    };
    for &block in function.blocks() {
        let Ok(block) = module.block(block) else {
            continue;
        };
        for &instruction in block.instructions() {
            let Ok(data) = module.instruction(instruction) else {
                continue;
            };
            if !matches!(data.opcode, Opcode::Call | Opcode::Invoke) {
                continue;
            }
            if let Some(weights) = branch_weights(module, instruction) {
                total += weights.iter().map(|&w| u128::from(w)).sum::<u128>();
                continue;
            }
            for attachment in data.metadata() {
                if attachment.kind.as_bytes() != b"prof" {
                    continue;
                }
                let Some(operands) = tuple_of(module, attachment.node) else {
                    continue;
                };
                if operands.len() <= 3 {
                    continue;
                }
                if let MetadataValue::String(name) = &operands[0]
                    && **name == *b"VP"
                    && let Some(count) = metadata_int(module, &operands[2])
                {
                    let masked = count & num_bigint::BigInt::from(u64::MAX);
                    total += u128::from(u64::try_from(masked).unwrap_or(0));
                }
            }
        }
    }
    total
}
