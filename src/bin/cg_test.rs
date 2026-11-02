//! `cg_test [options] input.{ll,mi}`: the Rust counterpart of Python's `cg_test.py` for the
//! stages that are ported. LLVM input is strength-reduced and transferred to generic MIR;
//! MIR input is parsed, verified and printed.
use llparse::isel::llvm2mir::{self, Options};
use llparse::llvm_ir::DataLayout;
use llparse::llvm_print::ValuePrinter;
use llparse::{llvm_parse, llvm_passes, mir};

const STAGES: [&str; 2] = [
    "x86.strength_reduction.x86_strength_reduce",
    "isel.llvm2mir.llvm2mir",
];
const DEFAULT_TRIPLE: &str = "x86_64-unknown-linux-gnu";
const DEFAULT_DATA_LAYOUT: &str =
    "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128";

struct Arguments {
    input: String,
    output: Option<String>,
    function: Option<String>,
    stop_after: Option<String>,
}

fn parse_arguments() -> Result<Option<Arguments>, String> {
    let mut input = None;
    let (mut output, mut function, mut stop_after) = (None, None, None);
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        let (name, inline) = match arg.split_once('=') {
            Some((name, value)) if name.starts_with("--") => {
                (name.to_string(), Some(value.to_string()))
            }
            _ => (arg.clone(), None),
        };
        let mut value = |what: &str| {
            inline
                .clone()
                .or_else(|| args.next())
                .ok_or_else(|| format!("{what} requires a value"))
        };
        match name.as_str() {
            "--list-passes" => {
                for stage in STAGES {
                    println!("{stage}");
                }
                return Ok(None);
            }
            "-o" | "--output" => output = Some(value("--output")?),
            "--function" => function = Some(value("--function")?),
            "--stop-after" => stop_after = Some(value("--stop-after")?),
            _ if name.starts_with('-') && name != "-" => {
                return Err(format!("unknown option {name}"));
            }
            _ if input.is_none() => input = Some(arg),
            _ => return Err("only one input file is supported".into()),
        }
    }
    let input =
        input.ok_or("usage: cg_test [--function NAME] [--stop-after PASS] [-o FILE] input")?;
    Ok(Some(Arguments {
        input,
        output,
        function,
        stop_after,
    }))
}

fn run(arguments: &Arguments) -> Result<String, Box<dyn std::error::Error>> {
    let text = std::fs::read_to_string(&arguments.input)?;
    if arguments.input.ends_with(".mi") {
        let module = mir::parse_file(&text)?;
        if let Some(error) = module.verify().first() {
            return Err(format!("verification failed: {}", error.message).into());
        }
        return Ok(mir::print_file(&module));
    }
    let mut llvm =
        llvm_parse::parse_module_with_options(
        &text,
        // Python keeps intrinsic declarations as written.
        llvm_parse::ParseOptions {
            llvm_intrinsic_attributes: false,
            python_declarations: true,
            ..Default::default()
        },
    )?;
    let layout = DataLayout::for_module_with_default(&llvm, llvm_passes::x86_default_data_layout());
    let targets: Vec<_> = llvm
        .functions()
        .filter(|(_, f)| !f.declaration)
        .filter(|(_, f)| {
            arguments
                .function
                .as_deref()
                .is_none_or(|name| llvm.name(f.value).ok().flatten().unwrap_or("") == name)
        })
        .map(|(id, _)| id)
        .collect();
    if let Some(name) = &arguments.function
        && targets.is_empty()
    {
        return Err(format!("no definition of @{name}").into());
    }
    for &function in &targets {
        let before = llvm_passes::snapshot_values(&llvm, function)?;
        llvm_passes::x86_strength_reduce_with_layout(&mut llvm, function, &layout)?;
        llvm_passes::uniquify_new_names(&mut llvm, function, &before)?;
    }
    if arguments.stop_after.as_deref() == Some(STAGES[0]) {
        return Ok(llparse::llvm_print::print_module(&llvm)?);
    }
    let triple = llvm.target_triple().map_or_else(
        || DEFAULT_TRIPLE.to_string(),
        |t| String::from_utf8_lossy(t).into_owned(),
    );
    let data_layout = llvm
        .target_data_layout_text()
        .map_or_else(|| DEFAULT_DATA_LAYOUT.to_string(), str::to_string);
    let mut module = mir::Module::new(mir::MIRTarget {
        triple,
        data_layout,
    });
    let printer = ValuePrinter::new(&llvm)?;
    let roots = llvm2mir::llvm_references(&llvm, &targets)?;
    let data = llparse::llvm_print::print_data(&llvm, &roots)?;
    if !data.is_empty() {
        module.data_blocks.push(mir::DataBlock {
            line: 0,
            text: data,
            closed: true,
        });
    }
    for function in targets {
        llvm2mir::llvm2mir(&llvm, &printer, function, &mut module, &Options::default())?;
    }
    Ok(mir::print_file(&module))
}

fn main() {
    let arguments = match parse_arguments() {
        Ok(Some(arguments)) => arguments,
        Ok(None) => return,
        Err(message) => {
            eprintln!("cg_test: {message}");
            std::process::exit(2);
        }
    };
    match run(&arguments) {
        Ok(text) => match &arguments.output {
            Some(path) if path != "-" => std::fs::write(path, text).expect("writable output"),
            _ => print!("{text}"),
        },
        Err(error) => {
            eprintln!("cg_test: {error}");
            std::process::exit(1);
        }
    }
}
