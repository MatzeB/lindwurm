//! Per-function x86 choices (Python's `x86/policy.py`), the part the ported passes use: the
//! subtarget features and the size attributes, from the function's LLVM attributes.
use super::features::{Features, subtarget_features};
use crate::debuginfo::metadata::module_flag;
use crate::x86::block_layout::LayoutTies;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ObjectFormat {
    Elf,
    MachO,
    Coff,
}

#[derive(Clone, Debug)]
pub struct X86Policy {
    /// The `tune-cpu` the function is tuned for.
    pub tune_cpu: String,
    pub features: Features,
    /// The function's `min-legal-vector-width`: a width above 256 bits lets vector legalization
    /// use ZMM registers also on a CPU tuned to prefer YMM ones ([`zmm_registers`]).
    ///
    /// [`zmm_registers`]: super::vector_policy::zmm_registers
    pub min_legal_vector_width: u64,
    /// The function's `prefer-vector-width`, which overrides the tuning CPU's preference; 0 for
    /// none.
    pub prefer_vector_width: u64,
    /// The function's `warn-stack-size`: a fixed frame of more bytes gives a warning
    /// (`asm_emit/stack_metadata.rs`).
    pub warn_stack_size: Option<u64>,
    /// The bytes between two probes of a stack allocation, `stack-probe-size`, where
    /// `"probe-stack"="inline-asm"` asks for them and `no-stack-arg-probe` does not forbid them
    /// (`STACK_PROBE_FIXED` and `STACK_PROBE_DYNAMIC`).
    pub stack_probe_size: Option<i64>,
    /// Expand constant-size memcmp/bcmp calls; off with `minsize`, as LLVM's ExpandMemCmp.
    pub expand_memcmp: bool,
    /// Calls in tail position may become tail jumps; `"disable-tail-calls"="true"` leaves only
    /// `musttail` ones.
    pub tail_calls: bool,
    /// The registers zeroed in front of returns and tail calls, `"zero-call-used-regs"`
    /// (`x86/zero_call_used_regs.rs`): "skip" for none.
    pub zero_call_used_regs: String,
    /// Late combining may form INC/DEC; not on CPUs where they are slower than ADD/SUB
    /// (`TuningSlowIncDec`), unless the function is optimized for size.
    pub use_inc_dec: bool,
    /// The store budgets of constant-size memory intrinsics expanded inline, LLVM's for x86 (a
    /// copy also needs one load per store); half of it for size.
    pub memory_inline_max_stores: usize,
    pub memset_inline_max_stores: usize,
    /// Turn expensive integer-conditioned FP selects into conditional work; off for size.
    pub select_diamonds: bool,
    /// Expand even long products for constant exponents of llvm.powi.
    pub long_powi_products: bool,
    /// Allow several branches to name the callee of one shared tail jump.
    pub shared_conditional_tails: bool,
    /// Divide 32-bit values by a constant whose magic number needs 33 bits, or a shift in front,
    /// as the high half of a 64-bit `mulx` by that magic number at the top of a register, rather
    /// than `x + 1` (or `x >> k`), a 64-bit `imul` and a shift: where the high half is as quick as
    /// `imul` (tuning CPUs in [`HIGH_MULTIPLY_DIVISION_CPUS`]) and BMI2 is there; not for size.
    pub high_multiply_division: bool,
    /// Lower shift/add factors on serial multiply/xorshift loop chains.
    pub split_serial_multiply: bool,
    /// A compressing store as `vpcompress*` into a register and a masked store of the lanes it
    /// filled, where the form with a memory destination is microcoded (tuning CPUs in
    /// [`COMPRESS_THROUGH_REGISTER_CPUS`]) and BMI2 makes the second mask with one `pext`; not for
    /// size.
    pub compress_through_register: bool,
    /// Extend a ZMM register's lanes to four or eight times their width from an XMM register in
    /// two steps, the first into a YMM register (`vpmovzxbw` and `vpmovzxwd` for `vpmovzxbd`),
    /// where the one 512-bit extension from an XMM register holds a loop up whose loads miss the
    /// cache (tuning CPUs in [`WIDEN_THROUGH_YMM_CPUS`]).
    pub widen_through_ymm: bool,
    /// Scalar loads into xmm16 to xmm31 as `vmovq` or `vmovd` (tuning CPUs in
    /// [`SLOW_SCALAR_EVEX_LOAD_CPUS`]).
    pub integer_scalar_evex_loads: bool,
    /// Order the bodies of innermost one-block loops by earliest start after allocation
    /// (`x86/loop_order.rs`), for tuning CPUs in [`LOOP_LATENCY_ORDER_CPUS`].
    pub loop_latency_order: bool,
    /// Add, multiply and FMA cycles of the tuning CPU, omitted for size.
    pub float_latencies: Option<[u32; 3]>,
    /// Resources occupied by a floating-point add, multiply and fused multiply-add.
    pub float_ports: crate::isel::sum_trees::Ports,
    /// A 64-bit divide of operands not known to fit 32 bits tests at run time whether they do and
    /// divides with DIV32 then (`select/divrem.rs`), as LLVM's BypassSlowDivision does on CPUs
    /// with TuningSlowDivide64, unless the function is optimized for size.
    pub guard_wide_divisions: bool,
    /// Call through a loaded pointer with the load folded in, `call *mem`; off where that slows
    /// the loads and stores of stack slots around it (tuning CPUs in
    /// [`REGISTER_CALL_TARGET_CPUS`]), unless for size.
    pub fold_call_target_loads: bool,
    /// Jump tables for switches; `"no-jump-tables"="true"` turns them off.
    pub jump_tables: bool,
    /// The share of a jump table's range that must be cases, as LLVM's
    /// getMinimumJumpTableDensity(): 10%, or 40% when optimizing for size.
    pub jump_table_density: f64,
    /// The object format, from the target triple.
    pub object_format: ObjectFormat,
    /// Position-independent code that is not for an executable: the module has a "PIC Level"
    /// flag and no "PIE Level". It decides the default TLS models.
    pub shared_library: bool,
    /// `%fs:0` holds the thread pointer itself, so an address relative to it can use the `%fs`
    /// segment: LLVM relies on this for glibc, Android and Fuchsia only.
    pub thread_pointer_segment: bool,
    /// General and local dynamic call through TLS descriptors instead of `__tls_get_addr`: by
    /// default on Fuchsia only.
    pub tls_descriptors: bool,
    /// Explicit ELF static relocation with the small code model (`--relocation-model=static`).
    pub static_relocation: bool,
    /// Keep pointer sums that must be materialized from being folded into addresses (the
    /// `--no-isel-am-protect` option turns it off).
    pub isel_am_protect: bool,
    /// Fold shared pointer sums into latency-critical loads of their block in loops
    /// (`latency_address_folds`); off when optimizing for size.
    pub isel_am_latency_folds: bool,
    /// Load an argument from its incoming stack slot wherever it is needed, rather than once in
    /// the entry in the order of its memory state: the allocator then recreates the value from
    /// that slot and stores it nowhere (`--x86-stack-argument-homes`).
    pub stack_argument_homes: bool,
    /// A comparison against zero may use the flags of the instruction that computed its operand
    /// (`--no-flag-reuse` turns it off).
    pub reuse_flags: bool,
    /// Compare a 16-bit register with a 16-bit immediate as the 32-bit compare of both extended,
    /// which has no length-changing prefix; off with `minsize`.
    pub promote_imm16_compares: bool,
    /// Runtime library calls go through the GOT (the module flag `RtLibUseGOT`).
    pub rtlib_use_got: bool,
    /// Turn CMOV groups of innermost loops into branches where that shortens the loop's
    /// critical path (`--no-cmov-conversion` turns it off).
    pub cmov_conversion: bool,
    /// Before register allocation, copy blocks that return, of at most this many instructions
    /// with the terminator, into their predecessors (0: none).
    pub early_tail_duplication: usize,
    /// Before allocation, in a function with calls, where each copy gets an epilogue: copy a return
    /// only when every predecessor jumping to it runs at least this often per call of the
    /// function. 0 copies regardless, which measured fastest; a threshold trades some of that for
    /// code size.
    pub early_tail_duplication_frame_frequency: f64,
    /// The same after allocation (`x86_duplicate_return_blocks` the second time and
    /// `x86_duplicate_jump_targets`).
    pub tail_duplication: usize,
    /// Copy a lone one-byte return over a taken jump after layout.
    pub bare_return_copies: bool,
    /// After layout, copy a block in a loop that ends in a conditional branch, of at most this
    /// many instructions with the branch, into the predecessors that jump to it and run at least
    /// `branch_tail_share` times as often (`x86_duplicate_branch_tails`). 0 copies nothing.
    pub branch_tail_duplication: usize,
    pub branch_tail_share: f64,
    /// Keep one copy of blocks that emit the same instructions and lead to the same blocks
    /// (`scheduler/block_merging.py`; `--no-merge-blocks` turns it off).
    pub merge_blocks: bool,
    /// Which edge of a branch block layout lets fall through on a frequency tie
    /// (`scheduler/block_layout.py`): the not-taken one, except for the next test of an else-if
    /// ladder on one value.
    pub layout_ties: LayoutTies,
    /// Share the instructions that blocks end in, when there are at least this many, the
    /// terminator included: the blocks that run at most `common_tail_frequency` times per call of
    /// the function jump to the one copy. 0 shares nothing.
    pub common_tails: usize,
    pub common_tail_frequency: f64,
    /// Push spill stores that come before anything else uses the frame in the block setting it
    /// up, moving the frame's SUB below them (`x86/frame.rs`, `setup_stores`).
    pub prologue_spill_pushes: bool,
    /// Maximum share of setup weight returning without a store or loop for a size push.
    /// None keeps the frequency test, 1.0 pushes every eligible save.
    pub size_push_share: Option<f64>,
    /// Push only those stores that keep the frame its size: none whose slot shares its offset
    /// with other objects through stack coloring, and none if alignment would grow the frame.
    /// Off: pushes are worth some stack.
    pub compact_frame: bool,
    /// Unfactor computed-goto dispatches after allocation, when calls and shared landing-register
    /// assignments are fixed; at most this many instructions with the terminator.
    pub indirect_tail_duplication: usize,
    /// Alignment of the function and of loop headers in bytes by the tuning CPU (Python
    /// `_ALIGNMENT_BY_CPU`); 1 for size.
    pub function_alignment: usize,
    /// The proofs and work limits of the memory queries: which stores a load may be moved past or
    /// forwarded across (`isel::memory_disambiguate`).
    pub disambiguation: crate::isel::memory_disambiguate::DisambiguationPolicy,
    pub loop_alignment: usize,
    /// The alignment of an innermost loop of a few instructions, so that it does not straddle a
    /// 64-byte line; 1: as others.
    pub small_loop_alignment: usize,
    /// Keep hot innermost loops within as few 64-byte lines as their bytes need, padding only
    /// where one would cross one more (block layout marks them, emission pads).
    pub line_runs: bool,
    /// The rounds a line run must take per fall-through into it (`mark_line_runs` of block
    /// layout).
    pub line_run_rounds: i64,
    /// Where emission jumps over a line run's padding on a fall-through (`emit_line_run`): 0
    /// wherever it pads, otherwise only where the fetch-line directive may add at least that many
    /// bytes beyond the block's own alignment; a directive that can add none goes. -1, the
    /// default: a row entered by falling through gets no directive and no jump, only its own
    /// alignment, as llc aligns loops.
    pub line_run_entry_jump: i64,
    /// End every block that LLVM ends in `unreachable` with `ud2`, as llc does with
    /// -trap-unreachable. Otherwise only `llvm.trap` emits one, and on Mach-O an `unreachable` not
    /// behind a noreturn call (`regalloc/trap.rs`).
    pub trap_unreachable: bool,
    /// The `"frame-pointer"` attribute; `decide_frame_pointer` turns it into what the function
    /// at hand keeps.
    pub frame_pointer_attribute: FramePointerKind,
    /// The allocator experiments enabled.
    pub regalloc_experiments: Vec<String>,
}

