//! `cg_test [options] input.{ll,mi}`: the Rust counterpart of Python's `cg_test.py` (see
//! `llparse::driver`). LLVM input runs through the whole pipeline, or the stages the options select;
//! MIR input is parsed and verified, then run from the stage `--run-pass` or `--start-after` names. Options of a
//! `// RUN:` header in the input are applied first; explicit options override them.
use llparse::driver::{self, Options, STAGES};
use llparse::isel::rewrite::debug::{
    RewriteDebug, print_rewrite_limits, print_rewrite_statistics, rewrite_debugging,
};

struct Arguments {
    input: String,
    output: Option<String>,
    options: Options,
    check: bool,
    update: bool,
    preamble: bool,
    postamble: bool,
    /// `--check-rewrites`, `--rewrite-statistics` and `--rewrite-limit RULE=N`
    /// (`llparse::isel::rewrite::debug`).
    check_rewrites: bool,
    rewrite_statistics: bool,
    rewrite_limits: Vec<(String, usize)>,
}

/// `RULE=N` of `--rewrite-limit`.
fn rewrite_limit_argument(text: &str) -> Result<(String, usize), String> {
    match text.split_once('=') {
        Some((name, count))
            if !name.is_empty()
                && !count.is_empty()
                && count.bytes().all(|b| b.is_ascii_digit()) =>
        {
            Ok((
                name.to_string(),
                count
                    .parse()
                    .map_err(|_| format!("expected RULE=N, got {text:?}"))?,
            ))
        }
        _ => Err(format!("expected RULE=N, got {text:?}")),
    }
}

