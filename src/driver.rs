//! The compilation driver: Python's `cg_test.py` for the stages that exist in Rust.
//!
//! The pipeline is the list of [`STAGES`]. LLVM input runs from the first stage on, up to a
//! stop boundary; MIR input runs the passes its options select, none by default, which only
//! parses, verifies and prints it. Stages after the last ported one are not known yet, and
//! naming one is an error saying so.
use crate::bytes::{ByteStrExt, ByteString};
use crate::isel::llvm2mir::{self, Options as TransferOptions};
use crate::llvm_ir::DataLayout;
use crate::llvm_print::ValuePrinter;
use crate::x86::available_registers::missing_register_units;
use crate::x86::registers::RegisterUnits;
use crate::{llvm_parse, llvm_transform, mir};

/// The qualified names of the ported stages, in pipeline order.
pub const STAGES: [&str; 54] = [
    "isel.debug_records.detach_debug_records",
    "x86.stack_protector.x86_protect_stack",
    "x86.strength_reduction.x86_strength_reduce",
    "isel.llvm2mir.llvm2mir",
    "x86.isel.call_rewrites.x86_rewrite_libcalls",
    "isel.vector_constants.expand_vector_constants",
    "isel.tail_returns.duplicate_returns_for_tail_calls",
    "x86.isel.boundary_values.legalize_boundary_values",
    "isel.aggregates.split_aggregates",
    "x86.isel.call_rewrites.x86_rewrite_memory_calls",
    "x86.isel.vector_legalize.legalize_x86_vectors",
    "isel.unread_loads.remove_unread_loads",
    "isel.cse.cse_constants",
    "x86.isel.lower_switch.lower_x86_switches",
    "x86.isel.lower_generic.lower_x86_mir",
    "isel.wide_integers.lower_wide_integers",
    "x86.isel.lower_selects.lower_x86_selects",
    "x86.isel.branch_conditions.split_x86_conditions",
    "x86.isel.abi_phases.plan_x86_abi",
    "isel.legalize.legalize_scalar_types",
    "x86.isel.abi_phases.materialize_x86_abi",
    "isel.legalize.legalize_scalar_operations",
    "isel.guarded_loads.sink_guarded_loads",
    "isel.generic_simplify.simplify_legalized_mir",
    "x86.isel.x86_select_instructions",
    "x86.combine.x86_combine",
    "x86.passes.x86_split_critical_edges",
    "x86.passes.x86_duplicate_return_blocks",
    "x86.passes.x86_place_operations",
    "x86.cmov_conversion.x86_convert_cmovs",
    "x86.passes.x86_schedule",
    "ir_transform.reassociate.reassociate_scheduled",
    "x86.setcc.widen_setcc",
    "x86.regalloc.x86_allocate_registers",
    "x86.stack_ssa.x86_reconstruct_stack_contents",
    "scheduler.edge_moves.hoist_edge_moves",
    "x86.setcc_spill.store_spilled_setcc",
    "x86.frame.x86_layout_frame",
    "x86.prologue_epilogue.x86_prologue_epilogue",
    "x86.passes.x86_duplicate_indirect_branches",
    "x86.late_combine.x86_late_combine",
    "x86.passes.x86_duplicate_return_blocks@2",
    "x86.vzeroupper.x86_insert_vzeroupper",
    "x86.passes.x86_merge_identical_blocks",
    "scheduler.block_layout.layout_blocks",
    "x86.passes.x86_duplicate_branch_tails",
    "x86.passes.x86_duplicate_jump_targets",
    "x86.passes.x86_duplicate_bare_returns",
    "x86.loop_order.x86_order_loop_bodies",
    "x86.false_dependencies.x86_break_false_dependencies",
    "x86.zero_call_used_regs.x86_zero_call_used_registers",
    "x86.evex.x86_use_evex_forms",
    "x86.entry_alignment.x86_align_hot_entry",
    "x86.emit.x86_emit_function",
];
const DEFAULT_TRIPLE: &str = "x86_64-unknown-linux-gnu";
const DEFAULT_DATA_LAYOUT: &str =
    "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128";

/// Why a run failed.
#[derive(Debug)]
pub enum DriverError {
    RefusedInput(String),
    PipelineOption(String),
    /// The input reader has already supplied the diagnostic's location.
    InputDiagnostic(String),
    Message(String),
    /// Python's check_mir prints all errors of the first invalid input function.
    FunctionCheck(Vec<crate::ir::VerifyError>),
    SelectionCheck(Vec<crate::ir::VerifyError>),
    ValueFlow(String),
}
use DriverError::Message;
impl std::fmt::Display for DriverError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::PipelineOption(text)
            | Self::InputDiagnostic(text)
            | Self::RefusedInput(text)
            | Self::ValueFlow(text)
            | Message(text) => f.write_str(text),
            Self::SelectionCheck(errors) => {
                f.write_str("Generic phase check failed before selection:")?;
                for error in errors {
                    write!(f, "\n  {error}")?;
                }
                Ok(())
            }
            Self::FunctionCheck(errors) => {
                f.write_str("Function check failed:")?;
                for error in errors {
                    write!(f, "\n  after parsing: {error}")?;
                }
                Ok(())
            }
        }
    }
}
impl std::error::Error for DriverError {}
type Result<T> = std::result::Result<T, DriverError>;
fn fail<T>(message: impl Into<String>) -> Result<T> {
    Err(Message(message.into()))
}
/// Run `work`, reporting an error [raised](crate::raise) in it as its error: Python's drivers
/// catch `InvalidKeywordError` and `InlineAsmRefusedError` around `main`.
fn catching_raised<T>(work: impl FnOnce() -> Result<T>) -> Result<T> {
    crate::raise::catch(work).unwrap_or_else(|error| {
        Err(match error {
            crate::raise::Raised::RefusedInput(text) => DriverError::RefusedInput(text),
            other => Message(other.to_string()),
        })
    })
}
/// Any error of the stages, by its message.
trait Context<T> {
    fn ctx(self) -> Result<T>;
}
impl<T, E: std::fmt::Debug> Context<T> for std::result::Result<T, E> {
    fn ctx(self) -> Result<T> {
        self.map_err(|error| Message(format!("{error:?}")))
    }
}
/// A parse error of LLVM IR as Python's `cg_test.py` reports its first: `line L: MSG`.
fn parse_error(error: llvm_parse::ParseError) -> DriverError {
    if error.target_header {
        DriverError::InputDiagnostic(error.to_string())
    } else {
        Message(error.to_string())
    }
}

/// Which stages run, as the options of `cg_test.py` choose them.
#[derive(Clone, Debug, Default)]
pub struct Selection {
    /// Explicit preference for assembly output. IR output always keeps names.
    pub keep_value_names: Option<bool>,
    /// `--reparse-after`: the stages after which the function is printed and read back, `all`
    /// for every stage (Python `_maybe_reparse`).
    pub reparse_after: Option<Vec<String>>,
    pub stop_before: Option<String>,
    pub stop_after: Option<String>,
    pub start_before: Option<String>,
    pub start_after: Option<String>,
    /// An exact list of passes for MIR input; `Some(vec![])` parses and prints only.
    pub run_pass: Option<Vec<String>>,
    /// Command-line replacements for the defaults of the x86 policy.
    pub policy: crate::x86::policy::PolicyOverrides,
    /// `--print-analysis`: analyses whose notes are printed with the MIR.
    pub analyses: Vec<String>,
    /// `--asm=body`: leave out the lines that frame a function's assembly.
    pub asm_body: Option<bool>,
    /// `--strip-debug-info`: remove the LLVM input's debug information before compiling.
    pub strip_debug_info: bool,
    /// `--dwarf-dump`: assemble the output and put the dump of its DWARF in place of the
    /// module's assembly.
    pub dwarf_dump: bool,
    /// `--split-dwarf-file=NAME`: write split DWARF, a skeleton unit naming NAME
    /// (`DW_AT_dwo_name`) and the rest in `.dwo` sections of the same assembly, which the
    /// assembler moves to the `.dwo` file. (`--split-dwarf-output=PATH`, where the assembler is
    /// to write it, is accepted for LLVM's interface, never recorded, and nothing is written
    /// there.)
    pub split_dwarf_file: Option<String>,
    /// `--verify-each` (or `LLPARSE_VERIFY_EACH=1`): verify the result of every pass, whatever
    /// `LLPARSE_VERIFY` says.
    pub verify_each: bool,
    /// `-function-sections`, `-data-sections` and `-unique-section-names=false`: the ELF section
    /// layout, as LLVM's backend spells the switches.
    pub sections: crate::asm_emit::elf_sections::SectionOptions,
    /// The other LLVM backend switches Clang's external code generator forwards.
    pub codegen: CodegenOptions,
}

impl Selection {
    fn keep_names(&self) -> bool {
        self.keep_value_names.unwrap_or(false)
            || self.stop_before.is_some()
            || self.stop_after.is_some()
            || self.reparse_after.is_some()
            || !self.analyses.is_empty()
            || self.dwarf_dump
    }
}

/// LLVM's backend switches beyond the section layout (Python `x86/options.py`), in
/// LLVM's spelling: `-addrsig`, `-use-ctors`, `-stack-size-section`, `-trap-unreachable`,
/// `-align-loops=N`,
/// `-stack-usage-file=PATH` and `-function-splitting=none` are taken (with
/// `-nozero-initialized-in-bss` and `-separate-named-sections` in [`Selection::sections`]); the
/// ones still unsupported are refused (`error`).
#[derive(Clone, Debug, Default)]
pub struct CodegenOptions {
    pub addrsig: bool,
    pub use_ctors: bool,
    pub stack_size_section: bool,
    /// `-trap-unreachable`: end every block that LLVM ends in `unreachable` with `ud2`, also behind
    /// a call that does not return.
    pub trap_unreachable: bool,
    /// `-align-loops=N` as given; the policy takes a valid nonzero one.
    pub align_loops: Option<i64>,
    pub stack_usage_file: Option<String>,
    /// `-function-splitting`, `none` when absent.
    pub function_splitting: Option<String>,
    /// `-x86-asm-syntax`, `att` when absent: `intel` keeps the module asm in Intel syntax and
    /// switches to AT&T for the generated code.
    pub x86_asm_syntax: Option<String>,
    /// The unsupported switches given, by their index in `UNSUPPORTED_FLAGS`.
    pub unsupported_flags: [bool; 4],
    /// The unsupported options with a value (`UNSUPPORTED_VALUES`) and their values.
    pub unsupported_values: [Option<String>; 1],
}

/// The switches the backend takes, with one dash or two, as LLVM does.
pub const SWITCHES: [&str; 6] = [
    "-addrsig",
    "-use-ctors",
    "-nozero-initialized-in-bss",
    "-stack-size-section",
    "-separate-named-sections",
    "-trap-unreachable",
];

/// `argument` with one dash if it is one of LLVM's switches written with two.
pub fn single_dash(argument: &str) -> &str {
    match argument.strip_prefix('-') {
        Some(single) if SWITCHES.contains(&single) || UNSUPPORTED_FLAGS.contains(&single) => single,
        _ => argument,
    }
}

/// LLVM switches the backend refuses, in the order they are diagnosed.
pub const UNSUPPORTED_FLAGS: [&str; 4] = [
    "-basic-block-address-map",
    "-unique-basic-block-section-names",
    "-partition-static-data-sections",
    "-call-graph-section",
];
/// LLVM options with a value the backend refuses.
pub const UNSUPPORTED_VALUES: [&str; 1] = ["-basic-block-sections"];

impl CodegenOptions {
    /// The options of `explicit` after those of `header`, as argparse reads a RUN header's
    /// options before the command line's.
    pub fn after(header: &Self, explicit: &Self) -> Self {
        let mut flags = header.unsupported_flags;
        for (flag, &given) in flags.iter_mut().zip(&explicit.unsupported_flags) {
            *flag |= given;
        }
        let values = [0].map(|i| {
            explicit.unsupported_values[i]
                .clone()
                .or_else(|| header.unsupported_values[i].clone())
        });
        Self {
            addrsig: header.addrsig || explicit.addrsig,
            use_ctors: header.use_ctors || explicit.use_ctors,
            stack_size_section: header.stack_size_section || explicit.stack_size_section,
            trap_unreachable: header.trap_unreachable || explicit.trap_unreachable,
            align_loops: explicit.align_loops.or(header.align_loops),
            stack_usage_file: explicit
                .stack_usage_file
                .clone()
                .or_else(|| header.stack_usage_file.clone()),
            function_splitting: explicit
                .function_splitting
                .clone()
                .or_else(|| header.function_splitting.clone()),
            x86_asm_syntax: explicit
                .x86_asm_syntax
                .clone()
                .or_else(|| header.x86_asm_syntax.clone()),
            unsupported_flags: flags,
            unsupported_values: values,
        }
    }

    /// Whether Clang assembles in Intel mode (`-x86-asm-syntax=intel`).
    pub fn intel_asm(&self) -> bool {
        self.x86_asm_syntax.as_deref() == Some("intel")
    }

    /// Why the options cannot be taken, if they cannot (Python `codegen_argument_error`).
    pub fn error(&self) -> Option<String> {
        for (flag, &given) in UNSUPPORTED_FLAGS.iter().zip(&self.unsupported_flags) {
            if given {
                return Some(format!("unsupported option {flag}"));
            }
        }
        for (option, value) in UNSUPPORTED_VALUES.iter().zip(&self.unsupported_values) {
            if let Some(value) = value {
                return Some(format!("unsupported option {option}={value}"));
            }
        }
        if let Some(splitting) = &self.function_splitting
            && splitting != "none"
        {
            return Some(format!(
                "unsupported option -function-splitting={splitting}"
            ));
        }
        if let Some(syntax) = &self.x86_asm_syntax
            && syntax != "att"
            && syntax != "intel"
        {
            return Some(format!("unsupported option -x86-asm-syntax={syntax}"));
        }
        if let Some(alignment) = self.align_loops
            && (!(0..1i64 << 32).contains(&alignment) || alignment & (alignment - 1) != 0)
        {
            return Some("-align-loops requires zero or a 32-bit power of two".into());
        }
        None
    }
}

#[derive(Clone, Debug, Default)]
pub struct Options {
    /// Only the definition of this function.
    pub functions: Vec<ByteString>,
    pub selection: Selection,
}