/// The `"frame-pointer"` attribute, as LLVM's TargetOptions reads it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FramePointerKind {
    None,
    /// No frame record, but RBP stays the caller's.
    Reserved,
    /// A frame record in functions that call out; RBP reserved everywhere.
    NonLeaf,
    /// A frame record in functions that call out; RBP reserved only there.
    NonLeafNoReserve,
    All,
}

/// Command-line choices that replace the defaults of a function's policy (Python's
/// `configured_policy`).
#[derive(Clone, Debug, Default)]
pub struct PolicyOverrides {
    pub cmov_conversion: Option<bool>,
    /// `--no-merge-blocks`.
    pub merge_blocks: Option<bool>,
    /// `--layout-ties`.
    pub layout_ties: Option<LayoutTies>,
    /// `-align-loops=N`: loops aligned to N bytes, without line runs, where loops are aligned.
    pub align_loops: Option<usize>,
    /// `--line-run-rounds`, `--line-run-entry-jump`.
    pub line_run_rounds: Option<i64>,
    pub line_run_entry_jump: Option<i64>,
    /// `-trap-unreachable`.
    pub trap_unreachable: bool,
    /// `--common-tails`, `--common-tail-frequency`.
    pub common_tails: Option<usize>,
    pub common_tail_frequency: Option<f64>,
    /// `--no-prologue-spill-pushes`, `--compact-frame`.
    pub prologue_spill_pushes: Option<bool>,
    pub compact_frame: Option<bool>,
    pub early_tail_duplication: Option<usize>,
    /// `--early-tail-duplication-frame-frequency`.
    pub early_tail_duplication_frame_frequency: Option<f64>,
    /// `--no-select-diamonds`: Some(false) keeps selects branchless.
    pub select_diamonds: Option<bool>,
    /// `--no-place-fold`: the load folds after placement (`PLACE_FOLDS`) not to make.
    pub disabled_place_folds: Vec<String>,
    /// `--fp80-stack-regions` / `--no-fp80-stack-regions` (default on): retain profitable shared
    /// extended values on the x87 stack.
    pub fp80_stack_regions: Option<bool>,
    pub tail_duplication: Option<usize>,
    /// `--branch-tail-duplication`.
    pub branch_tail_duplication: Option<usize>,
    /// `--scheduler`: whether the pressure scheduler follows the normal one (the default).
    pub pressure_scheduler: Option<bool>,
    /// `--regalloc-experiment`: default-off allocator alternatives.
    pub regalloc_experiments: Vec<String>,
    /// `--stack-coloring` / `--no-stack-coloring` (default on): share frame slots of disjoint lifetimes.
    pub stack_coloring: Option<bool>,
    /// `--no-x86-isel-am-protect`: Some(false) turns off address-mode protection in selection.
    pub isel_am_protect: Option<bool>,
    /// `--x86-isel-am-latency-folds` / `--no-x86-isel-am-latency-folds` (default on, off when
    /// optimizing for size).
    pub isel_am_latency_folds: Option<bool>,
    /// `--x86-stack-argument-homes` / `--no-x86-stack-argument-homes` (default off).
    pub stack_argument_homes: Option<bool>,
    /// `--loop-latency-order` / `--no-loop-latency-order` (default on when tuning for Zen 5).
    pub loop_latency_order: Option<bool>,
    /// `--no-flag-reuse`: Some(false) compares against zero with `test` always.
    pub reuse_flags: Option<bool>,
    /// `--disambiguation`: the memory queries' proofs.
    pub disambiguation: Option<crate::isel::memory_disambiguate::DisambiguationPolicy>,
    /// `--merge-equal-arguments` / `--no-merge-equal-arguments` (default on): after
    /// placement's CSE, replace block arguments that hold what another value holds on every
    /// edge.
    pub merge_equal_arguments: Option<bool>,
    /// `--demand-placement`: copies of computations on the alternative paths that demand them.
    pub demand_placement: bool,
    /// `--no-carry-loop-invariants`: Some(false) turns off carrying loop invariants in the allocator.
    pub carry_loop_invariants: Option<bool>,
    /// Check the private allocation snapshot after carrying loop invariants.
    pub check_regalloc: bool,
    /// `--reassociate` / `--no-reassociate` (default on): reassociate scheduled integer sums for
    /// the critical path.
    pub reassociate: Option<bool>,
    /// `--reassociate-lengthen` / `--no-reassociate-lengthen` (default on): also reassociate
    /// where a register stays busy longer, if the block's register pressure still fits.
    pub reassociate_lengthen: Option<bool>,
    /// `--carried-readers-unreached` / `--no-carried-readers-unreached` (default on): leave a
    /// reader of a loop-carried value that its next value depends on to the register-need order
    /// where putting it first would leave more values waiting than a register bank holds.
    pub carried_readers_unreached: Option<bool>,
    /// `--enable-tlsdesc`: thread-local descriptors instead of `__tls_get_addr`.
    pub tls_descriptors: bool,
    /// `--relocation-model=static`: small-model absolute addresses, for ELF only.
    pub static_relocation: bool,
    /// `--object-format` other than auto.
    pub object_format: Option<ObjectFormat>,
}

thread_local! {
    static ACTIVE_OVERRIDES: std::cell::RefCell<PolicyOverrides> = std::cell::RefCell::new(PolicyOverrides::default());
}

/// Make `overrides` apply to every policy built from a module (`X86Policy::for_function`) on this
/// thread: the stages that take the policy from the module rather than the driver.
pub fn set_active_overrides(overrides: &PolicyOverrides) {
    ACTIVE_OVERRIDES.with(|active| *active.borrow_mut() = overrides.clone());
}

/// The object format of a module: the `--object-format` choice or that of its triple.
pub fn module_object_format(triple: &str) -> ObjectFormat {
    ACTIVE_OVERRIDES
        .with(|active| active.borrow().object_format)
        .unwrap_or_else(|| object_format(triple))
}

impl PolicyOverrides {
    pub(crate) fn apply_return_limits(&self, policy: &mut X86Policy) {
        if let Some(limit) = self.tail_duplication {
            policy.tail_duplication = limit;
        }
        if let Some(limit) = self.early_tail_duplication {
            policy.early_tail_duplication = limit;
        }
    }

    pub fn apply(&self, policy: &mut X86Policy) {
        if self.tls_descriptors {
            policy.tls_descriptors = true;
        }
        if let Some(format) = self.object_format {
            policy.object_format = format;
        }
        if self.static_relocation && policy.object_format == ObjectFormat::Elf {
            policy.static_relocation = true;
        }
        if let Some(on) = self.isel_am_protect {
            policy.isel_am_protect = on;
        }
        if self.isel_am_latency_folds == Some(false) {
            policy.isel_am_latency_folds = false;
        }
        if let Some(on) = self.stack_argument_homes {
            policy.stack_argument_homes = on;
        }
        if let Some(on) = self.loop_latency_order {
            policy.loop_latency_order = on;
        }
        if let Some(on) = self.reuse_flags {
            policy.reuse_flags = on;
        }
        if let Some(disambiguation) = self.disambiguation {
            policy.disambiguation = disambiguation;
        }
        if let Some(on) = self.cmov_conversion {
            policy.cmov_conversion = on;
        }
        if let Some(on) = self.merge_blocks {
            policy.merge_blocks = on;
        }
        if let Some(ties) = self.layout_ties {
            policy.layout_ties = ties;
        }
        if let Some(alignment) = self.align_loops
            && alignment != 0
            && policy.loop_alignment > 1
        {
            policy.loop_alignment = alignment;
            policy.small_loop_alignment = alignment;
            policy.line_runs = false;
        }
        if let Some(rounds) = self.line_run_rounds {
            policy.line_run_rounds = rounds;
        }
        if let Some(bytes) = self.line_run_entry_jump {
            policy.line_run_entry_jump = bytes;
        }
        if self.trap_unreachable {
            policy.trap_unreachable = true;
        }
        if let Some(count) = self.common_tails {
            policy.common_tails = count;
        }
        if let Some(frequency) = self.common_tail_frequency {
            policy.common_tail_frequency = frequency;
        }
        if let Some(on) = self.prologue_spill_pushes {
            policy.prologue_spill_pushes = on;
        }
        if let Some(on) = self.compact_frame {
            policy.compact_frame = on;
        }
        if !self.regalloc_experiments.is_empty() {
            policy.regalloc_experiments = self.regalloc_experiments.clone();
        }
        self.apply_return_limits(policy);
        if let Some(limit) = self.branch_tail_duplication {
            policy.branch_tail_duplication = limit;
        }
        if let Some(frequency) = self.early_tail_duplication_frame_frequency {
            policy.early_tail_duplication_frame_frequency = frequency;
        }
        if self.select_diamonds == Some(false) {
            policy.select_diamonds = false;
        }
    }
}