fn parse_arguments(
    args: Vec<String>,
    text_of: impl Fn(&str) -> String,
) -> Result<Option<Arguments>, String> {
    let mut input = None;
    let mut output = None;
    let mut functions: Vec<llparse::bytes::ByteString> = Vec::new();
    let (mut check, mut update, mut preamble, mut postamble) = (false, false, false, false);
    let (mut check_rewrites, mut rewrite_statistics) = (false, false);
    let mut rewrite_limits = Vec::new();
    let mut selection_args = Vec::new();
    let mut iter = args.into_iter();
    while let Some(mut arg) = iter.next() {
        // argparse accepts an unambiguous prefix, including --sched.
        let option = arg.split('=').next().unwrap();
        for full in ["--scheduler", "--relocation-model"] {
            if option.len() >= 5 && full.starts_with(option) && option != full {
                arg.replace_range(..option.len(), full);
                break;
            }
        }
        let (name, inline) = match arg.split_once('=') {
            Some((name, value)) if name.starts_with("--") => {
                (name.to_string(), Some(value.to_string()))
            }
            _ => (arg.clone(), None),
        };
        match name.as_str() {
            "--list-passes" => {
                for stage in STAGES {
                    println!("{stage}");
                }
                return Ok(None);
            }
            "-o" | "--output" => {
                output = Some(
                    inline
                        .or_else(|| iter.next())
                        .ok_or("--output requires a value")?,
                );
            }
            "--check" => check = true,
            "--check-rewrites" => check_rewrites = true,
            "--rewrite-statistics" => rewrite_statistics = true,
            "--rewrite-limit" => {
                let value = inline
                    .or_else(|| iter.next())
                    .ok_or("--rewrite-limit requires a value")?;
                rewrite_limits.push(rewrite_limit_argument(&value)?);
            }
            "--update" => update = true,
            "--preamble" => preamble = true,
            "--postamble" => postamble = true,
            "--function" => {
                functions.push(
                    inline
                        .or_else(|| iter.next())
                        .ok_or("--function requires a value")?
                        .into(),
                );
            }
            "--reparse-after"
            | "--relocation-model"
            | "--stop-before"
            | "--stop-after"
            | "--start-before"
            | "--start-after"
            | "--run-pass"
            | "--early-tail-duplication"
            | "--early-tail-duplication-frame-frequency"
            | "--no-place-fold"
            | "--tail-duplication"
            | "--branch-tail-duplication"
            | "--disambiguation"
            | "--scheduler"
            | "--print-analysis"
            | "--regalloc-experiment"
            | "--asm"
            | "--object-format"
            | "-unique-section-names"
            | "-align-loops"
            | "-stack-usage-file"
            | "-function-splitting"
            | "-basic-block-sections"
            | "-x86-asm-syntax" => {
                selection_args.push(arg.clone());
                if inline.is_none() {
                    selection_args.push(iter.next().ok_or(format!("{name} requires a value"))?);
                }
            }
            // Every other option is the driver's; `parse_selection` refuses the unknown ones.
            _ if name.starts_with('-') && name != "-" => selection_args.push(arg.clone()),
            _ if input.is_none() => input = Some(arg),
            _ => return Err("only one input file is supported".into()),
        }
    }
    let input = input.ok_or(
        "usage: cg_test [--function NAME] [--stop-after PASS] [--run-pass=PASSES] [-o FILE] input",
    )?;
    let mut options = Options {
        functions,
        ..Options::default()
    };
    // The header's options first, so that explicit ones replace them.
    let header = driver::header_options(&text_of(&input)).map_err(|e| e.to_string())?;
    let mut selection = driver::Selection::default();
    let leftover =
        driver::parse_driver_options(&header, &mut selection).map_err(|e| e.to_string())?;
    // Header `--function=NAME` options select functions like explicit ones; explicit ones win.
    let (header_functions, leftover): (Vec<String>, Vec<String>) = leftover
        .into_iter()
        .partition(|a| a.starts_with("--function="));
    if !leftover.is_empty() {
        return Err(format!("unsupported RUN options: {}", leftover.join(" ")));
    }
    if options.functions.is_empty() {
        options.functions = header_functions
            .iter()
            .filter_map(|a| a.strip_prefix("--function="))
            .map(llparse::bytes::ByteString::from)
            .collect();
    }
    let explicit = driver::Selection::default();
    let mut explicit_selection = explicit;
    let unknown = driver::parse_driver_options(&selection_args, &mut explicit_selection)
        .map_err(|e| e.to_string())?;
    if let Some(name) = unknown.first() {
        return Err(format!("unknown option {name}"));
    }
    // Any explicit run list or start option replaces the header's pass selection.
    let any_explicit = explicit_selection.run_pass.is_some()
        || explicit_selection.start_before.is_some()
        || explicit_selection.start_after.is_some()
        || explicit_selection.stop_before.is_some()
        || explicit_selection.stop_after.is_some();
    let explicit_asm = selection_args
        .iter()
        .any(|a| a == "--asm" || a.starts_with("--asm="));
    let explicit_asm_body = explicit_selection.asm_body;
    // The header's `--asm` stays when explicit pass options replace its pass selection.
    let header_asm_body = selection.asm_body;
    let (header_analyses, explicit_analyses) = (
        selection.analyses.clone(),
        explicit_selection.analyses.clone(),
    );
    let strip_debug_info = selection.strip_debug_info || explicit_selection.strip_debug_info;
    let dwarf_dump = selection.dwarf_dump || explicit_selection.dwarf_dump;
    let split_dwarf_file = explicit_selection
        .split_dwarf_file
        .clone()
        .or_else(|| selection.split_dwarf_file.clone());
    let keep_value_names = explicit_selection
        .keep_value_names
        .or(selection.keep_value_names);
    let reparse_after = explicit_selection
        .reparse_after
        .clone()
        .or_else(|| selection.reparse_after.clone());
    let verify_each = selection.verify_each || explicit_selection.verify_each;
    let (header_codegen, explicit_codegen) = (
        selection.codegen.clone(),
        explicit_selection.codegen.clone(),
    );
    // The header's options come first, the explicit ones after them, as argparse reads them.
    let explicit_unique = selection_args
        .iter()
        .any(|a| a == "-unique-section-names" || a.starts_with("-unique-section-names="));
    let sections = llparse::asm_emit::elf_sections::SectionOptions {
        functions: selection.sections.functions || explicit_selection.sections.functions,
        data: selection.sections.data || explicit_selection.sections.data,
        nozero_bss: selection.sections.nozero_bss || explicit_selection.sections.nozero_bss,
        separate_named: selection.sections.separate_named
            || explicit_selection.sections.separate_named,
        unique_names: if explicit_unique {
            explicit_selection.sections.unique_names
        } else {
            selection.sections.unique_names
        },
    };
    let (header_policy, explicit_policy) =
        (selection.policy.clone(), explicit_selection.policy.clone());
    options.selection = if any_explicit {
        explicit_selection
    } else {
        selection
    };
    options.selection.asm_body = if explicit_asm {
        explicit_asm_body
    } else {
        header_asm_body
    };
    options.selection.strip_debug_info = strip_debug_info;
    options.selection.dwarf_dump = dwarf_dump;
    options.selection.split_dwarf_file = split_dwarf_file;
    options.selection.keep_value_names = keep_value_names;
    options.selection.verify_each = verify_each;
    options.selection.reparse_after = reparse_after;
    options.selection.sections = sections;
    options.selection.codegen = driver::CodegenOptions::after(&header_codegen, &explicit_codegen);
    // Policy choices combine: an explicit one replaces the header's.
    options.selection.policy = header_policy;
    options.selection.policy.check_regalloc |= explicit_policy.check_regalloc;
    options.selection.policy.tls_descriptors |= explicit_policy.tls_descriptors;
    options.selection.policy.static_relocation |= explicit_policy.static_relocation;
    if explicit_policy.object_format.is_some() {
        options.selection.policy.object_format = explicit_policy.object_format;
    }
    if explicit_policy.cmov_conversion.is_some() {
        options.selection.policy.cmov_conversion = explicit_policy.cmov_conversion;
    }
    options.selection.analyses = {
        let mut analyses = header_analyses;
        analyses.extend(explicit_analyses);
        analyses
    };
    if explicit_policy.disambiguation.is_some() {
        options.selection.policy.disambiguation = explicit_policy.disambiguation;
    }
    if explicit_policy.tail_duplication.is_some() {
        options.selection.policy.tail_duplication = explicit_policy.tail_duplication;
    }
    if explicit_policy.branch_tail_duplication.is_some() {
        options.selection.policy.branch_tail_duplication = explicit_policy.branch_tail_duplication;
    }
    if explicit_policy.stack_coloring.is_some() {
        options.selection.policy.stack_coloring = explicit_policy.stack_coloring;
    }
    if !explicit_policy.regalloc_experiments.is_empty() {
        options.selection.policy.regalloc_experiments =
            explicit_policy.regalloc_experiments.clone();
    }
    if explicit_policy.stack_argument_homes.is_some() {
        options.selection.policy.stack_argument_homes = explicit_policy.stack_argument_homes;
    }
    if explicit_policy.loop_latency_order.is_some() {
        options.selection.policy.loop_latency_order = explicit_policy.loop_latency_order;
    }
    if explicit_policy.isel_am_protect.is_some() {
        options.selection.policy.isel_am_protect = explicit_policy.isel_am_protect;
    }
    if explicit_policy.isel_am_latency_folds.is_some() {
        options.selection.policy.isel_am_latency_folds = explicit_policy.isel_am_latency_folds;
    }
    if explicit_policy.merge_equal_arguments.is_some() {
        options.selection.policy.merge_equal_arguments = explicit_policy.merge_equal_arguments;
    }
    if explicit_policy.demand_placement {
        options.selection.policy.demand_placement = true;
    }
    if explicit_policy.reuse_flags.is_some() {
        options.selection.policy.reuse_flags = explicit_policy.reuse_flags;
    }
    if explicit_policy.carried_readers_unreached.is_some() {
        options.selection.policy.carried_readers_unreached =
            explicit_policy.carried_readers_unreached;
    }
    if explicit_policy.line_run_rounds.is_some() {
        options.selection.policy.line_run_rounds = explicit_policy.line_run_rounds;
    }
    if explicit_policy.line_run_entry_jump.is_some() {
        options.selection.policy.line_run_entry_jump = explicit_policy.line_run_entry_jump;
    }
    if explicit_policy.reassociate.is_some() {
        options.selection.policy.reassociate = explicit_policy.reassociate;
    }
    if explicit_policy.reassociate_lengthen.is_some() {
        options.selection.policy.reassociate_lengthen = explicit_policy.reassociate_lengthen;
    }
    if explicit_policy.carry_loop_invariants.is_some() {
        options.selection.policy.carry_loop_invariants = explicit_policy.carry_loop_invariants;
    }
    if explicit_policy.pressure_scheduler.is_some() {
        options.selection.policy.pressure_scheduler = explicit_policy.pressure_scheduler;
    }
    if explicit_policy.early_tail_duplication.is_some() {
        options.selection.policy.early_tail_duplication = explicit_policy.early_tail_duplication;
    }
    if explicit_policy
        .early_tail_duplication_frame_frequency
        .is_some()
    {
        options
            .selection
            .policy
            .early_tail_duplication_frame_frequency =
            explicit_policy.early_tail_duplication_frame_frequency;
    }
    if explicit_policy.select_diamonds.is_some() {
        options.selection.policy.select_diamonds = explicit_policy.select_diamonds;
    }
    if explicit_policy.merge_blocks.is_some() {
        options.selection.policy.merge_blocks = explicit_policy.merge_blocks;
    }
    if explicit_policy.layout_ties.is_some() {
        options.selection.policy.layout_ties = explicit_policy.layout_ties;
    }
    if explicit_policy.common_tails.is_some() {
        options.selection.policy.common_tails = explicit_policy.common_tails;
    }
    if explicit_policy.common_tail_frequency.is_some() {
        options.selection.policy.common_tail_frequency = explicit_policy.common_tail_frequency;
    }
    if explicit_policy.common_short_tails.is_some() {
        options.selection.policy.common_short_tails = explicit_policy.common_short_tails;
    }
    if explicit_policy.prologue_spill_pushes.is_some() {
        options.selection.policy.prologue_spill_pushes = explicit_policy.prologue_spill_pushes;
    }
    if explicit_policy.compact_frame.is_some() {
        options.selection.policy.compact_frame = explicit_policy.compact_frame;
    }
    if explicit_policy.fp80_stack_regions.is_some() {
        options.selection.policy.fp80_stack_regions = explicit_policy.fp80_stack_regions;
    }
    options
        .selection
        .policy
        .disabled_place_folds
        .extend(explicit_policy.disabled_place_folds.iter().cloned());
    if (preamble || postamble) && !(check || update) {
        return Err("--preamble/--postamble require --check or --update".into());
    }
    if check && update {
        return Err("--check and --update cannot be combined".into());
    }
    if (check || update) && output.is_some() {
        return Err("--check/--update cannot be combined with --output".into());
    }
    if (check || update) && !input.ends_with(".mi") {
        return Err("--check/--update require MIR input".into());
    }
    Ok(Some(Arguments {
        input,
        output,
        options,
        check,
        update,
        preamble,
        postamble,
        check_rewrites,
        rewrite_statistics,
        rewrite_limits,
    }))
}