/// The qualified name for a pass written as its qualified name or its unique leaf.
pub fn resolve_stage(name: &str) -> Result<&'static str> {
    let name = match name {
        "combine" => "x86_combine",
        "placement" => "x86_place_operations",
        "schedule" => "x86_schedule",
        "critical-edges" => "x86_split_critical_edges",
        "regalloc" => "x86_allocate_registers",
        "frame" => "x86_layout_frame",
        other => other,
    };
    let mut found = STAGES
        .iter()
        .copied()
        .filter(|s| *s == name || s.rsplit('.').next() == Some(name));
    match (found.next(), found.next()) {
        (Some(stage), None) => Ok(stage),
        _ => fail(format!("unknown pass '{name}' (use --list-passes)")),
    }
}

fn resolve_pipeline_options(selection: &mut Selection) -> Result<()> {
    use DriverError::PipelineOption;
    let pass = |name: &mut String, option: &str| -> Result<()> {
        let error = |text| PipelineOption(format!("argument --{option}: {text}"));
        let stop = option.starts_with("stop-");
        if !name.is_empty() && name.bytes().all(|b| b.is_ascii_digit()) {
            if !stop {
                return Err(error("expected a pass name".into()));
            }
            if let Ok(index) = name.parse::<usize>()
                && let Some(stage) = STAGES.get(index)
            {
                *name = stage.to_string();
            }
            return Ok(());
        }
        let (base, occurrence) = match name.split_once('@') {
            Some((base, n)) if !stop => (base, Some(n)),
            _ => (name.as_str(), None),
        };
        if base == "*" {
            return Err(error("expected a pass name".into()));
        }
        let stage = resolve_stage(base).map_err(|e| error(e.to_string()))?;
        if let Some(n) = occurrence {
            let mut matches = STAGES.iter().filter(|s| s.split('@').next() == Some(stage));
            let count = matches.clone().count();
            let Some(item) = n
                .parse::<usize>()
                .ok()
                .filter(|&i| i > 0 && i <= count)
                .and_then(|i| matches.nth(i - 1))
            else {
                return Err(error(format!(
                    "invalid occurrence '{n}' for '{stage}' (expected 1..{count})"
                )));
            };
            *name = item.to_string();
        } else {
            *name = stage.to_string();
        }
        Ok(())
    };
    for name in selection.run_pass.iter_mut().flatten() {
        pass(name, "run-pass")?;
    }
    if let Some(names) = &mut selection.reparse_after
        && names.as_slice() != ["all"]
    {
        for name in names {
            pass(name, "reparse-after")?;
        }
    }
    for analysis in &selection.analyses {
        if !ANALYSES.contains(&analysis.as_str()) {
            return Err(PipelineOption(format!(
                "argument --print-analysis: unknown analysis '{analysis}' (known: {})",
                ANALYSES.join(", ")
            )));
        }
    }
    for (option, name) in [
        ("start-before", &mut selection.start_before),
        ("start-after", &mut selection.start_after),
        ("stop-after", &mut selection.stop_after),
        ("stop-before", &mut selection.stop_before),
    ] {
        if let Some(name) = name {
            pass(name, option)?;
        }
    }
    Ok(())
}

fn pipeline_selection(input: &Selection) -> Result<std::borrow::Cow<'_, Selection>> {
    use std::borrow::Cow;
    if input.run_pass.is_none()
        && input.reparse_after.is_none()
        && input.analyses.is_empty()
        && input.start_before.is_none()
        && input.start_after.is_none()
        && input.stop_before.is_none()
        && input.stop_after.is_none()
    {
        return Ok(Cow::Borrowed(input));
    }
    let mut selection = input.clone();
    resolve_pipeline_options(&mut selection)?;
    if selection.run_pass.is_some()
        && (selection.start_before.is_some() || selection.start_after.is_some())
    {
        return Err(DriverError::PipelineOption(
            "--run-pass cannot be combined with --start-before/--start-after".into(),
        ));
    }
    Ok(Cow::Owned(selection))
}

fn needs_abi_plan(first: usize) -> bool {
    let index = |name| {
        STAGES
            .iter()
            .position(|s| *s == name)
            .expect("ABI pipeline stage")
    };
    first > index("x86.isel.abi_phases.plan_x86_abi")
        && first <= index("x86.isel.x86_select_instructions")
}

/// Parse the options of a `// RUN:` header line, which are never a shell command.
pub fn header_options(text: &str) -> Result<Vec<String>> {
    let mut arguments = Vec::new();
    for line in text.lines().filter_map(|l| l.strip_prefix("// RUN:")) {
        arguments.extend(line.split_whitespace().map(str::to_string));
    }
    Ok(arguments)
}

/// The LLVM options in single-dash spelling that take a value.
pub const SINGLE_DASH_VALUES: [&str; 6] = [
    "-unique-section-names",
    "-align-loops",
    "-stack-usage-file",
    "-function-splitting",
    "-basic-block-sections",
    "-x86-asm-syntax",
];

/// Fill `selection` from `--name=value` style arguments; other arguments are returned.
pub fn parse_selection(arguments: &[String], selection: &mut Selection) -> Result<Vec<String>> {
    let rest = parse_driver_options(arguments, selection)?;
    resolve_pipeline_options(selection)?;
    Ok(rest)
}

/// Keep the pipeline names until the input has selected its target.
pub fn parse_driver_options(
    arguments: &[String],
    selection: &mut Selection,
) -> Result<Vec<String>> {
    let mut rest = Vec::new();
    let mut iter = arguments.iter();
    while let Some(argument) = iter.next() {
        let (name, inline) = match argument.split_once('=') {
            Some((name, value)) if name.starts_with("--") || SINGLE_DASH_VALUES.contains(&name) => {
                (name, Some(value.to_string()))
            }
            _ => (single_dash(argument), None),
        };
        let value = |iter: &mut std::slice::Iter<'_, String>| -> Result<String> {
            match inline.clone().or_else(|| iter.next().cloned()) {
                Some(v) => Ok(v),
                None => fail(format!("{name} requires a value")),
            }
        };
        match name {
            "--keep-value-names" | "--discard-value-names" if inline.is_none() => {
                selection.keep_value_names = Some(name == "--keep-value-names");
            }
            "--reparse-after" | "--run-pass" | "--print-analysis" => {
                let names = value(&mut iter)?
                    .split(',')
                    .filter(|n| !n.is_empty())
                    .map(str::to_owned)
                    .collect::<Vec<_>>();
                match name {
                    "--reparse-after" => selection.reparse_after = Some(names),
                    "--run-pass" => selection.run_pass = Some(names),
                    _ => selection.analyses.extend(names),
                }
            }
            "--stop-before" => selection.stop_before = Some(value(&mut iter)?),
            "--stop-after" => selection.stop_after = Some(value(&mut iter)?),
            "--start-before" => selection.start_before = Some(value(&mut iter)?),
            "--start-after" => selection.start_after = Some(value(&mut iter)?),
            "--check-regalloc" => selection.policy.check_regalloc = true,
            "--emit" | "--emit-cost" => {}
            "--asm" => {
                selection.asm_body = Some(match value(&mut iter)?.as_str() {
                    "body" => true,
                    "full" => false,
                    other => {
                        return fail(format!("{name}: expected 'body' or 'full', not '{other}'"));
                    }
                });
            }
            "--scheduler" => {
                let text = value(&mut iter)?;
                selection.policy.pressure_scheduler = Some(match text.as_str() {
                    "pressure" => true,
                    "current" => false,
                    _ => return fail(format!("{name}: expected 'current' or 'pressure'")),
                });
            }
            "--regalloc-experiment" => {
                let name = value(&mut iter)?;
                if ![
                    "call-exchange",
                    "join-drops-slot",
                    "join-slot-whole-chain",
                    "join-skips-memory",
                    "dispatch-keeps-rare-reads",
                    "dispatch-counts-any-read",
                    "dispatch-keeps-recipes",
                    "dispatch-nearest-reader",
                    "defer-guarded-recipes",
                    "join-hint-any-edge",
                    "entry-admits-unread",
                    "entry-unread-to-memory",
                    "unread-out-first",
                    "keep-addresses",
                    "entry-takes-clobbered",
                ]
                .contains(&name.as_str())
                {
                    return fail(format!("{name}: unknown regalloc experiment"));
                }
                selection.policy.regalloc_experiments.push(name);
            }
            "--disambiguation" => {
                let text = value(&mut iter)?;
                let policy = crate::isel::memory_disambiguate::DisambiguationPolicy::named(&text)
                    .ok_or_else(|| {
                    Message(format!(
                        "{name}: '{text}' is not one of all, same-base, objects, none"
                    ))
                })?;
                selection.policy.disambiguation = Some(policy);
            }
            "--tail-duplication" | "--branch-tail-duplication" => {
                let text = value(&mut iter)?;
                let limit = text
                    .parse()
                    .map_err(|_| Message(format!("{name}: '{text}' is not a number")))?;
                if name == "--tail-duplication" {
                    selection.policy.tail_duplication = Some(limit);
                } else {
                    selection.policy.branch_tail_duplication = Some(limit);
                }
            }
            "--x86-isel-am-protect" => selection.policy.isel_am_protect = Some(true),
            "--no-x86-isel-am-protect" => selection.policy.isel_am_protect = Some(false),
            "--x86-isel-am-latency-folds" => selection.policy.isel_am_latency_folds = Some(true),
            "--no-x86-isel-am-latency-folds" => {
                selection.policy.isel_am_latency_folds = Some(false)
            }
            "--x86-stack-argument-homes" => selection.policy.stack_argument_homes = Some(true),
            "--no-x86-stack-argument-homes" => selection.policy.stack_argument_homes = Some(false),
            "--loop-latency-order" => selection.policy.loop_latency_order = Some(true),
            "--no-loop-latency-order" => selection.policy.loop_latency_order = Some(false),
            "--merge-equal-arguments" => selection.policy.merge_equal_arguments = Some(true),
            "--no-merge-equal-arguments" => selection.policy.merge_equal_arguments = Some(false),
            "--demand-placement" => selection.policy.demand_placement = true,
            "--no-demand-placement" => selection.policy.demand_placement = false,
            "--no-flag-reuse" => selection.policy.reuse_flags = Some(false),
            "--carry-loop-invariants" => selection.policy.carry_loop_invariants = Some(true),
            "--no-carry-loop-invariants" => selection.policy.carry_loop_invariants = Some(false),
            "--reassociate" => selection.policy.reassociate = Some(true),
            "--carried-readers-unreached" => {
                selection.policy.carried_readers_unreached = Some(true)
            }
            "--no-carried-readers-unreached" => {
                selection.policy.carried_readers_unreached = Some(false)
            }
            "--no-reassociate" => selection.policy.reassociate = Some(false),
            "--reassociate-lengthen" => selection.policy.reassociate_lengthen = Some(true),
            "--no-reassociate-lengthen" => selection.policy.reassociate_lengthen = Some(false),
            "--stack-coloring" => selection.policy.stack_coloring = Some(true),
            "--no-stack-coloring" => selection.policy.stack_coloring = Some(false),
            "--enable-tlsdesc" => selection.policy.tls_descriptors = true,
            "--relocation-model" => {
                selection.policy.static_relocation = match value(&mut iter)?.as_str() {
                    "pic" => false,
                    "static" => true,
                    other => {
                        return fail(format!(
                            "{name}: invalid choice: '{other}' (choose from 'pic', 'static')"
                        ));
                    }
                };
            }
            "--object-format" => {
                use crate::x86::policy::ObjectFormat;
                selection.policy.object_format = match value(&mut iter)?.as_str() {
                    "auto" => None,
                    "elf" => Some(ObjectFormat::Elf),
                    "macho" => Some(ObjectFormat::MachO),
                    "coff" => Some(ObjectFormat::Coff),
                    other => return fail(format!("{name}: unknown format '{other}'")),
                };
            }
            "--no-cmov-conversion" => selection.policy.cmov_conversion = Some(false),
            "--no-merge-blocks" => selection.policy.merge_blocks = Some(false),
            "--no-prologue-spill-pushes" => selection.policy.prologue_spill_pushes = Some(false),
            "--compact-frame" => selection.policy.compact_frame = Some(true),
            "--no-select-diamonds" => selection.policy.select_diamonds = Some(false),
            "--fp80-stack-regions" => selection.policy.fp80_stack_regions = Some(true),
            "--no-fp80-stack-regions" => selection.policy.fp80_stack_regions = Some(false),
            "--verify-each" => selection.verify_each = true,
            "--no-place-fold" => {
                let fold = value(&mut iter)?;
                if !crate::x86::passes::PLACE_FOLDS.contains(&fold.as_str()) {
                    return fail(format!(
                        "{name}: '{fold}' is not one of {}",
                        crate::x86::passes::PLACE_FOLDS.join(", ")
                    ));
                }
                selection.policy.disabled_place_folds.push(fold);
            }
            "--early-tail-duplication-frame-frequency" => {
                let text = value(&mut iter)?;
                let frequency = text
                    .parse()
                    .map_err(|_| Message(format!("{name}: '{text}' is not a number")))?;
                selection.policy.early_tail_duplication_frame_frequency = Some(frequency);
            }
            "-nozero-initialized-in-bss" => selection.sections.nozero_bss = true,
            "-separate-named-sections" => selection.sections.separate_named = true,
            "-addrsig" => selection.codegen.addrsig = true,
            "-use-ctors" => selection.codegen.use_ctors = true,
            "-stack-size-section" => selection.codegen.stack_size_section = true,
            "-trap-unreachable" => selection.codegen.trap_unreachable = true,
            "-align-loops" => {
                let text = value(&mut iter)?;
                let alignment: i64 = text.parse().map_err(|_| {
                    Message(format!(
                        "argument -align-loops: invalid int value: '{text}'"
                    ))
                })?;
                selection.codegen.align_loops = Some(alignment);
            }
            "-stack-usage-file" => selection.codegen.stack_usage_file = Some(value(&mut iter)?),
            "-function-splitting" => selection.codegen.function_splitting = Some(value(&mut iter)?),
            "-basic-block-sections" => {
                selection.codegen.unsupported_values[0] = Some(value(&mut iter)?)
            }
            "-x86-asm-syntax" => selection.codegen.x86_asm_syntax = Some(value(&mut iter)?),
            _ if UNSUPPORTED_FLAGS.contains(&name) => {
                let index = UNSUPPORTED_FLAGS.iter().position(|f| *f == name).unwrap();
                selection.codegen.unsupported_flags[index] = true;
            }
            "-function-sections" => selection.sections.functions = true,
            "-data-sections" => selection.sections.data = true,
            "-unique-section-names" => {
                selection.sections.unique_names = match value(&mut iter)?.as_str() {
                    "true" => true,
                    "false" => false,
                    other => {
                        return fail(format!(
                            "{name}: invalid choice: '{other}' (choose from 'true', 'false')"
                        ));
                    }
                };
            }
            "--strip-debug-info" => selection.strip_debug_info = true,
            "--dwarf-dump" => selection.dwarf_dump = true,
            "--split-dwarf-file" => selection.split_dwarf_file = Some(value(&mut iter)?),
            "--split-dwarf-output" => {
                value(&mut iter)?;
            }
            "--layout-ties" => {
                let text = value(&mut iter)?;
                let ties = crate::scheduler::block_layout::LayoutTies::named(&text).ok_or_else(|| {
                    Message(format!(
                        "{name}: '{text}' is not one of not-taken, taken, taken-diamonds, ladders"
                    ))
                })?;
                selection.policy.layout_ties = Some(ties);
            }
            "--line-run-rounds" | "--line-run-entry-jump" => {
                let text = value(&mut iter)?;
                let number = text
                    .parse()
                    .map_err(|_| Message(format!("{name}: '{text}' is not a number")))?;
                if name == "--line-run-rounds" {
                    selection.policy.line_run_rounds = Some(number);
                } else {
                    selection.policy.line_run_entry_jump = Some(number);
                }
            }
            "--common-tails" => {
                let text = value(&mut iter)?;
                let count = text
                    .parse()
                    .map_err(|_| Message(format!("{name}: '{text}' is not a number")))?;
                selection.policy.common_tails = Some(count);
            }
            "--common-short-tails" => {
                let text = value(&mut iter)?;
                let count = text
                    .parse()
                    .map_err(|_| Message(format!("{name}: '{text}' is not a number")))?;
                selection.policy.common_short_tails = Some(count);
            }
            "--common-tail-frequency" => {
                let text = value(&mut iter)?;
                let frequency = text
                    .parse()
                    .map_err(|_| Message(format!("{name}: '{text}' is not a number")))?;
                selection.policy.common_tail_frequency = Some(frequency);
            }
            "--early-tail-duplication" => {
                let text = value(&mut iter)?;
                let limit = text
                    .parse()
                    .map_err(|_| Message(format!("{name}: '{text}' is not a number")))?;
                selection.policy.early_tail_duplication = Some(limit);
            }
            _ => rest.push(argument.clone()),
        }
    }
    Ok(rest)
}