/// The attributes of a function's text (`nounwind "target-cpu"="x86-64"`), as name, value and whether it is a string attribute.
fn attribute_list(text: &str) -> Vec<(String, Option<String>, bool)> {
    let bytes = text.as_bytes();
    let mut i = 0;
    let mut out = Vec::new();
    let quoted = |i: &mut usize| {
        *i += 1;
        let mut value = Vec::new();
        while *i < bytes.len() && bytes[*i] != b'"' {
            // `\\XX` is a byte, as LLVM writes a quote or one that is no text.
            let byte = (bytes[*i] == b'\\')
                .then(|| text.get(*i + 1..*i + 3))
                .flatten()
                .filter(|digits| digits.bytes().all(|b| b.is_ascii_hexdigit()))
                .and_then(|digits| u8::from_str_radix(digits, 16).ok());
            if let Some(byte) = byte {
                value.push(byte);
                *i += 3;
                continue;
            }
            if bytes[*i] == b'\\' && *i + 1 < bytes.len() {
                *i += 1;
            }
            value.push(bytes[*i]);
            *i += 1;
        }
        *i += 1;
        crate::bytes::ByteString::from(value).to_text()
    };
    while i < bytes.len() {
        if bytes[i].is_ascii_whitespace() {
            i += 1;
        } else if bytes[i] == b'"' {
            let name = quoted(&mut i);
            let value =
                (bytes.get(i) == Some(&b'=') && bytes.get(i + 1) == Some(&b'"')).then(|| {
                    i += 1;
                    quoted(&mut i)
                });
            out.push((name, value, true));
        } else {
            let start = i;
            while i < bytes.len() && !bytes[i].is_ascii_whitespace() && bytes[i] != b'(' {
                i += 1;
            }
            out.push((text[start..i].to_string(), None, false));
            if bytes.get(i) == Some(&b'(') {
                let mut depth = 0;
                while i < bytes.len() {
                    depth += i32::from(bytes[i] == b'(') - i32::from(bytes[i] == b')');
                    i += 1;
                    if depth == 0 {
                        break;
                    }
                }
            }
        }
    }
    out
}

/// Tuning CPUs on which a 512-bit `vpmovzxbd` (or `vpmovzxbq`, `vpmovzxwq`, and the
/// sign-extending forms) of an XMM register, in a loop that waits on loads missing the cache,
/// slows it by a quarter, though by itself it is as quick as the 512-bit extension of a YMM
/// register: Zen 5. Two steps through a YMM register take an instruction more and none of that
/// (`widen_through_ymm`). LLVM uses the one instruction.
pub const WIDEN_THROUGH_YMM_CPUS: &[&str] = &["znver5"];

/// Tuning CPUs on which `vmovsd`, `vmovss` and `vmovddup` from memory take two cycles more in
/// their EVEX form, the one that reaches xmm16 to xmm31, than in their VEX form, whatever reads the
/// value: Zen 5. `vmovq`, `vmovd` and `vpbroadcastq` do not (`integer_scalar_evex_loads`). LLVM uses
/// the floating-point forms.
pub const SLOW_SCALAR_EVEX_LOAD_CPUS: &[&str] = &["znver5"];

/// Tuning CPUs whose loops gain from an order by earliest start after allocation
/// (`x86/loop_order.rs`): Zen 5, where loads that feed long chains otherwise fill the
/// floating-point scheduler. Measured there only.
pub const LOOP_LATENCY_ORDER_CPUS: &[&str] = &["znver5"];

/// Tuning CPUs on which `vpcompress*` and `vcompressp*` with a memory destination are microcoded
/// and take well over a hundred cycles, where the register forms take a few: Zen 4
/// (`compress_through_register`). Zen 5's memory form is quicker than the register form and a
/// masked store. LLVM uses the memory form for every CPU.
pub const COMPRESS_THROUGH_REGISTER_CPUS: &[&str] = &["znver4"];

/// These target features request mitigations the backend cannot generate.
/// Check the resolved features in Python's order, including implied ones.
const UNSUPPORTED_FEATURES: &[(&str, super::features::Feature)] = {
    use super::features::*;
    &[
        ("retpoline", FeatureRetpoline),
        ("retpoline-indirect-calls", FeatureRetpolineIndirectCalls),
        (
            "retpoline-indirect-branches",
            FeatureRetpolineIndirectBranches,
        ),
        ("retpoline-external-thunk", FeatureRetpolineExternalThunk),
        ("lvi-cfi", FeatureLVIControlFlowIntegrity),
        ("lvi-load-hardening", FeatureLVILoadHardening),
        ("seses", FeatureSpeculativeExecutionSideEffectSuppression),
        ("harden-sls-ijmp", FeatureHardenSlsIJmp),
        ("harden-sls-ret", FeatureHardenSlsRet),
        ("tagged-globals", FeatureTaggedGlobals),
    ]
};

const PROFILED_SIZE_PUSH_SHARE: f64 = 0.5;

fn size_push_share(optsize: bool, cold: bool, profiled: bool) -> Option<f64> {
    if optsize {
        Some(if profiled {
            PROFILED_SIZE_PUSH_SHARE
        } else {
            1.0
        })
    } else if cold && !profiled {
        Some(1.0)
    } else {
        None
    }
}

/// LLVM's CodeModel numbers. Only the small code model is generated.
fn check_code_model(
    name: impl std::fmt::Display,
    data: &crate::llvm_ir::Module,
) -> Result<(), String> {
    let spelling = match module_flag(data, b"Code Model") {
        None | Some(1) => return Ok(()),
        Some(0) => "tiny",
        Some(2) => "kernel",
        Some(3) => "medium",
        Some(4) => "large",
        Some(other) => return Err(format!("@{name}: unsupported Code Model: {other}")),
    };
    Err(format!("@{name}: unsupported Code Model: {spelling}"))
}

impl X86Policy {
    /// The policy of a function with these attributes (`MIFunction::attributes`).
    pub fn from_attributes(attributes: Option<&str>) -> Result<Self, String> {
        Self::policy_from_attributes(attributes, false)
    }