fn write_output(path: &str, data: impl AsRef<[u8]>) {
    if let Err(error) = llparse::output_file::write_output(path, data) {
        eprintln!("cg_test: error: {path}: {error}");
        std::process::exit(1);
    }
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let read = |path: &str| std::fs::read_to_string(path).unwrap_or_default();
    let arguments = match parse_arguments(args, read) {
        Ok(Some(arguments)) => arguments,
        Ok(None) => return,
        Err(message) => {
            eprintln!("cg_test: {message}");
            std::process::exit(2);
        }
    };
    // Forwarded LLVM options the backend cannot take yet end the run with status 1.
    if let Some(error) = arguments.options.selection.codegen.error() {
        eprintln!("cg_test: error: {error}");
        std::process::exit(1);
    }
    let selection = &arguments.options.selection;
    if selection.stop_before.as_deref() == Some("*") || selection.stop_after.as_deref() == Some("*")
    {
        eprintln!("cg_test: error: '*' is only supported by the print options");
        std::process::exit(2);
    }
    let text = match std::fs::read(&arguments.input) {
        Ok(text) => text,
        Err(error) => {
            eprintln!("cg_test: {}: {error}", arguments.input);
            std::process::exit(2);
        }
    };
    // The compilation frees the text once it is parsed; a check compares with it afterwards.
    let checked_text = (arguments.check || arguments.update).then(|| text.clone());
    // Watch the rewrite runners as the options ask, and report after a compilation that came
    // to its end.
    let watch = (arguments.check_rewrites
        || arguments.rewrite_statistics
        || !arguments.rewrite_limits.is_empty())
    .then(|| {
        RewriteDebug::new(
            arguments.check_rewrites,
            arguments.rewrite_limits.iter().cloned(),
        )
    });
    // On the driver's deep thread, where the compilation then runs in place.
    let (compiled, watch) = llparse::deep_stack::run(|| {
        rewrite_debugging(watch, || {
            driver::compile_marked(&arguments.input, text, &arguments.options)
        })
    });
    if let (Ok(_), Some(debug)) = (&compiled, &watch) {
        let mut report = String::new();
        if arguments.rewrite_statistics {
            print_rewrite_statistics(debug, &mut report);
        }
        print_rewrite_limits(debug, &mut report);
        eprint!("{report}");
    }
    match (compiled, checked_text) {
        (Ok((actual, marks)), Some(text)) => {
            let mode = driver::BlockMode {
                update: arguments.update,
                preamble: arguments.preamble,
                postamble: arguments.postamble,
            };
            let report = driver::check_output_blocks(
                std::path::Path::new(&arguments.input),
                &text,
                &actual,
                &marks,
                mode,
            );
            write_output("-", &report.stdout);
            eprint!("{}", report.stderr);
            if !report.ok {
                std::process::exit(1);
            }
        }
        (Ok((text, _)), None) => write_output(arguments.output.as_deref().unwrap_or("-"), &text),
        (Err(error), _) => {
            match error {
                driver::DriverError::InputDiagnostic(_)
                | driver::DriverError::FunctionCheck(_)
                | driver::DriverError::SelectionCheck(_)
                | driver::DriverError::ValueFlow(_) => {
                    eprintln!("{error}")
                }
                driver::DriverError::PipelineOption(_) => {
                    eprintln!("cg_test: error: {error}");
                    std::process::exit(2)
                }
                driver::DriverError::RefusedInput(_) => eprintln!("error: {error}"),
                driver::DriverError::Message(_) => eprintln!("cg_test: {error}"),
            }
            std::process::exit(1);
        }
    }
}
