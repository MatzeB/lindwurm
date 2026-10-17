use llparse::llvm_ir::{BlockId, IrError, Module};
use llparse::{llvm_parse, llvm_print};

pub fn run(
    mut stage: impl FnMut(&mut Module, BlockId) -> Result<bool, IrError>,
) -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    let [path] = args.as_slice() else {
        return Err("expected one input.ll path".into());
    };
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(path)?)?;
    let functions: Vec<_> = module
        .functions()
        .filter(|(_, f)| !f.declaration)
        .map(|(id, _)| id)
        .collect();
    for function in functions {
        let mut headers: Vec<_> = module
            .loop_info(function)?
            .loops()
            .iter()
            .map(|l| (std::cmp::Reverse(l.depth()), l.header()))
            .collect();
        headers.sort_by_key(|&(depth, _)| depth);
        for (_, header) in headers {
            let supported = stage(&mut module, header)?;
            if !supported {
                eprintln!("stage declined for loop {header:?}");
            }
        }
    }
    print!("{}", llvm_print::print_module(&module)?);
    Ok(())
}