    fn policy_from_attributes(attributes: Option<&str>, profiled: bool) -> Result<Self, String> {
        let mut target_cpu = "generic".to_string();
        let mut tune_cpu = None;
        let mut feature_string = String::new();
        // Without the attribute LLVM assumes that 512-bit values may be present, whatever width the
        // function prefers (X86TargetMachine::getSubtargetImpl()).
        let mut min_legal_vector_width = 512;
        let mut prefer_vector_width = 0;
        let mut warn_stack_size = None;
        let mut probe_stack = false;
        let mut probe_size = 4096;
        let mut no_stack_arg_probe = false;
        let mut minsize = false;
        let mut tail_calls = true;
        let mut zero_call_used_regs = "skip".to_string();
        let mut optsize = false;
        let mut jump_tables = true;
        let mut frame_pointer = FramePointerKind::None;
        let mut cold = false;
        for (name, value, is_string) in attribute_list(attributes.unwrap_or("")) {
            match (name.as_str(), value) {
                ("target-cpu", Some(value)) => target_cpu = value,
                ("tune-cpu", Some(value)) => tune_cpu = Some(value),
                ("target-features", Some(value)) => feature_string = value,
                ("min-legal-vector-width", Some(value))
                    if !value.is_empty() && value.bytes().all(|b| b.is_ascii_digit()) =>
                {
                    min_legal_vector_width = value.parse().unwrap_or(u64::MAX);
                }
                ("prefer-vector-width", Some(value))
                    if !value.is_empty() && value.bytes().all(|b| b.is_ascii_digit()) =>
                {
                    prefer_vector_width = value.parse().unwrap_or(u64::MAX);
                }
                ("warn-stack-size", value) => {
                    let limit = value
                        .as_deref()
                        .filter(|text| text.bytes().all(|b| b.is_ascii_digit()))
                        .and_then(|text| text.parse().ok());
                    if limit.is_none() {
                        let value = value.as_deref().unwrap_or("None");
                        return Err(format!("invalid \"warn-stack-size\"=\"{value}\""));
                    }
                    warn_stack_size = limit;
                }
                ("probe-stack", value) => {
                    let value = value.as_deref().unwrap_or("None");
                    if value != "inline-asm" {
                        return Err(format!("unsupported \"probe-stack\"=\"{value}\""));
                    }
                    probe_stack = true;
                }
                ("stack-probe-size", value) => {
                    let value = value.as_deref().unwrap_or("None");
                    if value.is_empty() || !value.bytes().all(|b| b.is_ascii_digit()) {
                        return Err(format!("invalid \"stack-probe-size\"=\"{value}\""));
                    }
                    probe_size = value
                        .parse()
                        .ok()
                        .filter(|size| (16..1 << 31).contains(size) && size % 16 == 0)
                        .ok_or_else(|| format!("unsupported \"stack-probe-size\"=\"{value}\""))?;
                }
                ("no-stack-arg-probe", _) => no_stack_arg_probe = true,
                ("minsize", None) => {
                    minsize = true;
                    optsize = true;
                }
                ("cold", None) if !is_string => cold = true,
                ("optsize", None) => optsize = true,
                ("frame-pointer", value) => {
                    let value = value.unwrap_or_else(|| "None".into());
                    frame_pointer = match value.as_str() {
                        "none" => FramePointerKind::None,
                        "reserved" => FramePointerKind::Reserved,
                        "non-leaf" => FramePointerKind::NonLeaf,
                        "non-leaf-no-reserve" => FramePointerKind::NonLeafNoReserve,
                        "all" => FramePointerKind::All,
                        other => return Err(format!("unsupported \"frame-pointer\"=\"{other}\"")),
                    }
                }
                ("no-jump-tables" | "disable-tail-calls", value) => {
                    let enabled = match value.as_deref() {
                        Some("true") => false,
                        Some("false") => true,
                        _ => return Err(format!("{name} requires true or false")),
                    };
                    if name == "no-jump-tables" {
                        jump_tables = enabled;
                    } else {
                        tail_calls = enabled;
                    }
                }
                ("zero-call-used-regs", value) => {
                    let value = value.unwrap_or_else(|| "None".into());
                    if !ZERO_CALL_USED_REGS_KINDS.contains(&value.as_str()) {
                        return Err(format!("unsupported \"zero-call-used-regs\"=\"{value}\""));
                    }
                    zero_call_used_regs = value;
                }
                _ => {}
            }
        }
        // As X86TargetMachine: "x86-64" asks for generic tuning unless a tune-cpu says otherwise.
        let tune_cpu = tune_cpu.unwrap_or_else(|| {
            if target_cpu == "x86-64" {
                "generic".into()
            } else {
                target_cpu.clone()
            }
        });
        // Python's `_ALIGNMENT_BY_CPU` (empty: LLVM's x86 backend has no alignment tuning) and
        // `_DEFAULT_ALIGNMENT`; nothing is aligned when optimizing for size.
        let (function_alignment, loop_alignment) = alignment_by_cpu(&tune_cpu).unwrap_or((16, 16));
        let small_loop_alignment = if loop_alignment > 1 { 32 } else { 1 };
        let (function_alignment, loop_alignment, small_loop_alignment) = if optsize {
            (1, 1, 1)
        } else {
            (function_alignment, loop_alignment, small_loop_alignment)
        };
        let features = subtarget_features(&target_cpu, &tune_cpu, &feature_string)?;
        for &(name, feature) in UNSUPPORTED_FEATURES {
            if features.contains(feature) {
                return Err(format!("unsupported hardening: target feature '+{name}'"));
            }
        }
        let features_fast_imm16 = features.contains(super::gen_tables::features::TuningFastImm16);
        let use_inc_dec =
            optsize || !features.contains(super::gen_tables::features::TuningSlowIncDec);
        let guard_wide_divisions =
            !optsize && features.contains(super::gen_tables::features::TuningSlowDivide64);
        let high_multiply_division = !optsize
            && HIGH_MULTIPLY_DIVISION_CPUS.contains(&tune_cpu.as_str())
            && features.contains(super::gen_tables::features::FeatureBMI2);
        let compress_through_register = !optsize
            && COMPRESS_THROUGH_REGISTER_CPUS.contains(&tune_cpu.as_str())
            && features.contains(super::gen_tables::features::FeatureBMI2);
        Ok(Self {
            tune_cpu: tune_cpu.clone(),
            features,
            min_legal_vector_width,
            prefer_vector_width,
            warn_stack_size,
            stack_probe_size: (probe_stack && !no_stack_arg_probe).then_some(probe_size),
            expand_memcmp: !minsize,
            tail_calls,
            zero_call_used_regs,
            use_inc_dec,
            memory_inline_max_stores: if optsize { 4 } else { 8 },
            memset_inline_max_stores: if optsize { 8 } else { 16 },
            select_diamonds: !optsize,
            long_powi_products: !optsize,
            shared_conditional_tails: !optsize,
            high_multiply_division,
            split_serial_multiply: !optsize && tune_cpu == "znver5",
            compress_through_register,
            widen_through_ymm: !optsize && WIDEN_THROUGH_YMM_CPUS.contains(&tune_cpu.as_str()),
            integer_scalar_evex_loads: SLOW_SCALAR_EVEX_LOAD_CPUS.contains(&tune_cpu.as_str()),
            float_ports: {
                let lookup = |cpu: &str| {
                    super::features::FLOAT_PORTS
                        .iter()
                        .find(|(name, _)| *name == cpu)
                        .map(|&(_, ports)| ports)
                };
                lookup(&tune_cpu)
                    .or_else(|| lookup("generic"))
                    .expect("generic float ports")
            },
            float_latencies: (!optsize).then(|| {
                let lookup = |cpu: &str| {
                    super::features::FLOAT_LATENCIES
                        .iter()
                        .find(|(name, _)| *name == cpu)
                        .map(|&(_, cycles)| cycles)
                };
                lookup(&tune_cpu)
                    .or_else(|| lookup("generic"))
                    .expect("generic float latencies")
            }),
            loop_latency_order: LOOP_LATENCY_ORDER_CPUS.contains(&tune_cpu.as_str()),
            guard_wide_divisions,
            fold_call_target_loads: optsize
                || !REGISTER_CALL_TARGET_CPUS.contains(&tune_cpu.as_str()),
            jump_tables,
            jump_table_density: if optsize { 0.4 } else { 0.1 },
            object_format: ObjectFormat::Elf,
            shared_library: false,
            thread_pointer_segment: true,
            tls_descriptors: false,
            static_relocation: false,
            isel_am_protect: true,
            isel_am_latency_folds: !optsize,
            stack_argument_homes: false,
            reuse_flags: true,
            promote_imm16_compares: !minsize && !features_fast_imm16,
            rtlib_use_got: false,
            cmov_conversion: true,
            // For size, a jump to the shared return avoids repeating the epilogue and CFI.
            early_tail_duplication: if optsize { 0 } else { 3 },
            early_tail_duplication_frame_frequency: 0.0,
            tail_duplication: if optsize { 0 } else { 2 },
            bare_return_copies: optsize,
            branch_tail_duplication: 6,
            branch_tail_share: 0.25,
            merge_blocks: true,
            layout_ties: LayoutTies::Ladders,
            common_tails: 3,
            common_tail_frequency: 0.05,
            prologue_spill_pushes: true,
            size_push_share: size_push_share(optsize, cold, profiled),
            compact_frame: false,
            indirect_tail_duplication: 10,
            function_alignment,
            disambiguation: Default::default(),
            loop_alignment,
            small_loop_alignment,
            line_runs: small_loop_alignment > 1,
            line_run_rounds: 5,
            line_run_entry_jump: -1,
            trap_unreachable: false,
            frame_pointer_attribute: frame_pointer,
            regalloc_experiments: Vec::new(),
        })
    }
}

/// The kinds of `"zero-call-used-regs"` clang and LLVM know (`llvm::ZeroCallUsedRegs`).
pub const ZERO_CALL_USED_REGS_KINDS: [&str; 9] = [
    "skip",
    "used-gpr-arg",
    "used-gpr",
    "used-arg",
    "used",
    "all-gpr-arg",
    "all-gpr",
    "all-arg",
    "all",
];