/// The text of an input, dropped as soon as it is parsed: a caller that hands over its buffer has
/// it freed before the passes run, one that lends it keeps it.
type InputText<'a> = Box<dyn AsRef<[u8]> + Send + 'a>;

/// Compile LLVM IR text through the selected stages and print the result. Text passed by value
/// (a `Vec<u8>`) is freed once it is parsed.
pub fn compile_llvm(text: impl AsRef<[u8]> + Send, options: &Options) -> Result<ByteString> {
    let text: InputText = Box::new(text);
    crate::deep_stack::run(|| {
        catching_raised(|| compile_llvm_marked(text, options)).map(|(text, _)| text)
    })
}

/// Where each function's output, and with `None` the module's, starts in assembly.
pub type OutputMarks = Vec<(Option<ByteString>, usize)>;

fn compile_llvm_marked(
    text: InputText<'_>,
    options: &Options,
) -> Result<(ByteString, OutputMarks)> {
    if options.selection.verify_each {
        VERIFY_EACH.store(true, std::sync::atomic::Ordering::Relaxed);
    }
    let selection = &options.selection;
    let mut llvm = timing::time("(parse LLVM)", || {
        llvm_parse::parse_module_with_resolver(
            (*text).as_ref(),
            // Python keeps intrinsic declarations as written.
            llvm_parse::ParseOptions {
                discard_value_names: !selection.keep_names(),
                llvm_intrinsic_attributes: false,
                python_declarations: true,
                python_constant_pooling: true,
                ..Default::default()
            },
            mir::targets::resolve_target,
        )
    })
    .map_err(parse_error)?;
    drop(text);
    let selection = pipeline_selection(selection)?;
    if selection.run_pass.is_some() {
        return fail("--run-pass takes MIR input");
    }
    let index = |name: &Option<String>| {
        name.as_deref()
            .and_then(|n| STAGES.iter().position(|s| *s == n))
    };
    // The stages that run: [first, last).
    let last = index(&selection.stop_before)
        .or_else(|| index(&selection.stop_after).map(|i| i + 1))
        .unwrap_or(STAGES.len());
    if selection.start_before.is_some() || selection.start_after.is_some() {
        return Err(DriverError::PipelineOption(
            "--start-before/--start-after require MIR input".into(),
        ));
    }
    timing::time("(shrink LLVM tables)", || llvm.shrink_tables());
    if selection.strip_debug_info {
        crate::isel::debug_records::strip_debug_info(&mut llvm).ctx()?;
    }
    // Python's debug writer looks at the module before the records are taken off the code.
    let debug_files_md5 = (!crate::debuginfo::metadata::debug_units(&llvm).is_empty())
        .then(|| crate::debuginfo::module::all_debug_files_md5(&llvm));
    // Globals without a name (`@0`) are named `__unnamed_N` as LLVM does, before anything else:
    // code and data refer to globals by name (Python `name_unnamed_globals`).
    {
        let values = crate::asm_emit::data::global_values(&llvm);
        let names: Vec<ByteString> = values
            .iter()
            .map(|&v| llvm.name(v).ok().flatten().unwrap_or_default().into())
            .collect();
        let renamed = crate::asm_emit::format::name_unnamed_globals(&names);
        for ((&value, old), new) in values.iter().zip(&names).zip(renamed) {
            if old.is_empty() {
                llvm.set_value_name(value, Some(new.into_bytes().into()))
                    .ctx()?;
            }
        }
    }
    // `-addrsig`: the snapshot of the use lists, before any pass changes them.
    let addrsig =
        options.selection.codegen.addrsig.then(|| {
            crate::asm_emit::addrsig::address_significant_symbols(&llvm, &Default::default())
        });
    let layout =
        DataLayout::for_module_with_default(&llvm, llvm_transform::x86_default_data_layout());
    // Functions are numbered in the module, selected or not (the numbers label jump tables).
    let (targets, numbers): (Vec<_>, Vec<usize>) = llvm
        .functions()
        .filter(|(_, f)| !f.declaration)
        .enumerate()
        .filter(|(_, (_, f))| {
            options.functions.is_empty()
                || options.functions.iter().any(|name| {
                    llvm.name(f.value).ok().flatten().unwrap_or_default() == name.as_bytes()
                })
        })
        .map(|(number, (id, _))| (id, number))
        .unzip();
    if !options.functions.is_empty() && targets.is_empty() {
        return fail(format!(
            "no definition of @{}",
            options
                .functions
                .iter()
                .map(|name| name.escaped().to_string())
                .collect::<Vec<_>>()
                .join(", @")
        ));
    }
    // What the debug records said, which the first stage takes off each LLVM function and the
    // transfer puts on its MIR function.
    let mut detached = crate::hash::HashMap::default();
    let mut probes = crate::hash::HashMap::default();
    // Python compiles function by function: when it writes the first data block, the functions
    // to come still have their `llvm.dbg.*` calls, whose callees that block declares.
    let mut debug_callees = Vec::new();
    // A naked function runs no stage but the transfer and emission; its body is checked before
    // any LLVM operation can be simplified away.
    let naked: crate::hash::HashSet<_> = targets
        .iter()
        .copied()
        .filter(|&f| crate::x86::naked::is_naked_function(&llvm, f))
        .collect();
    // Python checks a function's attributes and naked body at the start of its own pipeline:
    // when the functions are transferred one by one, each just before its transfer
    // (`Transfer::next`), so that an earlier function's errors come first; here when the
    // pipeline stops before the transfer.
    if last < 4 {
        for &function in &targets {
            check_function(&llvm, function, naked.contains(&function))?;
        }
    }
    // The data block that starts the file holds what the functions still to come need, as
    // Python's first `write_mir` finds them: untouched, before any of their stages has run.
    let later_roots = if last >= 4 {
        llvm2mir::llvm_references(&llvm, &targets[targets.len().min(1)..]).ctx()?
    } else {
        Vec::new()
    };
    if last >= 1 {
        for (position, &function) in targets.iter().enumerate() {
            if position > 0 {
                debug_callees
                    .extend(crate::isel::debug_records::debug_callees(&llvm, function).ctx()?);
            }
            if naked.contains(&function) {
                continue;
            }
            let debug = timing::time(STAGES[0], || {
                let blocks = crate::isel::pseudo_probes::detach_pseudo_probes(&mut llvm, function)?;
                if !blocks.is_empty() {
                    probes.insert(function, blocks);
                }
                crate::isel::debug_records::detach_debug_records(&mut llvm, function)
            })
            .ctx()?;
            detached.insert(function, debug);
        }
    }
    if last >= 2 {
        for &function in &targets {
            if naked.contains(&function) {
                continue;
            }
            timing::time(STAGES[1], || {
                crate::x86::stack_protector::x86_protect_stack(&mut llvm, function)
            })
            .map_err(Message)?;
        }
        llvm_transform::verify_module_between_passes(&llvm).ctx()?;
    }
    if last >= 3 {
        for &function in &targets {
            if naked.contains(&function) {
                continue;
            }
            timing::time(STAGES[2], || -> Result<()> {
                // A function without loops needs no LLVM preparation.
                // (Loops through an indirect branch are not found by the loop analysis here.)
                let indirect = llvm.function(function).ctx()?.blocks().iter().any(|&b| {
                    llvm.block(b)
                        .ok()
                        .and_then(|b| b.instructions().last().copied())
                        .is_some_and(|i| {
                            llvm.instruction(i)
                                .is_ok_and(|i| i.opcode == crate::llvm_ir::Opcode::IndirectBr)
                        })
                });
                // Python asks `function_loops`: its natural loops, as LLVM's LoopInfo.
                let loop_free = {
                    let _loops = crate::llvm_ir::CycleLoops::enable();
                    llvm.loop_info(function).ctx()?.loops().is_empty()
                };
                if !indirect && loop_free {
                    return Ok(());
                }
                let before = llvm_transform::snapshot_values(&llvm, function).ctx()?;
                llvm_transform::x86_strength_reduce_with_layout(&mut llvm, function, &layout)
                    .ctx()?;
                llvm_transform::uniquify_new_names(&mut llvm, function, &before).ctx()?;
                Ok(())
            })?;
        }
        llvm_transform::verify_module_between_passes(&llvm).ctx()?;
    }
    // A stop at a stage skipped by a naked function never fires for it.
    // Keep the intervening LLVM definitions in input order, transferring
    // only the naked functions with their original assembly numbers.
    let stop_llvm = last < 4 && selection.stop_before.as_deref() != Some(STAGES[3]);
    if last < 4 && (!stop_llvm || naked.is_empty()) {
        return crate::llvm_print::print_module(&llvm)
            .ctx()
            .map(|text| (text.into(), Vec::new()));
    }
    let (targets, numbers, stopped) = if stop_llvm {
        let mut groups = vec![Vec::new()];
        let mut emit = Vec::new();
        for (function, number) in targets.into_iter().zip(numbers) {
            if naked.contains(&function) {
                emit.push((function, number));
                groups.push(Vec::new());
            } else {
                groups
                    .last_mut()
                    .unwrap()
                    .push(crate::llvm_ir::ModuleItem::Function(function));
            }
        }
        let (targets, numbers) = emit.into_iter().unzip();
        (
            targets,
            numbers,
            crate::llvm_print::stopped_functions(&llvm, groups).ctx()?,
        )
    } else {
        (targets, numbers, Vec::new())
    };
    let triple = target_triple(&llvm, DEFAULT_TRIPLE)?;
    let data_layout = llvm
        .target_data_layout_text()
        .map_or_else(|| DEFAULT_DATA_LAYOUT.to_string(), str::to_string);
    // Python lowers `__builtin_setjmp`/`__builtin_longjmp` at the start of each transfer.
    let mut receivers = crate::hash::HashMap::default();
    for &function in &targets {
        receivers.insert(
            function,
            llvm_transform::returns_twice::lower_builtin_sjlj(&mut llvm, function)
                .map_err(Message)?,
        );
    }
    let mut module = mir::Module::new(mir::MIRTarget {
        triple,
        data_layout,
    });
    module.debug_files_md5 = debug_files_md5;
    module.addrsig = addrsig;
    // A stop right after the transfer keeps the first function's definition whole, as its
    // stages left it, and so the data block needs what it refers to too. Later, the function in
    // hand has been transferred and its definition stripped.
    let mut roots = if last == 4 {
        llvm2mir::llvm_references(&llvm, &targets[..targets.len().min(1)]).ctx()?
    } else {
        Vec::new()
    };
    // When the first definitions went straight to assembly, the first MIR
    // data block still declares them, as Python's write_mir does.
    if last > 4 && last < STAGES.len() {
        for &id in targets.iter().take_while(|id| naked.contains(id)) {
            roots.push(llvm.function(id).ctx()?.value);
        }
    }
    roots.extend(later_roots);
    for callee in debug_callees {
        if !roots.contains(&callee) {
            roots.push(callee);
        }
    }
    // The transfer runs as the first stage of each function's own pipeline, as Python's
    // `cg_function` does: the module holds the MIR of one function at a time (its arena is freed
    // once it is written), and what the passes of one function add to the data is there when the
    // next one is transferred.
    let printing = ValuePrinter::new(&llvm).ctx()?.into_state();
    module.set_data(llvm);
    // The printer's naming of the module, which the transfer keeps between functions, is the
    // one the load folding reads initializers with: one naming, one constant plan.
    module.initializers.borrow_mut().printing = Some(printing);
    let mut transfer = Transfer {
        stopped,
        targets,
        naked,
        detached,
        probes,
        receivers,
        sections: options.selection.sections.enabled(),
    };
    // The data block of a transfer that stops here holds everything the functions reach.
    let extra = roots;
    write_functions(
        &mut module,
        3..last,
        extra,
        &selection,
        false,
        numbers,
        Some(&mut transfer),
    )
}

/// What the transfer of the functions of an LLVM module needs, one function at a time.
struct Transfer {
    stopped: Vec<String>,
    targets: Vec<crate::llvm_ir::FunctionId>,
    naked: crate::hash::HashSet<crate::llvm_ir::FunctionId>,
    /// Block probes detached before the debug records.
    probes:
        crate::hash::HashMap<crate::llvm_ir::FunctionId, crate::isel::pseudo_probes::BlockProbes>,
    /// What the debug records said, which the first stage took off each LLVM function.
    detached: crate::hash::HashMap<crate::llvm_ir::FunctionId, Option<mir::FunctionDebug>>,
    /// The receivers of `__builtin_setjmp` that lowering found in each function.
    receivers: crate::hash::HashMap<crate::llvm_ir::FunctionId, Vec<crate::llvm_ir::BlockId>>,
    sections: bool,
}

