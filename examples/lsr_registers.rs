//! Inspect native LSR register decomposition and exact division.
use llparse::hash::HashSet;
use llparse::llvm_analysis::recurrence::LoopRecurrences;
use llparse::llvm_ir::DataLayout;
use llparse::{llvm_parse, llvm_transform};
#[path = "support/register_operations.rs"]
mod register_operations;
fn main() -> Result<(), String> {
    let path = std::env::args()
        .nth(1)
        .ok_or("usage: lsr_registers FILE.ll")?;
    let mut module =
        llvm_parse::parse_module(&std::fs::read_to_string(path).map_err(|e| e.to_string())?)
            .map_err(|e| e.to_string())?;
    let original: HashSet<_> = module
        .functions()
        .flat_map(|(_, f)| {
            f.arguments()
                .iter()
                .copied()
                .chain(f.blocks().iter().flat_map(|&b| {
                    module
                        .block(b)
                        .unwrap()
                        .instructions()
                        .iter()
                        .filter_map(|&i| module.instruction(i).unwrap().result)
                }))
        })
        .collect();
    let layout =
        DataLayout::for_module_with_default(&module, llvm_transform::x86_default_data_layout());
    llvm_transform::lower_scalar_geps_in_module(&mut module, &layout).map_err(|e| e.to_string())?;
    for (f, data) in module.functions().filter(|(_, f)| !f.declaration) {
        let fname = module.name_str(data.value).unwrap().unwrap();
        let values: Vec<_> = data
            .arguments()
            .iter()
            .copied()
            .chain(data.blocks().iter().flat_map(|&b| {
                module
                    .block(b)
                    .unwrap()
                    .instructions()
                    .iter()
                    .filter_map(|&i| module.instruction(i).unwrap().result)
            }))
            .filter(|v| original.contains(v))
            .collect();
        let mut analysis = LoopRecurrences::new(&module, f, &layout).map_err(|e| e.to_string())?;
        let headers: Vec<_> = analysis
            .loop_info()
            .loops()
            .iter()
            .map(|l| l.header())
            .collect();
        for header in headers {
            let hname = module
                .name_str(module.block(header).unwrap().value)
                .unwrap()
                .unwrap();
            for row in register_operations::rows(&mut analysis, header, &values)
                .map_err(|e| e.to_string())?
            {
                println!("{fname}\t{hname}\t{row}");
            }
        }
    }
    Ok(())
}