/// Function attributes the policy acts on (Python's `_HANDLED`).
const HANDLED: &[&str] = &[
    "frame-pointer",
    "target-cpu",
    "tune-cpu",
    "target-features",
    "min-legal-vector-width",
    "prefer-vector-width",
    "warn-stack-size",
    "probe-stack",
    "stack-probe-size",
    "no-stack-arg-probe",
    "optsize",
    "minsize",
    "cold",
    "no-jump-tables",
    // Unwind tables (doc/x86_unwind.md), whichever kind it asks for.
    "uwtable",
    "nounwind",
    "naked",
    // The floating-point environment may change: llvm.set.rounding is
    // selected, and llvm2mir refuses the operations that assume the
    // default environment in such a function (doc/x86_isel.md).
    "strictfp",
    // No call but a `musttail` one becomes a tail jump, and no return is
    // copied to make one (`tail_calls`, isel/tail_returns.py).
    "disable-tail-calls",
    // Calls of the C library's functions stay calls: clang's
    // -fno-builtin, `no-builtin-NAME` for one function
    // (`builtin_disabled()` in isel/calls.py).
    "no-builtins",
    // Callee attributes consumed at call sites by builtin recognition,
    // GOT call selection and the abnormal-edge model, respectively.
    "nobuiltin",
    "nonlazybind",
    "returns_twice",
    // Frames already leave the red zone unused.
    "noredzone",
    // Registers zeroed before returning (x86/zero_call_used_regs.py).
    "zero-call-used-regs",
];
/// `no-builtin-NAME`, clang's -fno-builtin-NAME, as "no-builtins" for NAME.
const HANDLED_PREFIXES: &[&str] = &["no-builtin-"];
/// Function attributes that are facts about the function or permissions to optimize more: code
/// that ignores them is still correct (Python's `_NO_EFFECT`).
const NO_EFFECT: &[&str] = &[
    // Facts the optimizer established or the frontend promises.
    "memory",
    "mustprogress",
    "nofree",
    "nosync",
    "willreturn",
    "norecurse",
    "noreturn",
    "nocallback",
    "speculatable",
    "hot",
    "noinline",
    "alwaysinline",
    "inlinehint",
    "local_unnamed_addr",
    "null_pointer_is_valid",
    "nocreateundeforpoison",
    "nodivergencesource",
    // Inlining, outlining and interprocedural contracts. Lindwurm does
    // not run an inliner or outliner or rename functions.
    "flatten",
    "builtin",
    "noduplicate",
    "noipa",
    "nooutline",
    "inline-max-stacksize",
    "no-inline-line-tables",
    "sample-profile-suffix-elision-policy",
    "profile-checksum-mismatch",
    "profile-sample-accurate",
    "use-sample-profile",
    "thinlto-internalize",
    "fmv-features",
    "optdebug",
    "optforfuzzing",
    "noprofile",
    "skipprofile",
    // Coroutines, diagnostics, profiling and frontend annotations that
    // are handled in IR before the x86 backend runs.
    "coro_elide_safe",
    "coro_only_destroy_when_complete",
    "presplitcoroutine",
    "cfi-canonical-jump-table",
    "device-init",
    "instcombine-no-verify-fixpoint",
    // PassBuilder inserts the pre-inlining hooks while optimizing IR.
    // TargetPassConfig owns the distinct *-inlined spellings.
    "instrument-function-entry",
    "instrument-function-exit",
    "memprof",
    "modular-format",
    "kernel",
    "no_openmp",
    "no_openmp_constructs",
    "no_openmp_routines",
    "objc_arc_inert",
    "sycl-module-id",
    "thunk",
    // Interface for GC rewriting and section names for global variables.
    "gc-leaf-function",
    "guard_nocf",
    "instrument",
    "jumptable",
    "bss-section",
    "data-section",
    "relro-section",
    "rodata-section",
    // Sanitizer passes run before the backend, which introduces no
    // sanitizer instrumentation of its own. Attributes that also
    // affect native frames are refused (see doc/x86_attributes.md).
    "disable_sanitizer_instrumentation",
    "no_sanitize_thread",
    "nosanitize_bounds",
    "nosanitize_coverage",
    "sanitize_alloc_token",
    "sanitize_memtag",
    "sanitize_numerical_stability",
    "sanitize_realtime",
    "sanitize_realtime_blocking",
    "sanitize_thread_no_checking_at_run_time",
    // What an allocator is and returns, for the optimizer
    // (doc/memory_disambiguation.md, "Allocation attributes"): the
    // size of the block, from C's alloc_size (jemalloc's je_malloc);
    // alloc, realloc or free and how the block starts out; the family
    // whose free releases it. Clang writes them on the C library's
    // allocators by name, on a definition only from alloc_size or
    // after linking. A fresh block is a separate object only through
    // `noalias` on the return, which is read where calls are.
    "allocsize",
    "allockind",
    "alloc-family",
    "alloc-variant-zeroed",
    // Permissions about floating point.
    "no-trapping-math",
    "no-infs-fp-math",
    "no-nans-fp-math",
    "no-signed-zeros-fp-math",
    "approx-func-fp-math",
    "unsafe-fp-math",
    "less-precise-fpmad",
    // The stack protector (llvm_transform/stack_protector.py) and the
    // size from which `ssp` protects a character array.
    "ssp",
    "sspstrong",
    "sspreq",
    "nossp",
    "stack-protector-buffer-size",
    // Specific to other targets. These do not request x86 code.
    "aarch64-jump-table-hardening",
    "aarch64_in_za",
    "aarch64_in_zt0",
    "aarch64_inout_za",
    "aarch64_inout_zt0",
    "aarch64_new_za",
    "aarch64_new_zt0",
    "aarch64_out_za",
    "aarch64_out_zt0",
    "aarch64_preserves_za",
    "aarch64_preserves_zt0",
    "aarch64_pstate_sm_body",
    "aarch64_pstate_sm_compatible",
    "aarch64_pstate_sm_enabled",
    "aarch64_za_state_agnostic",
    "amdgpu-cluster-dims",
    "amdgpu-expand-waitcnt-profiling",
    "amdgpu-flat-work-group-size",
    "amdgpu-ieee",
    "amdgpu-max-num-workgroups",
    "amdgpu-num-sgpr",
    "amdgpu-num-vgpr",
    "amdgpu-waves-per-eu",
    "backchain",
    "bpf_fastcall",
    "branch-protection-pauth-lr",
    "branch-target-enforcement",
    "cmse_nonsecure_call",
    "cmse_nonsecure_entry",
    "enable-maximal-reconvergence",
    "guarded-control-stack",
    "hlsl.shader",
    "hw-shadow-stack",
    "hybrid_patchable",
    // X86 interrupt handlers are denoted by a calling convention.
    "interrupt",
    "long-call",
    "micromips",
    "mips16",
    "mnop-mcount",
    "mrecord-mcount",
    "no-prototype",
    "nomicromips",
    "nomips16",
    "nvvm.maxclusterrank",
    "nvvm.maxntid",
    "nvvm.minctasm",
    "packed-stack",
    "ptrauth-auth-traps",
    "ptrauth-calls",
    "ptrauth-indirect-gotos",
    "ptrauth-returns",
    "save-fp",
    "save-reg-params",
    "shadowcallstack",
    "short-call",
    "sign-return-address",
    "sign-return-address-key",
    "signal",
    "toc-data",
    "uniform-work-group-size",
    "vscale_range",
    "wasm-export-name",
    "wasm-import-module",
    "wasm-import-name",
    "zos-ppa1-name",
];
/// Historically accepted (Python's `_KNOWN_GAPS`). The machine passes do not yet preserve the
/// source call sites for nomerge or honor optnone's request to skip optimization.
const KNOWN_GAPS: &[&str] = &["nomerge", "optnone"];

/// Refuse a function whose attributes ask for what is not done (Python's `check_attributes`,
/// which `x86_policy()` calls): the attributes of its groups, then those directly on it, each
/// in one of the lists above. The error is Python's `UnsupportedAttributeError`.
pub fn check_attributes(
    module: &crate::llvm_ir::Module,
    function: crate::llvm_ir::FunctionId,
) -> Result<(), String> {
    use crate::bytes::ByteStrExt;
    use crate::llvm_ir::Attribute;
    let error = |e: crate::llvm_ir::IrError| format!("{e:?}");
    let data = module.function(function).map_err(error)?;
    let mut attributes: Vec<&Attribute> = Vec::new();
    for &group in data.attribute_groups() {
        let group = module.attribute_group(group).map_err(error)?;
        attributes.extend(group.attributes.iter().flatten());
    }
    attributes.extend(data.attributes());
    for attribute in attributes {
        let (name, spelling) = match attribute {
            Attribute::String { name, .. } => {
                let name = name.escaped().to_string();
                let spelling = format!("\"{name}\"");
                (name, spelling)
            }
            Attribute::Written { name, .. } => (name.clone(), name.clone()),
            other => {
                let name = other.kind().expect("a keyword attribute").as_str();
                (name.to_string(), name.to_string())
            }
        };
        let name = name.as_str();
        if !HANDLED.contains(&name)
            && !NO_EFFECT.contains(&name)
            && !KNOWN_GAPS.contains(&name)
            && !HANDLED_PREFIXES
                .iter()
                .any(|prefix| name.starts_with(prefix))
        {
            let function_name = module
                .name(data.value)
                .map_err(error)?
                .unwrap_or_default()
                .escaped();
            return Err(format!(
                "@{function_name}: unsupported function attribute {spelling}"
            ));
        }
    }
    Ok(())
}

/// Parameter attributes that ask for a register of their own or an outgoing stack contract.
const UNSUPPORTED_PARAMETER_ATTRIBUTES: [&str; 5] = [
    "swiftself",
    "swiftasync",
    "swifterror",
    "inalloca",
    "preallocated",
];

/// Whether the target's C convention is the one of x86-64 SysV, which ignores `inreg`.
fn is_sysv_inreg_target(triple: &str) -> bool {
    let triple = triple.to_lowercase();
    let architecture = triple.split('-').next().unwrap_or_default();
    ["", "x86_64", "amd64"].contains(&architecture)
        && object_format(&triple) != ObjectFormat::Coff
        && !triple.contains("uefi")
        && !triple.contains("x32")
}

/// Whether a convention ignores `inreg` on an x86-64 SysV target: C and fastcc.
fn ignores_inreg(convention: i64) -> bool {
    use crate::x86::abi::{C, FAST};
    [C, FAST].iter().any(|&c| i64::from(c) == convention)
}

/// The value classes `inreg` was checked for: integers, pointers, the floating-point types
/// passed in registers or x87, and fixed vectors of them.
fn is_inreg_type(ty: &crate::mir::LlvmType) -> bool {
    use crate::mir::LlvmType::*;
    let scalar = match ty {
        Vector { scalable: true, .. } => return false,
        Vector { element, .. } => element,
        ty => ty,
    };
    matches!(
        scalar,
        Integer(_) | Pointer { .. } | Half | BFloat | Float | Double | X86Fp80
    )
}

/// Refuse the first of the attributes `names` of a value of type `ty` that asks for what is not
/// done; `sysv_inreg` says whether the boundary ignores `inreg` (Python's
/// `_check_abi_attributes`).
fn check_abi_attributes<'a>(
    name: &[u8],
    ty: impl Fn() -> crate::mir::LlvmType,
    names: impl IntoIterator<Item = &'a str>,
    sysv_inreg: bool,
    kind: &str,
) -> Result<(), String> {
    use crate::bytes::ByteStrExt;
    for attribute in names {
        if UNSUPPORTED_PARAMETER_ATTRIBUTES.contains(&attribute)
            || (attribute == "inreg" && !(sysv_inreg && is_inreg_type(&ty())))
        {
            return Err(format!(
                "@{}: unsupported {kind} attribute {attribute}",
                name.escaped()
            ));
        }
    }
    Ok(())
}

/// The names of the attributes that are no strings.
fn keyword_names(attributes: &[crate::llvm_ir::Attribute]) -> impl Iterator<Item = &'static str> {
    attributes
        .iter()
        .filter_map(|attribute| Some(attribute.kind()?.as_str()))
}

/// The parameters and the result of `function` (Python's `_check_declaration`).
fn check_declaration(
    module: &crate::llvm_ir::Module,
    function: crate::llvm_ir::FunctionId,
    sysv_target: bool,
) -> Result<(), String> {
    use crate::mir::LlvmType;
    let error = |e: crate::llvm_ir::IrError| format!("{e:?}");
    let data = module.function(function).map_err(error)?;
    let name = module.name(data.value).map_err(error)?.unwrap_or_default();
    let sysv_inreg = sysv_target && ignores_inreg(data.calling_convention.number().into());
    let converted = |ty: &crate::llvm_ir::Type| {
        LlvmType::from_llvm_identified(Some(module))(ty).unwrap_or(LlvmType::Other(String::new()))
    };
    for (index, &argument) in data.arguments().iter().enumerate() {
        check_abi_attributes(
            name,
            || {
                module
                    .value_type(argument)
                    .map_or(LlvmType::Void, converted)
            },
            keyword_names(data.argument_attributes(index).unwrap_or_default()),
            sysv_inreg,
            "parameter",
        )?;
    }
    check_abi_attributes(
        name,
        || converted(module.ty(data.return_type)),
        keyword_names(data.return_attributes()),
        sysv_inreg,
        "return",
    )
}

