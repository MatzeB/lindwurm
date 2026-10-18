//! Inspect native inputs to IV-chain construction, before grouping or rewriting.
use llparse::llvm_analysis::{
    iv_users::collect_counter_uses, lsr_chains::collect_chain_uses, recurrence::LoopRecurrences,
};
use llparse::{llvm_parse, llvm_passes};
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    let [path] = args.as_slice() else {
        return Err("usage: lsr_chain_uses FILE".into());
    };
    let m = llvm_parse::parse_module(&std::fs::read_to_string(path)?)?;
    m.verify()?;
    let layout = llparse::llvm_ir::DataLayout::for_module_with_default(
        &m,
        llvm_passes::x86_default_data_layout(),
    );
    for (f, function) in m.functions().filter(|(_, f)| !f.declaration) {
        let mut analysis = LoopRecurrences::new(&m, f, &layout)?;
        let headers: Vec<_> = analysis
            .loop_info()
            .loops()
            .iter()
            .map(|l| l.header())
            .collect();
        for header in headers {
            let counter = collect_counter_uses(&mut analysis, header)?;
            let fname = m.name(function.value)?.unwrap_or("");
            let hname = m.name(m.block(header)?.value)?.unwrap_or("");
            let Some(inventory) = collect_chain_uses(&mut analysis, header, &counter.processed)?
            else {
                println!("skip\t{fname}\t{hname}");
                continue;
            };
            let path: Vec<_> = inventory
                .path
                .iter()
                .map(|&b| m.name(m.block(b).unwrap().value).unwrap().unwrap_or(""))
                .collect();
            println!("path\t{fname}\t{hname}\t{}", path.join(","));
            for use_ in inventory.uses {
                let user = m.instruction(use_.user)?;
                let block = m.block(user.parent)?;
                let index = block
                    .instructions()
                    .iter()
                    .position(|&i| i == use_.user)
                    .unwrap();
                let slots: Vec<_> = use_
                    .slots
                    .iter()
                    .map(|&s| m.operand(s).unwrap().index.to_string())
                    .collect();
                println!(
                    "use\t{fname}\t{hname}\t{}\t{index}\t{}\t{}\t{}",
                    m.name(block.value)?.unwrap_or(""),
                    m.name(use_.operand)?.unwrap_or(""),
                    m.name(use_.wide_operand)?.unwrap_or(""),
                    slots.join(",")
                );
            }
        }
    }
    Ok(())
}
fn main() {
    if let Err(e) = run() {
        eprintln!("{e}");
        std::process::exit(1);
    }
}
