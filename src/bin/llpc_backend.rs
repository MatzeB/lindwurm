//! Clang's external code generator for optimized textual LLVM modules (Python's
//! `llpc_backend.py`): `clang -fcodegen-executable=/path/to/llpc_backend` runs it as
//!
//!     llpc_backend -mcmodel=M -mrelocation-model=R -mtls-dialect=gnu|gnu2
//!         -femulated-tls|-fno-emulated-tls [-split-dwarf-file=NAME]
//!         [-split-dwarf-output=PATH] [-function-sections] [-data-sections]
//!         [-unique-section-names=true|false] [-nozero-initialized-in-bss]
//!         [-separate-named-sections] [-addrsig] [-use-ctors] [-stack-size-section]
//!         [-trap-unreachable] [-align-loops=N] [-stack-usage-file=PATH] [-function-splitting=none] [-S]
//!         input.ll -o output
//!
//! and assembles the assembly it writes when it wants an object. The module carries the triple,
//! data layout and function attributes; the options only say what the IR does not. Anything
//! else is refused with exit status 1 before compiling, as Python's `argparse` does.

use llparse::driver::{self, Options};

const PROG: &str = "llpc_backend";

fn fail(message: &str) -> ! {
    eprintln!("{PROG}: error: {message}");
    std::process::exit(1);
}

/// The value of `-name=value` or `-name value`, one of `choices`.
fn choice(
    name: &str,
    inline: Option<&str>,
    rest: &mut impl Iterator<Item = String>,
    choices: &[&str],
) -> String {
    let value = match inline {
        Some(value) => value.to_string(),
        None => rest
            .next()
            .unwrap_or_else(|| fail(&format!("argument {name}: expected one argument"))),
    };
    if !choices.contains(&value.as_str()) {
        let listed: Vec<String> = choices.iter().map(|c| format!("'{c}'")).collect();
        fail(&format!(
            "argument {name}: invalid choice: '{value}' (choose from {})",
            listed.join(", ")
        ));
    }
    value
}

/// The value of `-name=value` or `-name value`.
fn text_value(name: &str, inline: Option<&str>, rest: &mut impl Iterator<Item = String>) -> String {
    match inline {
        Some(value) => value.to_string(),
        None => rest
            .next()
            .unwrap_or_else(|| fail(&format!("argument {name}: expected one argument"))),
    }
}

struct Arguments {
    keep_value_names: Option<bool>,
    tls_descriptors: bool,
    static_relocation: bool,
    /// Split DWARF: the `.dwo` file's name as the skeleton records it.
    split_dwarf_file: Option<String>,
    /// LLVM's section layout switches.
    sections: llparse::asm_emit::elf_sections::SectionOptions,
    /// LLVM's other backend switches.
    codegen: llparse::driver::CodegenOptions,
    input: String,
    output: String,
}