impl Transfer {
    /// Transfer function `index` of the targets into `module`, where it becomes function
    /// `index`, and simplify it (Python's `llvm2mir(simplify=True)`); with the ELF section
    /// layout, give it its text section prefix, from its attributes and profile, read off the
    /// simplified CFG.
    fn next(&mut self, module: &mut mir::Module, index: usize) -> Result<()> {
        let function = self.targets[index];
        check_function(
            module.data.as_ref().expect("the module's data"),
            function,
            self.naked.contains(&function),
        )?;
        let llvm = module.data.take().expect("the module's data");
        let transferred = {
            // What the value printer worked out about the module, kept between functions in the
            // module's initializer cache (`InitializerCache::printing`).
            let state = module.initializers.borrow_mut().printing.take();
            let printer = ValuePrinter::resume(&llvm, state.expect("the printer's state"));
            // The x86 policy's features decide which wide intrinsics join the reads.
            let features = llvm2mir::policy_attribute_text(&llvm, &printer, function)
                .ok()
                .and_then(|text| {
                    crate::x86::policy::X86Policy::from_attributes(text.as_deref()).ok()
                })
                .map(|policy| policy.features);
            let options = TransferOptions {
                parallel_memory_free_intrinsics: features
                    .map(|f| crate::x86::wide_intrinsics::parallel_wide_intrinsics(&f))
                    .unwrap_or_default(),
                probes: self.probes.remove(&function).unwrap_or_default(),
                receivers: self.receivers.remove(&function).unwrap_or_default(),
                ..TransferOptions::default()
            };
            let result = llvm2mir::llvm2mir(&llvm, &printer, function, module, &options);
            module.initializers.borrow_mut().printing = Some(printer.into_state());
            result
        };
        module.data = Some(llvm);
        transferred.map_err(|error| Message(error.to_string()))?;
        debug_assert_eq!(module.functions.len(), index + 1);
        if let Some(debug) = self.detached.remove(&function) {
            module.functions[index].debug = debug;
        }
        simplify_transferred(module, index)?;
        let data = module.data.as_ref().expect("the module's data");
        llvm2mir::record_profile_counts(
            data,
            function,
            &module.contexts[index],
            &mut module.functions[index],
        );
        if self.sections {
            let mir::Module {
                contexts,
                functions,
                data,
                ..
            } = module;
            let llvm = data.as_ref().expect("the module's data");
            functions[index].section_prefix =
                crate::asm_emit::elf_sections::function_section_prefix(
                    llvm,
                    function,
                    &contexts[index],
                    &functions[index],
                );
        }
        // What follows reads MIR: whatever still reaches the LLVM function finds a declaration,
        // whose body is given back (Python's `strip_definition`).
        module
            .data
            .as_mut()
            .expect("the module's data")
            .strip_definition(function)
            .ctx()?;
        Ok(())
    }
}

/// The checks at the start of a function's pipeline: Python's `x86_policy()` refuses unknown
/// attributes and those of parameters it cannot pass, then the body of a naked function is checked.
fn check_function(
    llvm: &crate::llvm_ir::Module,
    function: crate::llvm_ir::FunctionId,
    naked: bool,
) -> Result<()> {
    crate::x86::policy::check_attributes(llvm, function).map_err(DriverError::RefusedInput)?;
    crate::x86::policy::check_llvm_parameters(llvm, function).map_err(DriverError::RefusedInput)?;
    if naked {
        crate::x86::naked::check_naked_body(llvm, function).map_err(Message)?;
    }
    Ok(())
}

/// Run the MIR passes `stages` on each function in turn, as the driver does: a function is
/// done, and written, before the next one starts; with `transfer`, it is transferred from LLVM
/// first.
fn write_functions(
    module: &mut mir::Module,
    stages: impl Iterator<Item = usize> + Clone,
    mut extra: Vec<crate::llvm_ir::ValueId>,
    selection: &Selection,
    from_mir: bool,
    numbers: Vec<usize>,
    mut transfer: Option<&mut Transfer>,
) -> Result<(ByteString, OutputMarks)> {
    // `-align-loops=N` replaces the loop alignment of the policy.
    let mut overrides = selection.policy.clone();
    overrides.align_loops = selection
        .codegen
        .align_loops
        .filter(|&alignment| alignment > 0)
        .map(|alignment| alignment as usize);
    overrides.trap_unreachable |= selection.codegen.trap_unreachable;
    let overrides = &overrides;
    crate::x86::policy::set_active_overrides(overrides);
    if selection.sections.enabled() {
        let object_format = selection
            .policy
            .object_format
            .unwrap_or_else(|| crate::x86::policy::module_object_format(&module.target.triple));
        if object_format != crate::x86::policy::ObjectFormat::Elf {
            return fail("section layout options require an ELF target");
        }
    }
    let codegen = &selection.codegen;
    if (codegen.addrsig || codegen.stack_size_section || codegen.use_ctors)
        && selection
            .policy
            .object_format
            .unwrap_or_else(|| crate::x86::policy::module_object_format(&module.target.triple))
            != crate::x86::policy::ObjectFormat::Elf
    {
        return fail("specified codegen flags require ELF");
    }
    if codegen.addrsig && module.addrsig.is_none() {
        // MIR without a snapshot: the uses of the data, and what the functions refer to.
        if let Some(data) = &module.data {
            let uses: crate::hash::HashSet<ByteString> = module
                .functions
                .iter()
                .zip(&module.contexts)
                .flat_map(|(f, context)| {
                    crate::mir_print::function_references(context, f, data, false)
                })
                .filter_map(|value| data.name(value).ok().flatten().map(ByteString::from))
                .collect();
            module.addrsig = Some(crate::asm_emit::addrsig::address_significant_symbols(
                data, &uses,
            ));
        }
    }
    if selection.sections.enabled() {
        // The section layout keeps what `llvm.used` retains, so the data block names it.
        if let Some(used) = module
            .data
            .as_ref()
            .and_then(|data| data.named_global(b"llvm.used"))
            && !extra.contains(&used)
        {
            extra.push(used);
        }
    }
    let (mut printer, mut header) = crate::mir_print::FilePrinter::new(module, extra);
    // With LLPARSE_KEEP_GOING a function a stage cannot handle is reported on standard error
    // (`unsupported @name: message`) and left out, so that the others can be compared.
    let keep_going = std::env::var_os("LLPARSE_KEEP_GOING").is_some();
    // With the emit stage the output is assembly, not MIR (Python's last stage).
    let emit_stage = STAGES
        .iter()
        .position(|s| *s == "x86.emit.x86_emit_function");
    let emitting = emit_stage.is_some_and(|e| stages.clone().any(|s| s == e));
    // Python filters the pipeline before testing for a stop. For naked
    // functions only transfer and emission can observe a stop boundary.
    let skipped_stop =
        (!from_mir || selection.start_before.is_some() || selection.start_after.is_some())
            && selection
                .stop_before
                .as_ref()
                .or(selection.stop_after.as_ref())
                .is_some_and(|stop| stop != STAGES[3] && stop != "x86.emit.x86_emit_function");
    let mut writer = crate::x86::emit::AsmWriter::with_split_dwarf(
        module,
        selection.split_dwarf_file.as_deref(),
    );
    if let Some(error) = writer.debug_error.take() {
        return fail(error);
    }
    if selection.sections.enabled() {
        let retained = module
            .data
            .as_ref()
            .or(writer.data_ir.as_ref())
            .map(|ir| {
                crate::asm_emit::elf_sections::retained_names(ir, |value| {
                    writer.global_names.name(ir, value)
                })
            })
            .unwrap_or_default();
        writer.sections = Some(crate::asm_emit::elf_sections::ElfSections::new(
            selection.sections,
            retained,
        ));
    }
    if codegen.stack_size_section {
        writer.stack_sizes = Some(Default::default());
    }
    if codegen.stack_usage_file.is_some() {
        writer.stack_usage = Some(ByteString::new());
        writer.input_name = STACK_USAGE.with(|usage| usage.borrow().0.clone());
    }
    writer.use_ctors = codegen.use_ctors;
    writer.intel_asm = codegen.intel_asm();
    if codegen.addrsig {
        writer.addrsig = Some(module.addrsig.clone().unwrap_or_default());
    }
    // Python writes the bare body for MIR input, the framing lines for LLVM input. With
    // `--dwarf-dump` the assembler reads all of it, and the body is cut out of the result.
    let asm_body = selection.asm_body.unwrap_or(from_mir);
    writer.asm_body = asm_body && !selection.dwarf_dump;
    writer.fp80_stack_regions = selection.policy.fp80_stack_regions.unwrap_or(true);
    writer.numbers = numbers;
    let plan_first = from_mir && stages.clone().next().is_some_and(needs_abi_plan);
    let count = match &transfer {
        Some(transfer) => transfer.targets.len(),
        None => module.functions.len(),
    };
    for index in 0..count {
        if let Some(transfer) = transfer.as_deref_mut() {
            if let Some(text) = transfer.stopped.get(index) {
                writer.out.push_str(text);
            }
            timing::time(STAGES[3], || transfer.next(module, index))?;
        }
        let emit_naked = skipped_stop && crate::x86::naked::is_naked(&module.functions[index]);
        if plan_first && !emit_naked {
            crate::x86::abi::plan_x86_abi(module, index).map_err(Message)?;
        }
        // Refuse unsupported attributes when deciding the policy, before the first pass.
        if module.functions[index].policy.is_none() {
            module.functions[index].policy = Some(
                crate::x86::policy::X86Policy::decide_for_function(
                    &module.functions,
                    index,
                    &module.target,
                    module.data.as_ref(),
                )
                .map_err(DriverError::RefusedInput)?,
            );
        }
        // For LLVM, cold_policy runs after command-line overrides. For
        // parsed MIR the profile has already been applied before the options.
        if from_mir && let Some(policy) = &mut module.functions[index].policy {
            overrides.apply_return_limits(policy);
        }
        if let Err(error) = run_stages(
            module,
            stages.clone(),
            index,
            overrides,
            selection.reparse_after.as_deref(),
        ) {
            if !keep_going {
                return Err(error);
            }
            eprintln!(
                "unsupported @{}: {error}",
                module.functions[index].name.escaped()
            );
            continue;
        }
        {
            let mir::Module {
                contexts,
                functions,
                ..
            } = module;
            let context = &mut contexts[index];
            mir::finalize_frame_names(context, &mut functions[index]);
        }
        if emitting || emit_naked {
            if let Err(error) = timing::time("x86.emit.x86_emit_function", || {
                crate::x86::emit::emit_function(module, index, &mut writer)
            }) {
                if !keep_going {
                    return Err(Message(error));
                }
                eprintln!(
                    "unsupported @{}: {error}",
                    module.functions[index].name.escaped()
                );
            }
            // The function's arena is done with: the rest of the module's assembly needs
            // only the function list.
            module.contexts[index] = mir::Context::default();
            continue;
        }
        let notes = analysis_notes(module, index, &selection.analyses)?;
        writer.out.push_bytes(&header);
        header.clear();
        writer.out.push_bytes(&timing::time("(print MIR)", || {
            printer.function_with_notes(module, index, &notes)
        }));
        // As after emission: printed, the function's arena is done with.
        module.contexts[index] = mir::Context::default();
    }
    if let Some(text) = transfer.as_ref().and_then(|t| t.stopped.last()) {
        writer.out.push_str(text);
    }
    if let Some(rows) = writer.stack_usage.take() {
        STACK_USAGE.with(|usage| usage.borrow_mut().1 = rows);
    }
    // From MIR, what follows the functions is written after one of them, or for a module of
    // file-scope assembly or an address-significance table alone when the pipeline runs to its
    // end (Python `main`).
    let finish = !from_mir
        || writer.emitted
        || (module.functions.is_empty()
            && (codegen.addrsig
                || module
                    .data
                    .as_ref()
                    .or(writer.data_ir.as_ref())
                    .is_some_and(|data| !data.module_asm().is_empty()))
            && selection.stop_before.is_none()
            && selection.stop_after.is_none());
    if (emitting || writer.emitted) && finish {
        timing::time("(emit module data)", || {
            crate::x86::emit::finish_module(module, &mut writer)
        })
        .map_err(Message)?;
        if selection.dwarf_dump {
            let dumped = with_dwarf_dump(&writer.out, &writer.marks)?;
            if asm_body {
                return Ok(crate::x86::emit::asm_body_view(&dumped, &writer.marks));
            }
            return Ok((dumped, writer.marks));
        }
        return Ok((writer.out, writer.marks));
    }
    Ok((
        if writer.out.is_empty() {
            header
        } else {
            writer.out
        },
        Vec::new(),
    ))
}

/// The notes the requested analyses make about a finished function, each with its short name.
fn analysis_notes(
    module: &mir::Module,
    index: usize,
    analyses: &[String],
) -> Result<Vec<(String, mir::notes::Notes)>> {
    let function = &module.functions[index];
    let mut result = Vec::new();
    if analyses.is_empty() {
        return Ok(result);
    }
    let policy = crate::x86::policy::X86Policy::of_function(function).map_err(Message)?;
    for name in analyses {
        let notes = one_analysis(name, &module.contexts[index], function, &policy)?;
        result.push((name.rsplit('.').next().unwrap_or(name).to_string(), notes));
    }
    Ok(result)
}

/// The analyses `--print-analysis` prints notes of (Python's `ANALYSES`), in Python's order.
pub const ANALYSES: [&str; 10] = [
    "x86.unwind.cfi_rows",
    "x86.lsda.exception_table",
    "regalloc.liveness",
    "regalloc.pressure",
    "regalloc.loops",
    "regalloc.flow",
    "regalloc.state",
    "cfg.frequency",
    "cfg.dominators",
    "cfg.postdominators",
];

/// The notes of the analysis `name` about `function`.
fn one_analysis(
    name: &str,
    context: &mir::Context,
    function: &mir::MIFunction,
    policy: &crate::x86::policy::X86Policy,
) -> Result<mir::notes::Notes> {
    use crate::mir::cfg_analyses::{dominator_notes, frequency_notes, postdominator_notes};
    use crate::regalloc::analyses::{liveness_notes, loops_notes, state_notes};
    use crate::x86::regalloc_analyses::{x86_flow_notes, x86_pressure_notes};
    Ok(match name {
        "x86.unwind.cfi_rows" => crate::x86::emit::unwind::cfi_notes(context, function)
            .unwrap_or_else(|error| {
                let mut notes = mir::notes::Notes::default();
                if let Some(entry) = function.entry(context) {
                    notes.add(
                        mir::notes::NoteItem::Block(entry),
                        format!("error: {error}"),
                    );
                }
                notes
            }),
        "x86.lsda.exception_table" => {
            crate::asm_emit::lsda::exception_table_notes(context, function)
        }
        "regalloc.liveness" => liveness_notes(context, function),
        "regalloc.pressure" => x86_pressure_notes(context, function, policy).map_err(Message)?,
        "regalloc.loops" => loops_notes(context, function),
        "regalloc.flow" => x86_flow_notes(context, function).map_err(Message)?,
        "regalloc.state" => state_notes(context, function),
        "cfg.frequency" => frequency_notes(context, function),
        "cfg.dominators" => dominator_notes(context, function),
        "cfg.postdominators" => postdominator_notes(context, function),
        _ => return fail(format!("unknown analysis '{name}'")),
    })
}