/// Refuse the parameter and return attributes that ask for what is not done, of the definition,
/// of each call and of the declarations called, before lowering can drop them (Python's
/// `_check_llvm_parameters`, which `x86_policy()` calls).
pub fn check_llvm_parameters(
    module: &crate::llvm_ir::Module,
    function: crate::llvm_ir::FunctionId,
) -> Result<(), String> {
    use crate::mir::LlvmType;
    let error = |e: crate::llvm_ir::IrError| format!("{e:?}");
    let triple = String::from_utf8_lossy(module.target_triple().unwrap_or_default());
    let sysv_target = is_sysv_inreg_target(&triple);
    check_declaration(module, function, sysv_target)?;
    let data = module.function(function).map_err(error)?;
    let name = module.name(data.value).map_err(error)?.unwrap_or_default();
    let converted = |ty| {
        LlvmType::from_llvm_identified(Some(module))(module.ty(ty))
            .unwrap_or(LlvmType::Other(String::new()))
    };
    for &block in data.blocks() {
        for &instruction in module.block(block).map_err(error)?.instructions() {
            let instruction = module.instruction(instruction).map_err(error)?;
            let Some(call) = instruction.call_properties() else {
                continue;
            };
            let sysv_inreg = sysv_target && ignores_inreg(call.calling_convention.number().into());
            for (&ty, attributes) in call.argument_types.iter().zip(&call.argument_attributes) {
                check_abi_attributes(
                    name,
                    || converted(ty),
                    keyword_names(attributes),
                    sysv_inreg,
                    "parameter",
                )?;
            }
            check_abi_attributes(
                name,
                || converted(call.return_type),
                keyword_names(&call.return_attributes),
                sysv_inreg,
                "return",
            )?;
            let callee = instruction
                .operands()
                .first()
                .and_then(|&target| module.operand(target).ok()?.value)
                .and_then(|target| module.value(target).ok());
            if let Some(crate::llvm_ir::ValueKind::Function(callee)) = callee.map(|v| v.kind) {
                check_declaration(module, callee, sysv_target)?;
            }
        }
    }
    Ok(())
}

/// [`check_llvm_parameters`] for a MIR function (Python's `_check_mir_parameters`, which
/// `mir_policy()` calls): its declaration, what its calls carry and the declarations called.
pub fn check_mir_parameters(module: &crate::mir::Module, index: usize) -> Result<(), String> {
    use crate::isel::rewrite::matchers;
    use crate::mir::generic::GenericProps;
    use crate::mir::{GenericOp, LlvmType, Type};
    let (context, function) = (&module.contexts[index], &module.functions[index]);
    let sysv_target = is_sysv_inreg_target(&module.target.triple);
    let check_declared = |name: &[u8]| {
        let Some(data) = &module.data else {
            return Ok(());
        };
        match data
            .named_global(name)
            .and_then(|value| Some(data.value(value).ok()?.kind))
        {
            Some(crate::llvm_ir::ValueKind::Function(id)) => {
                check_declaration(data, id, sysv_target)
            }
            _ => Ok(()),
        }
    };
    check_declared(&function.name)?;
    for &block in function.blocks(context) {
        for &operation in context.block(block).operations() {
            if GenericOp::from_id(context.opcode(operation)).is_none() {
                continue;
            }
            let Some(view) = matchers::call_view(context, operation) else {
                continue;
            };
            let (callee_arguments, callee_result) = match matchers::generic(context, operation) {
                GenericProps::Call(call) => (
                    &call.callee_argument_attributes,
                    &call.callee_return_attributes,
                ),
                GenericProps::BuiltinCall(call) => (
                    &call.callee_argument_attributes,
                    &call.callee_return_attributes,
                ),
                GenericProps::InlineAsmCall(call) => (
                    &call.callee_argument_attributes,
                    &call.callee_return_attributes,
                ),
                _ => continue,
            };
            let sysv_inreg = sysv_target && ignores_inreg(view.calling_convention);
            let check = |ty: &dyn Fn() -> LlvmType, attributes: &[_], kind| {
                let names = crate::isel::call_signature::data_names(attributes);
                let keywords = names.iter().filter(|(_, string)| !string);
                let keywords = keywords.map(|(name, _)| name.as_str());
                check_abi_attributes(&function.name, ty, keywords, sysv_inreg, kind)
            };
            for groups in [view.argument_attributes, callee_arguments.as_slice()] {
                if groups.iter().all(|group| group.is_empty()) {
                    continue;
                }
                let arguments = matchers::call_arguments(context, operation);
                for (&argument, attributes) in arguments.iter().zip(groups) {
                    let ty = || matchers::value_type(context, argument);
                    check(&ty, attributes, "parameter")?;
                }
            }
            let result = || match view.function_type {
                Type::Llvm(text) => match LlvmType::from_mir_text(text) {
                    LlvmType::Function { result, .. } => *result,
                    other => other,
                },
                _ => LlvmType::Other(String::new()),
            };
            check(&result, view.return_attributes, "return")?;
            check(&result, callee_result, "return")?;
            if let Some(callee) = matchers::called_function(context, operation) {
                check_declared(callee)?;
            }
        }
    }
    Ok(())
}

/// Tuning CPUs whose 64-bit `mulx` delivers the high half as quickly as `imul r64, imm` its
/// product, so that dropping the increment and shift around the `imul` shortens a division
/// (`high_multiply_division`). Zen 3 on; Skylake's `mulx` is a cycle slower and two micro-ops,
/// where the `imul` form is as quick and takes fewer. LLVM uses the `mulx` form for every CPU.
const HIGH_MULTIPLY_DIVISION_CPUS: [&str; 4] = ["znver3", "znver4", "znver5", "znver6"];

/// Tuning CPUs on which an indirect call with a memory operand, `call *mem`, costs a loop that
/// keeps a value in a stack slot across the call up to three cycles that `mov mem, %reg; call
/// *%reg` does not, as if it took the slot accesses out of Zen's memory renaming: Zen 2 on, which
/// have it (`fold_call_target_loads`). LLVM folds the load for every CPU but the Atom line
/// (`slow-two-mem-ops`).
const REGISTER_CALL_TARGET_CPUS: [&str; 5] = ["znver2", "znver3", "znver4", "znver5", "znver6"];

/// (function, loop) alignment in bytes the tuning CPU prefers; none have an entry yet.
fn alignment_by_cpu(_tune_cpu: &str) -> Option<(usize, usize)> {
    None
}

fn is_fuchsia(triple: &str) -> bool {
    triple
        .to_lowercase()
        .split('-')
        .any(|c| c.starts_with("fuchsia"))
}

/// Whether `%fs:0` holds the thread pointer, as LLVM assumes for glibc (Linux without musl, also
/// an empty triple, which means the host's), Android and Fuchsia.
fn thread_pointer_segment(triple: &str) -> bool {
    if triple.is_empty() || is_fuchsia(triple) {
        return true;
    }
    let lower = triple.to_lowercase();
    let components: Vec<&str> = lower.split('-').collect();
    let linux = components.iter().skip(1).any(|c| c.starts_with("linux"));
    linux && !components.iter().skip(2).any(|c| c.starts_with("musl"))
}

pub fn object_format(triple: &str) -> ObjectFormat {
    let lower = triple.to_lowercase();
    let components: Vec<&str> = lower.split('-').collect();
    if components.contains(&"apple")
        || components
            .iter()
            .any(|c| c.starts_with("darwin") || c.starts_with("macos"))
    {
        ObjectFormat::MachO
    } else if components.iter().any(|c| {
        ["windows", "win32", "mingw", "cygwin"]
            .iter()
            .any(|p| c.starts_with(p))
    }) {
        ObjectFormat::Coff
    } else {
        ObjectFormat::Elf
    }
}

impl X86Policy {
    /// The policy for a function whose every block the profile calls cold
    /// (`FunctionProperty::Cold`): no padding, and of the choices `optsize` makes those
    /// that were seen to save bytes there (python/doc/cold_code.md).
    pub fn cold(self) -> Self {
        Self {
            function_alignment: 1,
            loop_alignment: 1,
            small_loop_alignment: 1,
            line_runs: false,
            guard_wide_divisions: false,
            memory_inline_max_stores: 4,
            memset_inline_max_stores: 8,
            select_diamonds: false,
            fold_call_target_loads: true,
            jump_table_density: 0.4,
            size_push_share: Some(PROFILED_SIZE_PUSH_SHARE),
            early_tail_duplication: 0,
            tail_duplication: 0,
            bare_return_copies: true,
            ..self
        }
    }

    /// The policy of function `index` of the module: its attributes, whether a profile calls it
    /// cold, and the triple and module flags of the module's data.
    pub fn for_function(module: &crate::mir::Module, index: usize) -> Result<Self, String> {
        Self::for_function_parts(
            &module.functions,
            index,
            &module.target,
            module.data.as_ref(),
        )
    }

    /// [`Self::for_function`] from the parts of a module (while the context is borrowed).
    pub fn for_function_parts(
        functions: &[crate::mir::MIFunction],
        index: usize,
        target: &crate::mir::MIRTarget,
        data: Option<&crate::llvm_ir::Module>,
    ) -> Result<Self, String> {
        match &functions[index].policy {
            Some(policy) => Ok(policy.clone()),
            None => Self::decide_for_function(functions, index, target, data),
        }
    }

    /// [`Self::from_attributes`] of `function`, whose name the refusal of a value says.
    fn from_function_attributes(function: &crate::mir::MIFunction) -> Result<Self, String> {
        let profiled = function.profile_counts.is_some()
            || function
                .properties
                .contains(&crate::mir::FunctionProperty::NeverEntered)
            || function
                .properties
                .contains(&crate::mir::FunctionProperty::Profiled);
        Self::policy_from_attributes(function.attributes.as_deref(), profiled).map_err(|error| {
            if error.starts_with("unsupported hardening:")
                || [
                    "warn-stack-size",
                    "probe-stack",
                    "stack-probe-size",
                    "frame-pointer",
                    "zero-call-used-regs",
                ]
                .iter()
                .any(|name| error.contains(&format!("\"{name}\"=")))
            {
                format!("@{}: {error}", function.name.escaped())
            } else {
                error
            }
        })
    }

    /// The policy of a function: the one decided for it, or that of its attributes alone.
    pub fn of_function(function: &crate::mir::MIFunction) -> Result<Self, String> {
        match &function.policy {
            Some(policy) => Ok(policy.clone()),
            None => Self::from_function_attributes(function).map(|policy| policy.cold_if(function)),
        }
    }