fn parse(args: impl IntoIterator<Item = String>) -> Arguments {
    let mut args = args.into_iter();
    let (mut tls_dialect, mut emulated_tls) = ("gnu".to_string(), None::<bool>);
    let mut relocation_model = None;
    let mut split_dwarf_file = None;
    let mut sections = llparse::asm_emit::elf_sections::SectionOptions::default();
    // The other LLVM switches, as `cg_test` reads them.
    let mut codegen_args = Vec::new();
    let (mut input, mut output) = (None, None);
    let mut unrecognized = Vec::new();
    while let Some(arg) = args.next() {
        let (name, inline) = match arg.split_once('=') {
            Some((name, value)) if name.starts_with('-') => (name.to_string(), Some(value)),
            _ => (driver::single_dash(&arg).to_string(), None),
        };
        match name.as_str() {
            "--keep-value-names" | "--discard-value-names" if inline.is_none() => {
                codegen_args.push(name)
            }
            "-mcmodel" => {
                choice("-mcmodel", inline, &mut args, &["small"]);
            }
            // Position independence comes from the IR's "PIC Level" and "PIE Level".
            "-mrelocation-model" => {
                relocation_model = Some(choice(
                    "-mrelocation-model",
                    inline,
                    &mut args,
                    &["static", "pic"],
                ));
            }
            "-mtls-dialect" => {
                tls_dialect = choice("-mtls-dialect", inline, &mut args, &["gnu", "gnu2"]);
            }
            "-femulated-tls" | "-fno-emulated-tls" if inline.is_none() => {
                let emulated = name == "-femulated-tls";
                if emulated_tls.is_some_and(|seen| seen != emulated) {
                    fail(&format!(
                        "argument {name}: not allowed with argument {}",
                        if emulated {
                            "-fno-emulated-tls"
                        } else {
                            "-femulated-tls"
                        }
                    ));
                }
                emulated_tls = Some(emulated);
            }
            "-split-dwarf-file" => {
                split_dwarf_file = Some(text_value("-split-dwarf-file", inline, &mut args))
            }
            // Accepted; the assembler writes the .dwo file, not this backend.
            "-split-dwarf-output" => {
                text_value("-split-dwarf-output", inline, &mut args);
            }
            "-function-sections" if inline.is_none() => sections.functions = true,
            "-data-sections" if inline.is_none() => sections.data = true,
            "-unique-section-names" => {
                sections.unique_names = choice(
                    "-unique-section-names",
                    inline,
                    &mut args,
                    &["true", "false"],
                ) == "true";
            }
            _ if inline.is_none()
                && (driver::SWITCHES.contains(&name.as_str())
                    || driver::UNSUPPORTED_FLAGS.contains(&name.as_str())) =>
            {
                codegen_args.push(name.clone())
            }
            _ if driver::SINGLE_DASH_VALUES.contains(&name.as_str())
                && name != "-unique-section-names" =>
            {
                let value = text_value(&name, inline, &mut args);
                codegen_args.push(format!("{name}={value}"));
            }
            // Assembly is all it writes, whether Clang wants assembly or an object.
            "-S" if inline.is_none() => {}
            "-o" => output = Some(text_value("-o", inline, &mut args)),
            _ if arg.starts_with('-') && arg != "-" => unrecognized.push(arg),
            _ if input.is_none() => input = Some(arg),
            _ => unrecognized.push(arg),
        }
    }
    let missing: Vec<&str> = [("llvm_ir", input.is_none()), ("-o", output.is_none())]
        .into_iter()
        .filter_map(|(name, absent)| absent.then_some(name))
        .collect();
    if !missing.is_empty() {
        fail(&format!(
            "the following arguments are required: {}",
            missing.join(", ")
        ));
    }
    if !unrecognized.is_empty() {
        fail(&format!(
            "unrecognized arguments: {}",
            unrecognized.join(" ")
        ));
    }
    let mut selection = driver::Selection::default();
    if let Err(error) = driver::parse_selection(&codegen_args, &mut selection) {
        fail(&error.to_string());
    }
    if let Some(error) = selection.codegen.error() {
        fail(&error);
    }
    sections.nozero_bss = selection.sections.nozero_bss;
    sections.separate_named = selection.sections.separate_named;
    if emulated_tls == Some(true) {
        fail("-femulated-tls is unsupported");
    }
    Arguments {
        tls_descriptors: tls_dialect == "gnu2",
        static_relocation: relocation_model.as_deref() == Some("static"),
        split_dwarf_file,
        sections,
        keep_value_names: selection.keep_value_names,
        codegen: selection.codegen,
        input: input.expect("checked above"),
        output: output.expect("checked above"),
    }
}

fn main() {
    let arguments = parse(std::env::args().skip(1));
    let text = std::fs::read(&arguments.input)
        .unwrap_or_else(|error| fail(&format!("{}: {error}", arguments.input)));
    let mut options = Options::default();
    options.selection.keep_value_names = arguments.keep_value_names;
    // `cg_test --enable-tlsdesc` for `-mtls-dialect=gnu2`.
    options.selection.policy.tls_descriptors = arguments.tls_descriptors;
    // `cg_test --relocation-model=` for `-mrelocation-model`; TLS policy also reads the IR's
    // PIC and PIE flags.
    options.selection.policy.static_relocation = arguments.static_relocation;
    // `cg_test --split-dwarf-file=` for `-split-dwarf-file`.
    options.selection.split_dwarf_file = arguments.split_dwarf_file;
    // `cg_test -function-sections -data-sections -unique-section-names=false`.
    options.selection.sections = arguments.sections;
    // `cg_test -addrsig -align-loops=N -stack-usage-file=PATH ...`.
    options.selection.codegen = arguments.codegen;
    match driver::compile(&arguments.input, text, &options) {
        Ok(assembly) => llparse::output_file::write_output(&arguments.output, &assembly)
            .unwrap_or_else(|error| fail(&format!("{}: {error}", arguments.output))),
        Err(error) => {
            if matches!(error, driver::DriverError::InputDiagnostic(_)) {
                eprintln!("{error}");
            } else {
                eprintln!("{PROG}: {error}");
            }
            std::process::exit(1);
        }
    }
}