/// Per-stage timing, printed to standard error at the end of a run when `LLPARSE_TIMING` is set:
/// the time of each pass (summed over the functions it ran on), and what the driver spends on
/// verification, parsing and printing around them. With the `heap_stats` feature also what each
/// allocates (doc/mir_layout.md).
pub mod timing {
    use std::sync::Mutex;
    use std::time::{Duration, Instant};

    static TOTALS: Mutex<Vec<(String, Duration, usize)>> = Mutex::new(Vec::new());

    pub fn enabled() -> bool {
        static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
        *ON.get_or_init(|| std::env::var_os("LLPARSE_TIMING").is_some())
    }

    /// Run `body`, adding its time to `name` if timing is on.
    pub fn time<T>(name: &str, body: impl FnOnce() -> T) -> T {
        if !enabled() {
            return body();
        }
        #[cfg(feature = "heap_stats")]
        let body = || crate::allocator::heap_stats::measure(name, body);
        let start = Instant::now();
        let result = body();
        let elapsed = start.elapsed();
        let mut totals = TOTALS.lock().unwrap();
        match totals.iter_mut().find(|(n, _, _)| n == name) {
            Some(entry) => {
                entry.1 += elapsed;
                entry.2 += 1;
            }
            None => totals.push((name.to_string(), elapsed, 1)),
        }
        result
    }

    /// The report, slowest first, and the totals cleared.
    pub fn report() -> Option<String> {
        if !enabled() {
            return None;
        }
        let mut totals = std::mem::take(&mut *TOTALS.lock().unwrap());
        totals.sort_by_key(|entry| std::cmp::Reverse(entry.1));
        let mut out = String::new();
        for (name, elapsed, count) in totals {
            out.push_str(&format!(
                "{:10.3} ms {:6}x  {name}\n",
                elapsed.as_secs_f64() * 1e3,
                count
            ));
        }
        #[cfg(feature = "heap_stats")]
        out.push_str(&crate::allocator::heap_stats::report());
        Some(out)
    }
}

/// The message for MIR that `stage` left wrong. Reports of builds count these by the words
/// `verifier failure after` (README.md), which no refusal of an input uses.
fn verifier_failure(stage: &str, function: &[u8], error: &crate::ir::VerifyError) -> String {
    let pass = match stage {
        "x86.regalloc.x86_allocate_registers" => "register allocation",
        stage => stage,
    };
    let name = function.escaped();
    let context = error.context.as_str();
    let place = context
        .strip_prefix(&format!("func @{name}"))
        .map_or(context, |rest| rest.trim_start_matches([',', ' ']));
    let separator = if place.is_empty() { "" } else { ": " };
    format!(
        "verifier failure after {pass}: @{name}: {place}{separator}{}",
        error.message
    )
}

/// After which passes the MIR of a function is verified.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Verification {
    Never,
    /// Once, after register allocation, whose mistakes give wrong code without another sign.
    Allocation,
    /// After register allocation and once more before emission, for mistakes of the passes between.
    AllocationAndFinal,
    /// Light at ordinary MIR boundaries, full at phase boundaries.
    Boundaries,
    EachPass,
}

impl Verification {
    /// The choice of the environment variables `LLPARSE_VERIFY_EACH` and `LLPARSE_VERIFY` (`1` for
    /// each pass, `2` for after register allocation and before emission, `0` for none). By default debug builds (which `cargo test` uses) verify after
    /// each pass; release builds, where that is a large part of the run time, after register
    /// allocation.
    fn choose(each: Option<&str>, verify: Option<&str>, debug: bool) -> Self {
        match (each, verify) {
            (Some(each), _) if !matches!(each, "" | "0") => Self::EachPass,
            (_, Some("1")) => Self::Boundaries,
            (_, Some("2")) => Self::AllocationAndFinal,
            (_, Some("0")) => Self::Never,
            _ if debug => Self::Boundaries,
            _ => Self::Allocation,
        }
    }

    fn current() -> Self {
        static CHOICE: std::sync::OnceLock<Verification> = std::sync::OnceLock::new();
        if VERIFY_EACH.load(std::sync::atomic::Ordering::Relaxed) {
            return Self::EachPass;
        }
        *CHOICE.get_or_init(|| {
            // A value that is no text asks for verification, as any other unknown one.
            let each = std::env::var_os("LLPARSE_VERIFY_EACH");
            let verify = std::env::var_os("LLPARSE_VERIFY");
            Self::choose(
                each.as_deref().map(|value| value.to_str().unwrap_or("1")),
                verify.as_deref().and_then(std::ffi::OsStr::to_str),
                cfg!(debug_assertions),
            )
        })
    }

    /// Whether the MIR is verified after `stage`, which `next` follows.
    fn follows(self, stage: &str, next: Option<&str>) -> bool {
        let allocation = stage == "x86.regalloc.x86_allocate_registers";
        match self {
            Self::Never => false,
            Self::Allocation => allocation,
            Self::AllocationAndFinal => allocation || next == Some("x86.emit.x86_emit_function"),
            Self::EachPass | Self::Boundaries => true,
        }
    }
}

/// Whether the opcodes after `stage` are those emitted, so that the registers must be in their
/// classes. The release default verifies at no such stage.
fn encodings_are_final(stage: usize) -> bool {
    STAGES[..=stage].contains(&"x86.evex.x86_use_evex_forms")
}

/// Whether the LLVM module and the MIR are verified after each pass.
pub(crate) fn verify_between_passes() -> bool {
    matches!(
        Verification::current(),
        Verification::EachPass | Verification::Boundaries
    )
}

/// `--verify-each`: verify between passes from now on.
static VERIFY_EACH: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// The full_after and full_before flags of Python's MIR pipeline. The
/// last IR-producing pass also covers sliced runs and printing.
fn full_boundary(stage: &str, next: Option<&str>) -> bool {
    matches!(
        stage,
        "isel.llvm2mir.llvm2mir"
            | "x86.isel.x86_select_instructions"
            | "x86.passes.x86_schedule"
            | "x86.regalloc.x86_allocate_registers"
            | "x86.prologue_epilogue.x86_prologue_epilogue"
            | "x86.entry_alignment.x86_align_hot_entry"
    ) || matches!(
        next,
        Some("x86.passes.x86_schedule" | "x86.emit.x86_emit_function")
    ) || (next.is_none() && stage != "x86.emit.x86_emit_function")
}

fn check_selection_input(
    module: &mir::Module,
    index: usize,
    verification: Verification,
) -> Result<()> {
    if verification == Verification::Never {
        return Ok(());
    }
    let mut errors = Vec::new();
    mir::check_generic_phase(
        &module.contexts[index],
        &module.functions[index],
        module.data.as_ref(),
        Some(&module.target),
        &mut errors,
    );
    if !errors.is_empty() {
        return Err(DriverError::SelectionCheck(errors));
    }
    Ok(())
}

fn run_stages(
    module: &mut mir::Module,
    stages: impl Iterator<Item = usize>,
    index: usize,
    overrides: &crate::x86::policy::PolicyOverrides,
    reparse_after: Option<&[String]>,
) -> Result<()> {
    // Naked bodies go from generic MIR directly to assembly, without ABI materialization, frame
    // construction, or compiler-generated CFI.
    let naked = crate::x86::naked::is_naked(&module.functions[index]);
    let mut run = crate::passes::run::PassRunContext::default();
    use crate::regalloc::check::{check_value_flow, snapshot_value_flow};
    const ALLOCATE: &str = "x86.regalloc.x86_allocate_registers";
    const HOIST: &str = "scheduler.edge_moves.hoist_edge_moves";
    let mut snapshot = None;
    let verification = Verification::current();
    // A resumed capture was checked on input. A pass invalidates that check.
    let mut checked = true;
    let mut pending = Vec::new();
    let mut stages = stages
        .filter(|&stage| {
            !naked
                || matches!(
                    STAGES[stage],
                    "isel.llvm2mir.llvm2mir" | "x86.emit.x86_emit_function"
                )
        })
        .peekable();
    while let Some(stage) = stages.next() {
        let name = STAGES[stage];
        if name == "x86.isel.x86_select_instructions" && !checked {
            check_selection_input(module, index, verification)?;
        }
        checked = false;
        if overrides.check_regalloc && (name == ALLOCATE || (name == HOIST && snapshot.is_none())) {
            snapshot = Some(Box::new(snapshot_value_flow(
                &module.contexts[index],
                &module.functions[index],
            )));
        }
        // Transfer::next has already produced this function.
        if name == "x86.emit.x86_emit_function" {
            // The real emission is timed in write_functions after frame naming.
            run.forget();
        } else if name != "isel.llvm2mir.llvm2mir" {
            timing::time(name, || {
                run_stage(stage, module, index, overrides, &mut run)
            })?;
        }
        let reparse = name != "x86.emit.x86_emit_function"
            && reparse_after.is_some_and(|names| names.iter().any(|s| s == "all" || s == name));
        if verification.follows(name, STAGES.get(stage + 1).copied()) {
            let full = verification != Verification::Boundaries
                || reparse
                || full_boundary(name, stages.peek().map(|&i| STAGES[i]));
            if verification == Verification::Boundaries {
                pending.push(name);
            }
            let errors = timing::time("(verify)", || {
                let f = &module.functions[index];
                let c = &module.contexts[index];
                if !full {
                    return f.verify_light(c);
                }
                let unavailable = f.policy.as_ref().map_or(RegisterUnits::EMPTY, |policy| {
                    missing_register_units(&policy.features)
                });
                f.verify_full(
                    c,
                    module.data.as_ref(),
                    Some(&module.target),
                    &crate::x86::regalloc::prelude::UNSPILLABLE_REGISTERS,
                    &unavailable,
                    encodings_are_final(stage),
                    true,
                    &mut run.analyses(),
                )
            });
            if let Some(error) = errors.first() {
                let where_ = if full && !pending.is_empty() {
                    pending.join(", ")
                } else {
                    name.to_owned()
                };
                return fail(verifier_failure(
                    &where_,
                    &module.functions[index].name,
                    error,
                ));
            }
            if full {
                checked = true;
                pending.clear();
            }
        }
        if overrides.check_regalloc && matches!(name, ALLOCATE | HOIST) {
            let f = &module.functions[index];
            let before = snapshot.as_ref().expect("snapshot before the checked pass");
            let errors = check_value_flow(&module.contexts[index], f, before);
            if name == HOIST {
                snapshot = None;
            }
            if !errors.is_empty() {
                return Err(DriverError::ValueFlow(format!(
                    "Value flow check failed after {name} in {}:\n  {}",
                    f.name.to_text(),
                    errors.join("\n  ")
                )));
            }
        }
        if reparse {
            // The new Context gives every SSA value a new identity. Check
            // edge moves against a fresh snapshot of that function.
            snapshot = None;
            run.forget();
            maybe_reparse(module, index, stage)?;
            if let Some(policy) = &mut module.functions[index].policy {
                overrides.apply_return_limits(policy);
            }
        }
    }
    Ok(())
}

/// Go on with the function as its MIR text reads back, where `--reparse-after` asks for it
/// after `stage` (Python `_maybe_reparse`): the check that MIR holds what the remaining passes
/// need. The function keeps the module's data, which all its functions share.
fn maybe_reparse(module: &mut mir::Module, index: usize, stage: usize) -> Result<()> {
    let (mut printer, mut text) = crate::mir_print::FilePrinter::new(module, Vec::new());
    text.push_bytes(&printer.function(module, index));
    let mut parsed = crate::mir_parse::parse_file(&text).map_err(|error| {
        Message(format!(
            "MIR after {} does not read back: {error:?}",
            STAGES[stage]
        ))
    })?;
    let (Some(function), Some(context), true) = (
        parsed.functions.pop(),
        parsed.contexts.pop(),
        parsed.functions.is_empty(),
    ) else {
        return fail(format!(
            "MIR after {} reads back as no one function",
            STAGES[stage]
        ));
    };
    let policy = module.functions[index].policy.clone();
    function
        .generic_phase
        .set(module.functions[index].generic_phase.get());
    module.functions[index] = function;
    module.contexts[index] = context;
    module.functions[index].policy = policy;
    // Selected MIR can still have generic state joins. Only the stage
    // position tells us whether the next pass needs the discarded plan.
    if needs_abi_plan(stage + 1) {
        crate::x86::abi::plan_x86_abi(module, index).map_err(Message)?;
    }
    Ok(())
}