    /// [`Self::for_function_parts`] computed afresh, which the driver stores in the function.
    pub fn decide_for_function(
        functions: &[crate::mir::MIFunction],
        index: usize,
        target: &crate::mir::MIRTarget,
        data: Option<&crate::llvm_ir::Module>,
    ) -> Result<Self, String> {
        let mut policy = Self::from_function_attributes(&functions[index])?;
        let triple = &target.triple;
        policy.object_format = object_format(triple);
        policy.thread_pointer_segment = thread_pointer_segment(triple);
        policy.tls_descriptors = is_fuchsia(triple);
        ACTIVE_OVERRIDES.with(|active| active.borrow().apply(&mut policy));
        if let Some(data) = data {
            let flag = |key: &[u8]| module_flag(data, key).is_some_and(|value| value != 0);
            // The cf-protection flags remain inert. The object does not
            // advertise IBT or SHSTK to the linker.
            if flag(b"kcfi") {
                return Err(format!(
                    "@{}: unsupported hardening: module flag 'kcfi'",
                    functions[index].name.escaped()
                ));
            }
            check_code_model(functions[index].name.escaped(), data)?;
            policy.shared_library = flag(b"PIC Level") && !flag(b"PIE Level");
            policy.rtlib_use_got = flag(b"RtLibUseGOT");
        }
        Ok(policy.cold_if(&functions[index]))
    }

    /// [`Self::cold`] if a profile calls the function cold.
    fn cold_if(self, function: &crate::mir::MIFunction) -> Self {
        let property = crate::mir::FunctionProperty::Cold;
        if function.properties.contains(&property) {
            self.cold()
        } else {
            self
        }
    }
}

impl X86Policy {
    /// What the function keeps of the frame pointer (Python `decide_frame_pointer`): a dynamic
    /// stack keeps a frame record, since the stack pointer moves in the body and only RBP stays
    /// put, and so does a function that reads its frame address, which is RBP. NON_LEAF keeps
    /// one in a function that calls out and reserves RBP everywhere; NON_LEAF_NO_RESERVE
    /// reserves it only where it keeps the record. Tail calls do not count as calls.
    pub fn decide_frame_pointer(
        &self,
        context: &crate::mir::Context,
        function: &crate::mir::MIFunction,
    ) -> FramePointerKind {
        use crate::mir::FunctionProperty;
        let kind = self.frame_pointer_attribute;
        if function
            .properties
            .contains(&FunctionProperty::DynamicStack)
            || function
                .properties
                .contains(&FunctionProperty::FrameAddressTaken)
        {
            return FramePointerKind::All;
        }
        if matches!(
            kind,
            FramePointerKind::NonLeaf | FramePointerKind::NonLeafNoReserve
        ) {
            let calls = crate::x86::frame::has_calls(context, function);
            return if calls {
                FramePointerKind::All
            } else if kind == FramePointerKind::NonLeaf {
                FramePointerKind::Reserved
            } else {
                FramePointerKind::None
            };
        }
        kind
    }