/// Run the MIR pass `STAGES[stage]` on one function of the module.
fn run_stage(
    stage: usize,
    module: &mut mir::Module,
    function: usize,
    overrides: &crate::x86::policy::PolicyOverrides,
    run: &mut crate::passes::run::PassRunContext,
) -> Result<()> {
    match STAGES[stage] {
        "x86.isel.call_rewrites.x86_rewrite_libcalls" => {
            crate::x86::call_rewrites::x86_rewrite_libcalls(module, function).map_err(Message)?;
        }
        "isel.vector_constants.expand_vector_constants" => {
            crate::isel::vector_constants::expand_vector_constants(module, function);
        }
        "isel.unread_loads.remove_unread_loads" => {
            let mir::Module {
                contexts,
                functions,
                ..
            } = module;
            let context = &mut contexts[function];
            crate::isel::unread_loads::remove_unread_loads(context, &functions[function]);
        }
        "x86.isel.abi_phases.plan_x86_abi" => {
            crate::x86::abi::plan_x86_abi(module, function).map_err(Message)?;
        }
        "x86.isel.x86_select_instructions" => {
            crate::x86::select::select_x86_instructions(module, function, overrides)
                .map_err(Message)?;
        }
        "x86.isel.abi_phases.materialize_x86_abi" => {
            crate::x86::abi::materialize_x86_abi(module, function).map_err(Message)?;
        }
        "isel.legalize.legalize_scalar_types" | "isel.legalize.legalize_scalar_operations" => {
            let operations = STAGES[stage] == "isel.legalize.legalize_scalar_operations";
            let mir::Module {
                contexts,
                functions,
                data,
                target,
                ..
            } = module;
            let context = &mut contexts[function];
            let layout = crate::isel::rewrite::module_layout(target, data.as_ref());
            let mut cx = crate::isel::rewrite::RewriteContext::new(
                context,
                &functions[function],
                data,
                crate::x86::legalize::x86_scalar_legalization(),
            )
            .with_layout(layout);
            if operations {
                crate::isel::legalize::legalize_scalar_operations(&mut cx).map_err(Message)?;
            } else {
                crate::isel::legalize::legalize_scalar_types(&mut cx).map_err(Message)?;
            }
            let entries = std::mem::take(&mut cx.new_pool_entries);
            append_pool_entries(&mut functions[function], entries);
        }
        "isel.guarded_loads.sink_guarded_loads" => {
            let policy =
                crate::x86::policy::X86Policy::for_function(module, function).map_err(Message)?;
            let mir::Module {
                contexts,
                functions,
                data,
                target,
                ..
            } = module;
            let context = &mut contexts[function];
            let layout = crate::isel::rewrite::module_layout(target, data.as_ref());
            let mut cx =
                crate::isel::rewrite::RewriteContext::new(context, &functions[function], data, ())
                    .with_layout(layout);
            cx.disambiguation = policy.disambiguation;
            crate::isel::guarded_loads::sink_guarded_loads(&mut cx);
        }
        "isel.generic_simplify.simplify_legalized_mir" => {
            let mir::Module {
                contexts,
                functions,
                data,
                target,
                initializers,
                ..
            } = module;
            let context = &mut contexts[function];
            let layout = crate::isel::rewrite::module_layout(target, data.as_ref());
            let mut cx = crate::isel::rewrite::RewriteContext::new(
                context,
                &functions[function],
                data,
                crate::x86::legalize::x86_scalar_legalization(),
            )
            .with_layout(layout);
            cx.initializers = Some(initializers.clone());
            crate::isel::generic_simplify::simplify_legalized_mir(&mut cx, true)
                .map_err(Message)?;
            let entries = std::mem::take(&mut cx.new_pool_entries);
            append_pool_entries(&mut functions[function], entries);
        }
        "x86.isel.lower_switch.lower_x86_switches" => {
            crate::x86::branch_conditions::lower_x86_switches(module, function).map_err(Message)?;
        }
        "x86.isel.lower_generic.lower_x86_mir" => {
            crate::x86::lower_generic::lower_x86_mir(module, function).map_err(Message)?;
        }
        "isel.wide_integers.lower_wide_integers" => {
            let mir::Module {
                contexts,
                functions,
                data,
                target,
                ..
            } = module;
            let context = &mut contexts[function];
            let layout = crate::isel::rewrite::module_layout(target, data.as_ref());
            let mut cx =
                crate::isel::rewrite::RewriteContext::new(context, &functions[function], data, ())
                    .with_layout(layout);
            crate::isel::wide_integers::lower_wide_integers(
                &mut cx,
                crate::isel::wide_integers::WideIntegerPolicy {
                    carry_operations: true,
                    signed_high: false,
                    limb_arguments: false,
                },
                true,
            )
            .map_err(Message)?;
        }
        "x86.isel.lower_selects.lower_x86_selects" => {
            crate::x86::branch_conditions::lower_x86_selects(module, function).map_err(Message)?;
        }
        "x86.isel.branch_conditions.split_x86_conditions" => {
            crate::x86::branch_conditions::split_x86_conditions(module, function)
                .map_err(Message)?;
        }
        "isel.cse.cse_constants" => {
            let mir::Module {
                contexts,
                functions,
                ..
            } = module;
            let context = &mut contexts[function];
            crate::isel::cse::cse_constants(context, &functions[function]);
        }
        "x86.isel.boundary_values.legalize_boundary_values" => {
            crate::x86::boundary_values::legalize_boundary_values(module, function)
                .map_err(Message)?;
        }
        "isel.aggregates.split_aggregates" => {
            let mir::Module {
                contexts,
                functions,
                data,
                target,
                ..
            } = module;
            let context = &mut contexts[function];
            let layout = crate::isel::rewrite::module_layout(target, data.as_ref());
            let mut cx =
                crate::isel::rewrite::RewriteContext::new(context, &functions[function], data, ())
                    .with_layout(layout);
            crate::isel::aggregates::split_aggregates(&mut cx, true).map_err(Message)?;
        }
        "x86.isel.call_rewrites.x86_rewrite_memory_calls" => {
            crate::x86::call_rewrites::x86_rewrite_memory_calls(module, function)
                .map_err(Message)?;
        }
        "isel.tail_returns.duplicate_returns_for_tail_calls" => {
            let policy = crate::x86::policy::X86Policy::of_function(&module.functions[function])
                .map_err(Message)?;
            let mir::Module {
                contexts,
                functions,
                data,
                ..
            } = module;
            let context = &mut contexts[function];
            let source = &functions[function];
            crate::isel::tail_returns::duplicate_returns_for_tail_calls(
                context,
                source,
                policy.tail_calls,
                |context, block, call| {
                    crate::isel::tail_calls::shared_tail_obstacle(
                        context,
                        data.as_ref(),
                        source,
                        policy.tail_calls,
                        block,
                        call,
                    )
                },
            );
        }
        "x86.combine.x86_combine" => {
            let mir::Module {
                contexts,
                functions,
                ..
            } = module;
            let context = &mut contexts[function];
            crate::x86::combine::x86_combine(context, &functions[function]);
        }
        "x86.passes.x86_duplicate_return_blocks" => {
            return run.managed_pass(|am| {
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                let context = &mut contexts[function];
                let policy = crate::x86::policy::X86Policy::of_function(&functions[function])
                    .map_err(Message)?;

                crate::x86::passes::duplicate_return_blocks(
                    context,
                    &functions[function],
                    policy.early_tail_duplication,
                    policy.early_tail_duplication_frame_frequency,
                    am,
                );
                Ok(())
            });
        }
        "x86.passes.x86_place_operations" => {
            return run.managed_pass(|am| {
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                let context = &mut contexts[function];
                crate::x86::placement::place_operations(
                    context,
                    &functions[function],
                    overrides.demand_placement,
                    overrides.merge_equal_arguments.unwrap_or(true),
                    am,
                );
                let disabled = &overrides.disabled_place_folds;
                let enabled = |fold: &str| !disabled.iter().any(|d| d == fold);
                crate::x86::fold::fold_constant_loads(
                    context,
                    &functions[function],
                    crate::x86::fold::ConstantLoadFolds {
                        vector: enabled("vector"),
                        scalar_local: enabled("scalar-local"),
                        scalar_loop: enabled("scalar-loop"),
                    },
                );
                if enabled("compare") {
                    crate::x86::fold::fold_compared_loads(context, &functions[function]);
                }
                if enabled("broadcast") {
                    let policy = crate::x86::policy::X86Policy::of_function(&functions[function])
                        .map_err(Message)?;
                    crate::x86::embedded_broadcasts::fold_broadcast_loads(
                        context,
                        &functions[function],
                        &policy.features,
                    );
                }
                crate::x86::placement::localize_fixed_addresses(context, &functions[function]);
                crate::mir::analyses::preserve_flow(am);
                Ok(())
            });
        }
        "x86.cmov_conversion.x86_convert_cmovs" => {
            return run.managed_pass(|am| {
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                let context = &mut contexts[function];
                let mut policy = crate::x86::policy::X86Policy::of_function(&functions[function])
                    .map_err(Message)?;
                overrides.apply(&mut policy);
                crate::x86::cmov_conversion::x86_convert_cmovs(
                    context,
                    &functions[function],
                    policy.cmov_conversion,
                    am,
                );
                Ok(())
            });
        }
        "x86.passes.x86_schedule" => {
            let mut policy =
                crate::x86::policy::X86Policy::of_function(&module.functions[function])
                    .map_err(Message)?;
            overrides.apply(&mut policy);
            let mir::Module {
                contexts,
                functions,
                ..
            } = module;
            let context = &mut contexts[function];
            return run.managed_pass(|am| {
                crate::x86::schedule::x86_schedule(
                    context,
                    &mut functions[function],
                    &policy,
                    overrides.pressure_scheduler.unwrap_or(true),
                    overrides.carried_readers_unreached.unwrap_or(true),
                    am,
                )
                .map_err(Message)
            });
        }
        "ir_transform.reassociate.reassociate_scheduled" => {
            return run.managed_pass(|am| {
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                let context = &mut contexts[function];
                let policy = crate::x86::policy::X86Policy::of_function(&functions[function])
                    .map_err(Message)?;
                crate::x86::reassociation::reassociate_scheduled(
                    context,
                    &functions[function],
                    overrides.reassociate.unwrap_or(true),
                    overrides.reassociate_lengthen.unwrap_or(true),
                    &policy,
                );
                crate::mir::analyses::preserve_flow(am);
                Ok(())
            });
        }
        "x86.setcc.widen_setcc" => {
            return run.managed_pass(|am| {
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                let context = &mut contexts[function];
                crate::x86::setcc::widen_setcc(context, &functions[function]);
                crate::mir::analyses::preserve_flow(am);
                Ok(())
            });
        }
        "x86.regalloc.x86_allocate_registers" => {
            return run.managed_pass(|am| {
                let mut policy =
                    crate::x86::policy::X86Policy::of_function(&module.functions[function])
                        .map_err(Message)?;
                overrides.apply(&mut policy);
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                let context = &mut contexts[function];
                crate::x86::regalloc::x86_allocate_registers(
                    context,
                    &mut functions[function],
                    &policy,
                    overrides.carry_loop_invariants.unwrap_or(true),
                    &policy.regalloc_experiments,
                    overrides.check_regalloc
                        || matches!(Verification::current(), Verification::EachPass),
                    am,
                )
                .map_err(Message)?;
                crate::mir::analyses::preserve_flow(am);
                Ok(())
            });
        }
        "x86.stack_ssa.x86_reconstruct_stack_contents" => {
            return run.managed_pass(|am| {
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                let context = &mut contexts[function];
                crate::x86::stack_ssa::x86_reconstruct_stack_contents(
                    context,
                    &mut functions[function],
                )
                .map_err(Message)?;
                crate::mir::analyses::preserve_flow(am);
                Ok(())
            });
        }
        "scheduler.edge_moves.hoist_edge_moves" => {
            return run.managed_pass(|am| {
                let policy =
                    crate::x86::policy::X86Policy::of_function(&module.functions[function])
                        .map_err(Message)?;
                let fusion = crate::x86::schedule::MacroFusion {
                    features: policy.features.clone(),
                };
                let fused = |cx: &mir::Context,
                             first: crate::ir::OperationId,
                             second: crate::ir::OperationId| {
                    fusion.should_schedule_adjacent(cx, first, second)
                };
                let adjacency: crate::scheduler::edge_moves::Adjacency =
                    if fusion.enabled() { Some(&fused) } else { None };
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                let context = &mut contexts[function];
                crate::scheduler::edge_moves::hoist_edge_moves(
                    context,
                    &functions[function],
                    adjacency,
                    &[],
                    am,
                )
                .map_err(Message)?;
                crate::mir::analyses::preserve_flow(am);
                Ok(())
            });
        }
        "x86.frame.x86_layout_frame" => {
            return run.managed_pass(|am| {
                let mut policy =
                    crate::x86::policy::X86Policy::of_function(&module.functions[function])
                        .map_err(Message)?;
                overrides.apply(&mut policy);
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                let context = &mut contexts[function];
                crate::x86::frame::x86_layout_frame(
                    context,
                    &mut functions[function],
                    &policy,
                    overrides.stack_coloring.unwrap_or(true),
                    am,
                )
                .map_err(Message)?;
                crate::mir::analyses::preserve_flow(am);
                Ok(())
            });
        }
        "x86.prologue_epilogue.x86_prologue_epilogue" => {
            return run.managed_pass(|am| {
                let mut policy =
                    crate::x86::policy::X86Policy::of_function(&module.functions[function])
                        .map_err(Message)?;
                overrides.apply(&mut policy);
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                let context = &mut contexts[function];
                crate::x86::prologue_epilogue::x86_prologue_epilogue(
                    context,
                    &mut functions[function],
                    &policy,
                    am,
                )
                .map_err(Message)?;
                crate::mir::analyses::preserve_flow(am);
                Ok(())
            });
        }
        "x86.passes.x86_duplicate_indirect_branches" => {
            return run.managed_pass(|am| {
                let mut policy =
                    crate::x86::policy::X86Policy::of_function(&module.functions[function])
                        .map_err(Message)?;
                overrides.apply(&mut policy);
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                let context = &mut contexts[function];
                crate::scheduler::tail_duplication::duplicate_indirect_branches(
                    context,
                    &mut functions[function],
                    policy.indirect_tail_duplication,
                    am,
                )
                .map_err(Message)?;
                Ok(())
            });
        }
        "x86.late_combine.x86_late_combine" => {
            return run.managed_pass(|am| {
                let mut policy =
                    crate::x86::policy::X86Policy::of_function(&module.functions[function])
                        .map_err(Message)?;
                overrides.apply(&mut policy);
                let mir::Module {
                    contexts,
                    functions,
                    data,
                    ..
                } = module;
                let context = &mut contexts[function];
                crate::x86::late_combine::x86_late_combine(
                    context,
                    &mut functions[function],
                    data.as_ref(),
                    &policy,
                    am,
                )
                .map_err(Message)?;
                crate::mir::analyses::preserve_flow(am);
                Ok(())
            });
        }
        "x86.passes.x86_duplicate_return_blocks@2" => {
            return run.managed_pass(|am| {
                let policy =
                    crate::x86::policy::X86Policy::of_function(&module.functions[function])
                        .map_err(Message)?;

                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                let context = &mut contexts[function];
                crate::scheduler::tail_duplication::duplicate_return_blocks_allocated(
                    context,
                    &mut functions[function],
                    policy.tail_duplication,
                    am,
                )
                .map_err(Message)?;
                Ok(())
            });
        }
        "x86.vzeroupper.x86_insert_vzeroupper" => {
            return run.managed_pass(|am| {
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                let context = &mut contexts[function];
                crate::x86::vzeroupper::x86_insert_vzeroupper(
                    context,
                    &mut functions[function],
                    am,
                )
                .map_err(Message)?;
                crate::mir::analyses::preserve_flow(am);
                Ok(())
            });
        }
        "x86.passes.x86_merge_identical_blocks" => {
            return run.managed_pass(|am| {
                let mut policy =
                    crate::x86::policy::X86Policy::of_function(&module.functions[function])
                        .map_err(Message)?;
                overrides.apply(&mut policy);
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                if policy.merge_blocks {
                    crate::scheduler::block_merging::x86_merge_identical_blocks(
                        &mut contexts[function],
                        &mut functions[function],
                        policy.common_tails,
                        policy.common_tail_frequency,
                        policy.common_short_tails,
                        am,
                    )
                    .map_err(Message)?;
                } else {
                    am.mark_all_analyses_preserved();
                }
                Ok(())
            });
        }
        "scheduler.block_layout.layout_blocks" => {
            return run.managed_pass(|am| {
                let mut policy =
                    crate::x86::policy::X86Policy::of_function(&module.functions[function])
                        .map_err(Message)?;
                overrides.apply(&mut policy);
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                let context = &mut contexts[function];
                crate::scheduler::block_layout::layout_blocks(
                    context,
                    &mut functions[function],
                    &policy,
                    am,
                )
                .map_err(Message)?;
                Ok(())
            });
        }
        "x86.passes.x86_duplicate_branch_tails" => {
            let mut policy =
                crate::x86::policy::X86Policy::of_function(&module.functions[function])
                    .map_err(Message)?;
            overrides.apply(&mut policy);
            let mir::Module {
                contexts,
                functions,
                ..
            } = module;
            let context = &mut contexts[function];
            crate::scheduler::tail_duplication::duplicate_branch_tails(
                context,
                &mut functions[function],
                policy.branch_tail_duplication,
                policy.branch_tail_share,
            )
            .map_err(Message)?;
        }
        "x86.passes.x86_duplicate_jump_targets" => {
            let policy = crate::x86::policy::X86Policy::of_function(&module.functions[function])
                .map_err(Message)?;

            let mir::Module {
                contexts,
                functions,
                ..
            } = module;
            let context = &mut contexts[function];
            crate::scheduler::tail_duplication::duplicate_jump_targets(
                context,
                &mut functions[function],
                policy.tail_duplication,
            )
            .map_err(Message)?;
        }
        "x86.passes.x86_duplicate_bare_returns" => {
            let f = &module.functions[function];
            let enabled = crate::x86::policy::X86Policy::of_function(f)
                .map_err(Message)?
                .bare_return_copies;
            if enabled {
                crate::scheduler::tail_duplication::duplicate_return_targets(
                    &mut module.contexts[function],
                    f,
                )
                .map_err(Message)?;
            }
        }
        "x86.loop_order.x86_order_loop_bodies" => {
            let mut policy =
                crate::x86::policy::X86Policy::of_function(&module.functions[function])
                    .map_err(Message)?;
            overrides.apply(&mut policy);
            let mir::Module {
                contexts,
                functions,
                ..
            } = module;
            crate::x86::loop_order::x86_order_loop_bodies(
                &mut contexts[function],
                &functions[function],
                &policy,
            );
        }
        "x86.false_dependencies.x86_break_false_dependencies" => {
            let mir::Module {
                contexts,
                functions,
                ..
            } = module;
            let context = &mut contexts[function];
            crate::x86::false_dependencies::x86_break_false_dependencies(
                context,
                &mut functions[function],
            )
            .map_err(Message)?;
        }
        "x86.zero_call_used_regs.x86_zero_call_used_registers" => {
            let mut policy =
                crate::x86::policy::X86Policy::of_function(&module.functions[function])
                    .map_err(Message)?;
            overrides.apply(&mut policy);
            let mir::Module {
                contexts,
                functions,
                ..
            } = module;
            crate::x86::zero_call_used_regs::x86_zero_call_used_registers(
                &mut contexts[function],
                &functions[function],
                &policy,
            )
            .map_err(Message)?;
        }
        "x86.evex.x86_use_evex_forms" => {
            let mut policy =
                crate::x86::policy::X86Policy::of_function(&module.functions[function])
                    .map_err(Message)?;
            overrides.apply(&mut policy);
            let mir::Module {
                contexts,
                functions,
                ..
            } = module;
            let context = &mut contexts[function];
            crate::x86::regalloc::evex::x86_use_evex_forms(context, &functions[function], &policy);
        }
        "x86.setcc_spill.store_spilled_setcc" => {
            return run.managed_pass(|am| {
                let mir::Module {
                    contexts,
                    functions,
                    ..
                } = module;
                crate::x86::setcc_spill::store_spilled_setcc(
                    &mut contexts[function],
                    &mut functions[function],
                )
                .map_err(Message)?;
                crate::mir::analyses::preserve_flow(am);
                Ok(())
            });
        }
        "x86.entry_alignment.x86_align_hot_entry" => {
            return run.managed_pass(|am| {
                let mut policy =
                    crate::x86::policy::X86Policy::of_function(&module.functions[function])
                        .map_err(Message)?;
                overrides.apply(&mut policy);
                crate::x86::entry_alignment::x86_align_hot_entry(
                    module,
                    function,
                    policy.function_alignment as u64,
                    am,
                )
                .map_err(Message)?;
                crate::mir::analyses::preserve_flow(am);
                Ok(())
            });
        }
        "x86.passes.x86_split_critical_edges" => {
            let mir::Module {
                contexts,
                functions,
                ..
            } = module;
            let context = &mut contexts[function];
            crate::x86::passes::split_critical_edges(context, &functions[function]);
        }
        "x86.isel.vector_legalize.legalize_x86_vectors" => {
            crate::x86::vector_legalize::legalize_x86_vectors(module, function).map_err(Message)?;
        }
        other => return fail(format!("{other} is not a MIR pass")),
    }
    // No preservation claim from an unmanaged pass.
    run.forget();
    Ok(())
}

/// Run MIR text through the passes its options select and print it. Text passed by value is freed
/// once it is parsed.
pub fn run_mir(text: impl AsRef<[u8]> + Send, options: &Options) -> Result<ByteString> {
    let text: InputText = Box::new(text);
    catching_raised(|| run_mir_marked(text, options, None)).map(|(text, _)| text)
}

fn run_mir_marked(
    text: InputText<'_>,
    options: &Options,
    path: Option<&str>,
) -> Result<(ByteString, OutputMarks)> {
    if options.selection.verify_each {
        VERIFY_EACH.store(true, std::sync::atomic::Ordering::Relaxed);
    }
    let selection = &options.selection;
    let mut module =
        crate::mir_parse::parse_with_target((*text).as_ref(), true).map_err(|error| {
            if error.column != 0 {
                return Message(format!("{error:?}"));
            }
            let prefix = path.map_or_else(String::new, |p| format!("{p}: "));
            DriverError::InputDiagnostic(format!("{prefix}line {}: {}", error.line, error.message))
        })?;
    drop(text);
    let selection = pipeline_selection(selection)?;
    let index = |name: &Option<String>| {
        name.as_deref()
            .and_then(|n| STAGES.iter().position(|s| *s == n))
    };
    let stages: Vec<usize> = if let Some(list) = &selection.run_pass {
        list.iter()
            .filter_map(|n| STAGES.iter().position(|s| s == n))
            .collect()
    } else if let Some(first) =
        index(&selection.start_before).or_else(|| index(&selection.start_after).map(|i| i + 1))
    {
        let last = index(&selection.stop_before)
            .or_else(|| index(&selection.stop_after).map(|i| i + 1))
            .unwrap_or(STAGES.len());
        (first..last).collect()
    } else {
        Vec::new()
    };
    if stages.iter().any(|&stage| stage < 4) {
        return fail("the passes before llvm2mir take LLVM input");
    }
    if (selection.start_before.is_some() || selection.start_after.is_some())
        && let Some(&first) = stages.first()
    {
        let phase = STAGES[..first]
            .iter()
            .rev()
            .take_while(|&&stage| stage != "x86.isel.x86_select_instructions")
            .find_map(|stage| crate::isel::phases::phase_by_pass(stage));
        for function in &module.functions {
            function.generic_phase.set(phase);
        }
    }
    let errors = module.verify_parsed(
        &crate::x86::regalloc::prelude::UNSPILLABLE_REGISTERS,
        |function| {
            crate::x86::policy::X86Policy::from_attributes(function.attributes.as_deref())
                .map_or(RegisterUnits::EMPTY, |policy| {
                    missing_register_units(&policy.features)
                })
        },
    );
    if !errors.is_empty() {
        return Err(DriverError::FunctionCheck(errors));
    }
    let mut numbers: Vec<usize> = (0..module.functions.len()).collect();
    if !options.functions.is_empty() {
        let mut position = 0;
        module.retain_functions(|_, f| {
            position += 1;
            let keep = options.functions.contains(&f.name);
            if keep {
                numbers.push(position - 1);
            }
            keep
        });
        numbers.drain(..position);
        if module.functions.is_empty() {
            return fail(format!(
                "no definition of @{}",
                options
                    .functions
                    .iter()
                    .map(|name| name.escaped().to_string())
                    .collect::<Vec<_>>()
                    .join(", @")
            ));
        }
    }
    if !module.data_blocks.is_empty() {
        let data = match module.data.take() {
            Some(data) => data,
            None => module.read_data_blocks().ctx()?,
        };
        // A function's debug nodes, named by number, are nodes of the data.
        for function in &mut module.functions {
            let Some(debug) = &mut function.debug else {
                continue;
            };
            for node in debug.nodes_mut() {
                let number = node.number.unwrap_or_default();
                node.id = Some(data.numbered_metadata(number).ok_or_else(|| {
                    Message(format!("metadata !{number} is not in the module's data"))
                })?);
            }
        }
        module.set_data(data);
    }
    // Python gives each function its policy, which refuses these, when it has read it.
    for index in 0..module.functions.len() {
        if !module.functions[index]
            .blocks(&module.contexts[index])
            .is_empty()
        {
            crate::x86::policy::check_mir_parameters(&module, index)
                .map_err(DriverError::RefusedInput)?;
        }
    }
    // The first data block holds what all functions need, the later ones as they are before
    // their passes ran (Python writes it when the first function is done); a function that
    // needs more gets it in a block of its own.
    let extra = match &module.data {
        Some(data) => module
            .functions
            .iter()
            .zip(&module.contexts)
            .skip(1)
            .flat_map(|(f, context)| crate::mir_print::function_roots(context, f, data))
            .collect(),
        None => Vec::new(),
    };
    write_functions(
        &mut module,
        stages.into_iter(),
        extra,
        &selection,
        true,
        numbers,
        None,
    )
}

/// Compile a file of either kind; MIR is recognized by its extension. Text passed by value (a
/// `Vec<u8>`) is freed once it is parsed.
pub fn compile(path: &str, text: impl AsRef<[u8]> + Send, options: &Options) -> Result<ByteString> {
    compile_marked(path, text, options).map(|(text, _)| text)
}

/// `compile`, and for assembly where the parts of the output start (for `--check`).
pub fn compile_marked(
    path: &str,
    text: impl AsRef<[u8]> + Send,
    options: &Options,
) -> Result<(ByteString, OutputMarks)> {
    let text: InputText = Box::new(text);
    crate::deep_stack::run(|| catching_raised(|| compile_marked_here(path, text, options)))
}

thread_local! {
    /// The input's path, which a `.su` row names without debug information, and the rows of
    /// the emitted functions (`-stack-usage-file`), for the compilation in progress.
    static STACK_USAGE: std::cell::RefCell<(ByteString, ByteString)> = Default::default();
}

/// [`compile_marked`] on the stack it runs on.
fn compile_marked_here(
    path: &str,
    text: InputText<'_>,
    options: &Options,
) -> Result<(ByteString, OutputMarks)> {
    STACK_USAGE.with(|usage| *usage.borrow_mut() = (path.as_bytes().into(), ByteString::new()));
    let result = if path.ends_with(".mi") {
        timing::time("(parse MIR and run)", || {
            run_mir_marked(text, options, Some(path))
        })
    } else {
        compile_llvm_marked(text, options)
    };
    if let Some(report) = timing::report() {
        eprint!("{report}");
    }
    // The `.su` file, empty when nothing was emitted (Python `_write_output`).
    if result.is_ok()
        && let Some(file) = &options.selection.codegen.stack_usage_file
    {
        let rows = STACK_USAGE.with(|usage| std::mem::take(&mut usage.borrow_mut().1));
        crate::output_file::write(file, &rows)
            .map_err(|error| Message(format!("error: cannot write stack usage file: {error}")))?;
    }
    result
}

/// `output` with the module's part replaced by the dump of the DWARF in the object that the
/// assembler makes of all of it (Python `_with_dwarf_dump`). The assembler is GNU as
/// (`as` on PATH, or `$LLPARSE_AS`), or LLVM's `llvm-mc` when `$LLPARSE_AS` names one; GNU as
/// is asked for uncompressed debug sections, which is all the reader reads.
fn with_dwarf_dump(output: &[u8], marks: &OutputMarks) -> Result<ByteString> {
    let start = marks
        .iter()
        .rev()
        .find(|(name, _)| name.is_none())
        .map_or(output.len(), |&(_, offset)| offset);
    let assembler = std::env::var("LLPARSE_AS").unwrap_or_else(|_| "as".into());
    static RUN: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let directory = std::env::temp_dir().join(format!(
        "llparse-dwarf-{}-{}",
        std::process::id(),
        RUN.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
    ));
    std::fs::create_dir_all(&directory).ctx()?;
    let source = directory.join("out.s");
    let target = directory.join("out.o");
    let run = || -> Result<Vec<u8>> {
        std::fs::write(&source, output).ctx()?;
        let mut command = std::process::Command::new(&assembler);
        if std::path::Path::new(&assembler)
            .file_name()
            .is_some_and(|name| name.to_string_lossy().contains("llvm-mc"))
        {
            command.args(["-triple=x86_64-unknown-linux-gnu", "-filetype=obj"]);
        } else {
            command.args(["--64", "--nocompress-debug-sections"]);
        }
        let result = command
            .arg("-o")
            .arg(&target)
            .arg(&source)
            .output()
            .map_err(|error| Message(format!("--dwarf-dump: cannot run {assembler}: {error}")))?;
        if !result.status.success() {
            return fail(format!(
                "--dwarf-dump: as failed:\n{}",
                String::from_utf8_lossy(&result.stderr)
            ));
        }
        std::fs::read(&target).ctx()
    };
    let object = run();
    let _ = std::fs::remove_dir_all(&directory);
    let dump = crate::debuginfo::verify::dump_object(&object?);
    let mut out = ByteString::from(&output[..start]);
    out.push_bytes(&dump);
    Ok(out)
}

/// How `--check` and `--update` treat the output blocks of a MIR test.
#[derive(Clone, Copy, Debug, Default)]
pub struct BlockMode {
    pub update: bool,
    /// Track the preamble and postamble even where the test has no block for them yet.
    pub preamble: bool,
    pub postamble: bool,
}