    /// Whether RBP must keep the caller's value or the frame record and so stays out of
    /// allocation.
    pub fn reserve_frame_pointer(
        &self,
        context: &crate::mir::Context,
        function: &crate::mir::MIFunction,
    ) -> bool {
        self.decide_frame_pointer(context, function) != FramePointerKind::None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn zero_entry_count_with_summary_survives_mir_text() {
        use crate::isel::llvm2mir;
        use crate::mir::{FunctionProperty, MIRTarget, Module};

        let llvm = crate::llvm_parse::parse_module(include_str!(
            "../../python/test/x86/emit/cold_code.ll"
        ))
        .unwrap();
        let (id, _) = llvm.functions().next().unwrap(); // @never
        let printer = crate::llvm_print::ValuePrinter::new(&llvm).unwrap();
        let mut module = Module::new(MIRTarget {
            triple: "x86_64-unknown-linux-gnu".into(),
            data_layout: "e-m:e-i64:64-n8:16:32:64-S128".into(),
        });
        llvm2mir::llvm2mir(&llvm, &printer, id, &mut module, &Default::default()).unwrap();
        let f = &mut module.functions[0];
        llvm2mir::record_profile_counts(&llvm, id, &module.contexts[0], f);
        assert!(f.properties.contains(&FunctionProperty::NeverEntered));
        assert!(!f.properties.contains(&FunctionProperty::Profiled));
        assert_eq!(f.profile_counts.as_ref().unwrap().entry, 0);
        let policy = X86Policy::from_function_attributes(f).unwrap().cold_if(f);
        assert_eq!(policy.size_push_share, Some(0.5));
        let (mut printer, mut text) = crate::mir_print::FilePrinter::new(&module, Vec::new());
        text.push_bytes(&printer.function(&module, 0));
        let parsed = crate::mir_parse::parse_file(&text).unwrap();
        assert_eq!(
            parsed.functions[0].profile_counts.as_ref().unwrap().entry,
            0
        );
        assert_eq!(
            X86Policy::for_function(&parsed, 0).unwrap().size_push_share,
            policy.size_push_share
        );
    }

    #[test]
    fn size_push_policy_from_llvm_and_mir() {
        use crate::mir::{FunctionProperty, MIRTarget, Module};
        for bits in 0..8 {
            let attrs = ["optsize", "minsize", "cold"]
                .into_iter()
                .enumerate()
                .filter_map(|(i, attr)| (bits & (1 << i) != 0).then_some(attr))
                .collect::<Vec<_>>()
                .join(" ");
            for count in [None, Some(-1), Some(0), Some(1_000_000)] {
                let (prof, node) = count.map_or(("", String::new()), |n| {
                    (
                        "!prof !0",
                        format!("!0 = !{{!\"function_entry_count\", i64 {n}}}\n"),
                    )
                });
                let llvm = crate::llvm_parse::parse_module(format!(
                    "define void @f() {attrs} {prof} {{\n  ret void\n}}\n{node}"
                ))
                .unwrap();
                let (id, _) = llvm.functions().next().unwrap();
                let printer = crate::llvm_print::ValuePrinter::new(&llvm).unwrap();
                let mut module = Module::new(MIRTarget {
                    triple: "x86_64-unknown-linux-gnu".into(),
                    data_layout: "e-m:e-i64:64-n8:16:32:64-S128".into(),
                });
                crate::isel::llvm2mir::llvm2mir(
                    &llvm,
                    &printer,
                    id,
                    &mut module,
                    &Default::default(),
                )
                .unwrap();
                let f = &module.functions[0];
                assert_eq!(f.attributes.as_deref().unwrap_or(""), attrs);
                assert_eq!(
                    f.properties.contains(&FunctionProperty::NeverEntered),
                    count == Some(0)
                );
                assert_eq!(
                    f.properties.contains(&FunctionProperty::Profiled),
                    count.is_some_and(|n| n > 0)
                );
                let expected = match count {
                    None | Some(-1) => (bits != 0).then_some(1.0),
                    Some(_) => (bits & 3 != 0).then_some(0.5),
                };
                let policy = X86Policy::from_function_attributes(f).unwrap();
                assert_eq!(policy.size_push_share, expected);
                assert_eq!(policy.bare_return_copies, bits & 3 != 0);
                let limits = if bits & 3 != 0 { (0, 0) } else { (3, 2) };
                assert_eq!(
                    (policy.early_tail_duplication, policy.tail_duplication),
                    limits
                );
                let (mut printer, mut text) =
                    crate::mir_print::FilePrinter::new(&module, Vec::new());
                text.push_bytes(&printer.function(&module, 0));
                let mut parsed = crate::mir_parse::parse_file(&text).unwrap();
                assert_eq!(parsed.functions[0].properties, f.properties);
                let f = &mut parsed.functions[0];
                assert_eq!(X86Policy::of_function(f).unwrap().size_push_share, expected);
                f.properties.insert(FunctionProperty::Cold);
                let cold = X86Policy::of_function(f).unwrap();
                assert!(cold.bare_return_copies);
                assert_eq!(cold.size_push_share, Some(0.5));
                assert_eq!((cold.early_tail_duplication, cold.tail_duplication), (0, 0));
            }
        }
        assert_eq!(policy(r#""cold""#).unwrap().size_push_share, None);
    }

    /// `check_attributes` of `@f` with `header` and attribute group `groups`.
    fn checked(header: &str, groups: &str) -> Result<(), String> {
        let module = crate::llvm_parse::parse_module(format!(
            "define void @f() {header} {{\n  ret void\n}}\n{groups}"
        ))
        .unwrap();
        let (function, _) = module.functions().next().unwrap();
        check_attributes(&module, function)
    }

    /// Python's `test_attributes_asking_for_other_code_are_refused` and
    /// `test_unimplemented_copy_attribute_contract_is_rejected`.
    #[test]
    fn attributes_asking_for_other_code_are_refused() {
        for (attributes, spelling) in [
            ("alignstack(16)", "alignstack"),
            ("noimplicitfloat", "noimplicitfloat"),
            (
                r#""future-unknown-attribute""#,
                r#""future-unknown-attribute""#,
            ),
        ] {
            assert_eq!(
                checked("#0", &format!("attributes #0 = {{ {attributes} }}\n")),
                Err(format!("@f: unsupported function attribute {spelling}"))
            );
            assert!(checked(attributes, "").is_err());
        }
        // The group's attributes come before those on the function.
        assert_eq!(
            checked(r#"#0 "on-function""#, "attributes #0 = { \"in-group\" }\n"),
            Err(r#"@f: unsupported function attribute "in-group""#.to_string())
        );
        assert_eq!(
            checked(
                r#"nounwind uwtable "no-builtin-memcpy" "frame-pointer"="all""#,
                ""
            ),
            Ok(())
        );
    }

    /// The policy of `@f` with `attributes`, or why it is refused.
    fn policy(attributes: &str) -> Result<X86Policy, String> {
        checked("#0", &format!("attributes #0 = {{ {attributes} }}\n"))?;
        X86Policy::from_attributes(Some(attributes))
    }

    fn hardening_policy(attributes: &str, flags: &str) -> Result<X86Policy, String> {
        use crate::mir::{MIFunction, MIRTarget, Module, new_context};
        let mut module = Module::new(MIRTarget {
            triple: "x86_64-unknown-linux-gnu".into(),
            data_layout: String::new(),
        });
        let mut cx = new_context();
        let mut function = MIFunction::new(&mut cx, "f");
        function.attributes = Some(attributes.into());
        module.push_function(cx, function);
        module.set_data(crate::llvm_parse::parse_module(flags).unwrap());
        X86Policy::for_function(&module, 0)
    }

    #[test]
    fn hardening_features_are_refused() {
        for &(name, _) in UNSUPPORTED_FEATURES {
            let features =
                |sign| hardening_policy(&format!(r#""target-features"="{sign}{name}""#), "");
            assert!(
                features('+')
                    .unwrap_err()
                    .starts_with("@f: unsupported hardening: target feature")
            );
            features('-').unwrap();
        }
    }

    fn flag_policy(name: &str, value: u32) -> Result<X86Policy, String> {
        hardening_policy(
            "",
            &format!("!llvm.module.flags = !{{!0}}\n!0 = !{{i32 8, !\"{name}\", i32 {value}}}\n"),
        )
    }

    #[test]
    fn only_the_small_code_model_is_supported() {
        flag_policy("Code Model", 1).unwrap();
        for (number, model) in [
            (0, "tiny"),
            (2, "kernel"),
            (3, "medium"),
            (4, "large"),
            (42, "42"),
        ] {
            assert_eq!(
                flag_policy("Code Model", number).unwrap_err(),
                format!("@f: unsupported Code Model: {model}")
            );
        }
    }

    #[test]
    fn hardening_module_flags_are_refused() {
        assert_eq!(
            flag_policy("kcfi", 1).unwrap_err(),
            "@f: unsupported hardening: module flag 'kcfi'"
        );
        flag_policy("kcfi", 0).unwrap();
    }

    #[test]
    fn control_flow_protection_is_ignored() {
        let plain = hardening_policy("", "").unwrap();
        for flag in ["cf-protection-branch", "cf-protection-return"] {
            assert_eq!(
                format!("{:?}", flag_policy(flag, 1).unwrap()),
                format!("{plain:?}")
            );
        }
    }

    /// Python's `test_no_effect_attribute_does_not_change_policy`.
    #[test]
    fn no_effect_attributes_do_not_change_the_policy() {
        let plain = format!("{:?}", X86Policy::from_attributes(None).unwrap());
        for name in NO_EFFECT {
            assert_eq!(
                format!("{:?}", policy(&format!("\"{name}\"")).unwrap()),
                plain,
                "{name}"
            );
        }
        // What clang gives the functions of fbgemm.
        let clang = r#"nobuiltin "sample-profile-suffix-elision-policy"="selected""#;
        assert_eq!(format!("{:?}", policy(clang).unwrap()), plain);
    }

    /// Python's `test_checked_attribute_spelling_is_accepted`.
    #[test]
    fn checked_attribute_spellings_are_accepted() {
        for name in HANDLED.iter().chain(KNOWN_GAPS) {
            let argument = match *name {
                "disable-tail-calls" | "no-jump-tables" => r#"="false""#,
                "frame-pointer" => r#"="none""#,
                "prefer-vector-width" => r#"="256""#,
                "probe-stack" => r#"="inline-asm""#,
                "stack-probe-size" => r#"="4096""#,
                "warn-stack-size" => r#"="512""#,
                "zero-call-used-regs" => r#"="skip""#,
                _ => "",
            };
            policy(&format!("\"{name}\"{argument}")).unwrap();
        }
    }

    /// The probe step is kept where `"probe-stack"` asks for probes and nothing forbids them;
    /// named probe functions and steps that are no multiple of 16 are refused.
    #[test]
    fn stack_probe_attributes_give_the_step() {
        let step = |text: &str| policy(text).map(|policy| policy.stack_probe_size);
        assert_eq!(step(r#""probe-stack"="inline-asm""#), Ok(Some(4096)));
        assert_eq!(
            step(r#""stack-probe-size"="1024" "probe-stack"="inline-asm""#),
            Ok(Some(1024))
        );
        assert_eq!(step(r#""stack-probe-size"="1024""#), Ok(None));
        assert_eq!(
            step(r#""probe-stack"="inline-asm" "no-stack-arg-probe""#),
            Ok(None)
        );
        for (text, error) in [
            (r#""probe-stack"="__chkstk""#, "unsupported"),
            (r#""stack-probe-size"="17""#, "unsupported"),
            (r#""stack-probe-size"="2147483648""#, "unsupported"),
            (r#""stack-probe-size"="+16""#, "invalid"),
        ] {
            assert_eq!(step(text).unwrap_err(), format!("{error} {text}"));
        }
    }

    /// Python's `test_unsupported_codegen_attribute_stays_refused`.
    #[test]
    fn unsupported_codegen_attributes_stay_refused() {
        for name in [
            "alignstack",
            "allow_direct_access_in_hot_patch_function",
            "convergent",
            "denormal-fp-math",
            "denormal-fp-math-f32",
            "denormal_fpenv",
            "dontcall-error",
            "dontcall-warn",
            "fentry-call",
            "instrument-function-entry-inlined",
            "instrument-function-exit-inlined",
            "fn_ret_thunk_extern",
            "function-instrument",
            "indirect-tls-seg-refs",
            "loader-replaceable",
            "marked_for_windows_hot_patching",
            "nocf_check",
            "noimplicitfloat",
            "no-realign-stack",
            "no_callee_saved_registers",
            "no_caller_saved_registers",
            "patchable-function",
            "patchable-function-entry",
            "patchable-function-entry-section",
            "patchable-function-prefix",
            "preallocated",
            "reciprocal-estimates",
            "safeseh",
            "safestack",
            "sanitize_address",
            "sanitize_hwaddress",
            "sanitize_memory",
            "sanitize_thread",
            "sanitize_type",
            "speculative_load_hardening",
            "split-stack",
            "stackrealign",
            "tail-pad-to-size",
            "tail-pad-value",
            "trap-func-name",
            "use-soft-float",
            "xray-ignore-loops",
            "xray-instruction-threshold",
            "xray-log-args",
            "xray-skip-entry",
            "xray-skip-exit",
        ] {
            assert_eq!(
                policy(&format!("\"{name}\"")).unwrap_err(),
                format!("@f: unsupported function attribute \"{name}\"")
            );
        }
    }

    /// A string attribute's escaped bytes are read as LLVM writes them.
    #[test]
    fn attribute_values_are_unescaped() {
        let list = attribute_list(r#""a"="x\22y" "b"="1\5C2" "c\41"="\C3\A9" "d"="\FF""#);
        let values: Vec<_> = list
            .iter()
            .map(|(name, value, _)| (name.as_str(), value.as_deref().unwrap()))
            .collect();
        assert_eq!(
            values,
            [("a", "x\"y"), ("b", "1\\2"), ("cA", "é"), ("d", "\\udcff")]
        );
    }

    /// Python's `test_explicit_preferred_vector_width`.
    #[test]
    fn explicit_preferred_vector_width() {
        for (cpu, features, prefer, required, enabled) in [
            ("znver5", "", "256", Some("256"), false),
            ("znver5", "", "128", Some("512"), true),
            ("znver5", "", "256", None, true),
            ("skylake-avx512", "", "512", Some("0"), true),
            ("skylake-avx512", "-avx512vl", "256", Some("0"), true),
            ("haswell", "", "512", Some("512"), false),
        ] {
            let required = required
                .map(|width| format!(r#" "min-legal-vector-width"="{width}""#))
                .unwrap_or_default();
            let policy = policy(&format!(
                r#""target-cpu"="{cpu}" "target-features"="{features}" "prefer-vector-width"="{prefer}"{required}"#
            ))
            .unwrap();
            assert_eq!(
                crate::x86::vector_policy::zmm_registers(&policy),
                enabled,
                "{cpu} {features} {prefer} {required}"
            );
        }
    }

    /// Python's `test_missing_required_vector_width_allows_zmm`: without "min-legal-vector-width"
    /// 512-bit values may be present, whatever width the function or its tuning prefers.
    #[test]
    fn missing_required_vector_width_allows_zmm() {
        let given = |name: &str, width: Option<&str>| {
            width.map_or(String::new(), |width| format!(r#" "{name}"="{width}""#))
        };
        for prefer in [None, Some("128"), Some("256"), Some("512")] {
            for required in [None, Some("0"), Some("256"), Some("512")] {
                let attributes = format!(
                    r#""target-cpu"="skylake-avx512"{}{}"#,
                    given("prefer-vector-width", prefer),
                    given("min-legal-vector-width", required)
                );
                assert_eq!(
                    crate::x86::vector_policy::zmm_registers(&policy(&attributes).unwrap()),
                    matches!(required, None | Some("512")) || prefer == Some("512"),
                    "{attributes}"
                );
            }
        }
    }

    /// Python's `test_preferred_vector_width_on_copies`: the widest access of a copy.
    #[test]
    fn preferred_vector_width_on_copies() {
        for (preference, width) in [(128, 128), (256, 256)] {
            let policy = policy(&format!(
                r#""target-features"="+avx2" "prefer-vector-width"="{preference}""#
            ))
            .unwrap();
            let memory = crate::x86::call_rewrites::memory_lowering_policy(&policy);
            let crate::mir::LlvmType::Vector { count, element, .. } = &memory.accesses[0].ty else {
                panic!("no vector access first");
            };
            assert_eq!(**element, crate::mir::LlvmType::Integer(8));
            assert_eq!(count * 8, width);
        }
    }

    #[test]
    fn zero_call_used_regs_kinds() {
        let policy =
            X86Policy::from_attributes(Some(r#""zero-call-used-regs"="used-gpr""#)).unwrap();
        assert_eq!(policy.zero_call_used_regs, "used-gpr");
        assert_eq!(
            X86Policy::from_attributes(None)
                .unwrap()
                .zero_call_used_regs,
            "skip"
        );
        let error =
            X86Policy::from_attributes(Some(r#""zero-call-used-regs"="unknown""#)).unwrap_err();
        assert_eq!(error, r#"unsupported "zero-call-used-regs"="unknown""#);
    }
}