/// What a check or update did: what to print, and whether the test passed.
#[derive(Debug)]
pub struct BlockReport {
    pub stdout: ByteString,
    pub stderr: String,
    pub ok: bool,
}

/// Compare the output blocks of the test at `path` (with contents `text`) with `actual`, or
/// replace them. A failed check leaves the file an update would write next to the test as
/// `FILE.err`; a passing one removes a stale one.
pub fn check_output_blocks(
    path: &std::path::Path,
    text: &[u8],
    actual: &[u8],
    marks: &OutputMarks,
    mode: BlockMode,
) -> BlockReport {
    use crate::mir::output_blocks::{
        check_text, read_test_file, split_marked_output, split_output, update_text,
    };
    let shown = path.display().to_string();
    let error_path = {
        let mut name = path.file_name().unwrap_or_default().to_os_string();
        name.push(".err");
        path.with_file_name(name)
    };
    let error_shown = error_path.display().to_string();
    let run = || -> std::result::Result<BlockReport, Box<dyn std::error::Error>> {
        let test = read_test_file(text)?;
        let output = if marks.is_empty() {
            split_output(actual)?
        } else {
            split_marked_output(actual, marks)?
        };
        let (preamble, postamble) = (mode.preamble, mode.postamble);
        if mode.update {
            let updated = update_text(&test, &output, preamble, postamble)?;
            if updated.as_bytes() == text {
                return Ok(BlockReport {
                    stdout: ByteString::new(),
                    stderr: String::new(),
                    ok: true,
                });
            }
            let mut stdout: ByteString =
                check_text(&test, &output, &shown, &shown, preamble, postamble, true)?
                    .into_iter()
                    .collect();
            crate::output_file::write(path, &updated)?;
            stdout.push_str(&format!("{shown}: updated\n"));
            return Ok(BlockReport {
                stdout,
                stderr: String::new(),
                ok: true,
            });
        }
        let problems = check_text(
            &test,
            &output,
            &shown,
            &error_shown,
            preamble,
            postamble,
            false,
        )?;
        if problems.is_empty() {
            let _ = std::fs::remove_file(&error_path);
            return Ok(BlockReport {
                stdout: ByteString::new(),
                stderr: String::new(),
                ok: true,
            });
        }
        let mut known = output.clone();
        known
            .functions
            .retain(|(name, _)| test.functions.iter().any(|f| &f.span.name == name));
        crate::output_file::write(
            &error_path,
            update_text(&test, &known, preamble, postamble)?,
        )?;
        let mut stdout: ByteString = problems.into_iter().collect();
        stdout.push_str(&format!(
            "{shown}: output differs; see {error_shown} or use --update\n"
        ));
        Ok(BlockReport {
            stdout,
            stderr: String::new(),
            ok: false,
        })
    };
    match run() {
        Ok(report) => report,
        Err(error) => BlockReport {
            stdout: ByteString::new(),
            stderr: format!("{shown}: {error}\n"),
            ok: false,
        },
    }
}

/// The module's target triple, `default` without one. MIR holds it as text: a triple that is
/// no UTF-8 is refused rather than changed.
fn target_triple(llvm: &crate::llvm_ir::Module, default: &str) -> Result<String> {
    match llvm.target_triple() {
        None | Some([]) => Ok(default.to_string()),
        Some(triple) => std::str::from_utf8(triple)
            .map(str::to_string)
            .map_err(|_| Message("invalid target triple: expected UTF-8".into())),
    }
}

/// Python's `simplify_test.py`: every function defined in `text`, transferred to generic MIR on
/// its own, simplified (`isel/generic_simplify`), freed of dead code and printed.
pub fn simplify_test(text: impl AsRef<[u8]>) -> std::result::Result<ByteString, SimplifyTestError> {
    let text = text.as_ref();
    match crate::llvm_ir::keywords::catch(|| simplify_test_here(text)) {
        Ok(Ok(out)) => Ok(out),
        Ok(Err(error)) => Err(SimplifyTestError::Failed(error)),
        Err(error) => Err(SimplifyTestError::Keyword(error)),
    }
}

/// Why [`simplify_test`] failed: Python's `simplify_test.py` reports a malformed keyword string
/// (`InvalidKeywordError`) by exiting, and every other error per file.
#[derive(Debug)]
pub enum SimplifyTestError {
    Keyword(crate::llvm_ir::keywords::InvalidKeywordError),
    Failed(DriverError),
}

impl std::fmt::Display for SimplifyTestError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            SimplifyTestError::Keyword(error) => error.fmt(f),
            SimplifyTestError::Failed(error) => error.fmt(f),
        }
    }
}

/// [`simplify_test`] inside its catch of keyword errors.
fn simplify_test_here(text: &[u8]) -> Result<ByteString> {
    use crate::isel::generic_simplify::{Filters, SimplifyEnv, simplify_generic_mir};
    let mut llvm = llvm_parse::parse_module_with_options(
        text,
        llvm_parse::ParseOptions {
            llvm_intrinsic_attributes: false,
            python_declarations: true,
            python_constant_pooling: true,
            ..Default::default()
        },
    )
    .map_err(parse_error)?;
    let layout = DataLayout::for_module(&llvm);
    // Python's `_transfer` decodes the triple and data layout for each function it transfers.
    let triple = llvm
        .target_triple()
        .unwrap_or(b"unknown-unknown-unknown")
        .to_vec();
    let data_layout = llvm.target_data_layout_text().unwrap_or("e").to_string();
    let target = || {
        use crate::llvm_ir::keywords::{decode_keyword, raise};
        mir::MIRTarget {
            triple: decode_keyword(&triple, "target triple")
                .unwrap_or_else(|error| raise(error))
                .to_string(),
            data_layout: decode_keyword(data_layout.as_bytes(), "target datalayout")
                .unwrap_or_else(|error| raise(error))
                .to_string(),
        }
    };
    // Each function is transferred into a module of its own, whose data is the LLVM module.
    let mut modules = Vec::new();
    let functions: Vec<_> = llvm
        .functions()
        .filter(|(_, f)| !f.declaration)
        .map(|(id, _)| id)
        .collect();
    let mut receivers = crate::hash::HashMap::default();
    let mut probes = crate::hash::HashMap::default();
    for &function in &functions {
        let blocks = crate::isel::pseudo_probes::detach_pseudo_probes(&mut llvm, function).ctx()?;
        if !blocks.is_empty() {
            probes.insert(function, blocks);
        }
        receivers.insert(
            function,
            llvm_transform::returns_twice::lower_builtin_sjlj(&mut llvm, function)
                .map_err(Message)?,
        );
    }
    {
        let printer = ValuePrinter::new(&llvm).ctx()?;
        for function in functions {
            let mut module = mir::Module::new(target());
            llvm2mir::llvm2mir(
                &llvm,
                &printer,
                function,
                &mut module,
                &TransferOptions {
                    all_attributes: true,
                    probes: probes.remove(&function).unwrap_or_default(),
                    receivers: receivers.remove(&function).unwrap_or_default(),
                    ..TransferOptions::default()
                },
            )
            .map_err(|error| Message(error.to_string()))?;
            llvm2mir::record_profile_counts(
                &llvm,
                function,
                &module.contexts[0],
                &mut module.functions[0],
            );
            modules.push(module);
        }
    }
    let mut data = Some(llvm);
    let mut out = ByteString::new();
    for mut module in modules {
        let mir_function = module.functions.pop().expect("the transferred function");
        let mut context = module
            .contexts
            .pop()
            .expect("the transferred function's context");
        {
            let mut cx = crate::isel::rewrite::RewriteContext::new(
                &mut context,
                &mir_function,
                &mut data,
                (),
            )
            .with_layout(layout.clone());
            let env = SimplifyEnv::new(&mir_function, cx.data.as_ref(), false);
            simplify_generic_mir(&mut cx, env, None, &Filters::default()).map_err(Message)?;
        }
        mir::dead_code::remove_dead_code(&mut context, &mir_function);
        // Python prints with the generic printer, which has no register class for `ARBITRARY`.
        let text = crate::mir_print::print_function(&context, &mir_function);
        out.push_bytes(&text.replace_bytes(b"= g.arbitrary [state]", b"= g.arbitrary"));
    }
    Ok(out)
}

/// Add the constant pool entries a stage made to the function's pool.
fn append_pool_entries(function: &mut mir::MIFunction, entries: Vec<String>) {
    if entries.is_empty() {
        return;
    }
    let pool = function.constant_pool.get_or_insert_with(String::new);
    for line in entries {
        if !pool.is_empty() {
            pool.push('\n');
        }
        pool.push_str(&line);
    }
}

/// Simplify function `index`, which the transfer just built (`simplify_transferred`).
fn simplify_transferred(module: &mut mir::Module, index: usize) -> Result<()> {
    let mir::Module {
        contexts,
        functions,
        data,
        target,
        initializers,
        ..
    } = module;
    let layout = crate::isel::rewrite::module_layout(target, data.as_ref());
    let mut cx = crate::isel::rewrite::RewriteContext::new(
        &mut contexts[index],
        &functions[index],
        data,
        (),
    )
    .with_layout(layout);
    cx.initializers = Some(initializers.clone());
    crate::isel::generic_simplify::simplify_transferred(&mut cx).map_err(Message)?;
    Ok(())
}

#[cfg(test)]
mod verification_tests {
    use super::Verification::{self, *};

    #[test]
    fn verifier_failures_have_a_fixed_prefix() {
        let mut error = crate::ir::VerifyError {
            context: "func @f, block ^entry, x.LEA64r".into(),
            message: "Register overlap at inputs: %8 ($RAX) and %10 ($RAX)".into(),
        };
        assert_eq!(
            super::verifier_failure("x86.regalloc.x86_allocate_registers", b"f", &error),
            "verifier failure after register allocation: @f: block ^entry, x.LEA64r: \
             Register overlap at inputs: %8 ($RAX) and %10 ($RAX)"
        );
        error.context = "func @f".into();
        assert!(
            super::verifier_failure("isel.llvm2mir.llvm2mir", b"f", &error)
                .starts_with("verifier failure after isel.llvm2mir.llvm2mir: @f: Register")
        );
    }

    #[test]
    fn full_mir_boundaries() {
        let stages = &super::STAGES[3..];
        let full: Vec<_> = stages
            .iter()
            .enumerate()
            .filter_map(|(i, &name)| {
                super::full_boundary(name, stages.get(i + 1).copied()).then_some(name)
            })
            .collect();
        assert_eq!(
            full,
            [
                "isel.llvm2mir.llvm2mir",
                "x86.isel.x86_select_instructions",
                "x86.cmov_conversion.x86_convert_cmovs",
                "x86.passes.x86_schedule",
                "x86.regalloc.x86_allocate_registers",
                "x86.prologue_epilogue.x86_prologue_epilogue",
                "x86.entry_alignment.x86_align_hot_entry"
            ]
        );
        assert!(super::full_boundary("x86.combine.x86_combine", None));
        assert!(super::full_boundary(
            "x86.combine.x86_combine",
            Some("x86.emit.x86_emit_function")
        ));
    }

    #[test]
    fn release_builds_verify_the_register_allocation() {
        for (each, verify, debug, expected) in [
            (None, None, false, Allocation),
            (None, None, true, Boundaries),
            (None, Some("0"), false, Never),
            (None, Some("0"), true, Never),
            (None, Some("1"), false, Boundaries),
            (None, Some("2"), false, AllocationAndFinal),
            (None, Some("2"), true, AllocationAndFinal),
            (None, Some(""), false, Allocation),
            (Some("0"), None, false, Allocation),
            (Some("1"), Some("0"), false, EachPass),
        ] {
            assert_eq!(Verification::choose(each, verify, debug), expected);
        }
        let allocation = "x86.regalloc.x86_allocate_registers";
        let follows = |choice: Verification| -> Vec<&str> {
            let next = super::STAGES
                .iter()
                .skip(1)
                .copied()
                .map(Some)
                .chain([None]);
            super::STAGES
                .iter()
                .copied()
                .zip(next)
                .filter_map(|(stage, next)| choice.follows(stage, next).then_some(stage))
                .collect()
        };
        assert!(follows(Never).is_empty());
        assert_eq!(follows(Allocation), [allocation]);
        let both = follows(AllocationAndFinal);
        assert_eq!((both.len(), both[0]), (2, allocation));
        assert_eq!(follows(EachPass), super::STAGES);
    }
}

#[cfg(test)]
mod value_name_tests {
    use super::*;

    #[test]
    fn discard_releases_only_local_ssa_names() {
        let input = "define i32 @plus(i32 %input) {\nentry:\n  %sum = add i32 %input, 1\n  ret i32 %sum\n}\n";
        let mut module = llvm_parse::parse_module_with_options(
            input,
            llvm_parse::ParseOptions {
                discard_value_names: true,
                ..Default::default()
            },
        )
        .unwrap();
        let (_, f) = module.functions().next().unwrap();
        let b = module.block(f.blocks()[0]).unwrap();
        assert_eq!(module.name_str(f.value).unwrap(), Some("plus"));
        assert_eq!(module.name_str(b.value).unwrap(), Some("entry"));
        assert!(module.value_name(f.arguments()[0]).unwrap().is_none());
        let result = module
            .instruction(b.instructions()[0])
            .unwrap()
            .result
            .unwrap();
        assert!(module.value_name(result).unwrap().is_none());
        module.set_name(result, Some("later".into())).unwrap();
        assert!(module.value_name(result).unwrap().is_none());
    }

    #[test]
    fn ir_output_always_keeps_names() {
        let input = "define i32 @plus(i32 %input) {\nentry:\n  %sum = add i32 %input, 1\n  ret i32 %sum\n}\n";
        let mut opts = Options::default();
        assert!(!opts.selection.keep_names());
        let asm = compile_llvm(input, &opts).unwrap();
        parse_selection(&["--keep-value-names".into()], &mut opts.selection).unwrap();
        assert!(opts.selection.keep_names());
        assert_eq!(compile_llvm(input, &opts).unwrap(), asm);
        parse_selection(&["--discard-value-names".into()], &mut opts.selection).unwrap();
        assert!(!opts.selection.keep_names());
        for option in ["--stop-before=llvm2mir", "--stop-after=llvm2mir"] {
            let mut show = opts.clone();
            parse_selection(&[option.into()], &mut show.selection).unwrap();
            assert!(show.selection.keep_names());
            let text = compile_llvm(input, &show).unwrap();
            for name in ["%input", "%sum"] {
                assert!(text.to_text().contains(name), "{text:?}");
            }
        }
    }
}

#[cfg(test)]
mod generic_phases;
