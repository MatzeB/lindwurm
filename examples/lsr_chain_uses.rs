//! Inspect native inputs to IV-chain construction, before grouping or rewriting.
use llparse::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_chains::{ChainBase, collect_chain_uses, collect_chains},
    lsr_registers::Registers,
    recurrence::LoopRecurrences,
};
use llparse::{llvm_parse, llvm_transform};
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    if args.is_empty() || args.len() > 2 || (args.len() == 2 && args[1] != "--groups") {
        return Err("usage: lsr_chain_uses FILE [--groups]".into());
    }
    let path = &args[0];
    let m = llvm_parse::parse_module(&std::fs::read_to_string(path)?)?;
    m.verify()?;
    let layout = llparse::llvm_ir::DataLayout::for_module_with_default(
        &m,
        llvm_transform::x86_default_data_layout(),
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
            let fname = m.name_str(function.value)?.unwrap_or("");
            let hname = m.name_str(m.block(header)?.value)?.unwrap_or("");
            if args.len() == 2 {
                let Some(collection) = collect_chains(&mut analysis, header, &counter.processed)?
                else {
                    println!("skip\t{fname}\t{hname}");
                    continue;
                };
                let position = |id| {
                    let user = m.instruction(id).unwrap();
                    let block = m.block(user.parent).unwrap();
                    format!(
                        "{}.{}",
                        m.name_str(block.value).unwrap().unwrap_or(""),
                        block.instructions().iter().position(|&i| i == id).unwrap()
                    )
                };
                let ranks: llparse::hash::HashMap<_, _> = function
                    .blocks()
                    .iter()
                    .flat_map(|&b| m.block(b).unwrap().instructions().iter().copied())
                    .enumerate()
                    .map(|(i, id)| (id, i))
                    .collect();
                let user_set = |set: &llparse::hash::HashSet<_>| {
                    let mut values: Vec<_> = set.iter().copied().collect();
                    values.sort_by_key(|id| ranks[id]);
                    values
                        .into_iter()
                        .map(position)
                        .collect::<Vec<_>>()
                        .join(",")
                };
                for (index, chain) in collection.chains.iter().enumerate() {
                    let base = match &chain.base {
                        ChainBase::Constant => "constant".into(),
                        ChainBase::Value(v) => format!("value:{}", m.name_str(*v)?.unwrap_or("")),
                        ChainBase::Term(_) => "term".into(),
                        ChainBase::Expression(_) => "expression".into(),
                    };
                    println!(
                        "chain\t{fname}\t{hname}\t{index}\t{base}\t{}\t{}\t{}\t{}\t{}",
                        u8::from(chain.profitable),
                        chain
                            .source
                            .map(|v| m.name_str(v).unwrap().unwrap_or(""))
                            .unwrap_or("-"),
                        chain.increments.len(),
                        user_set(&chain.near_users),
                        user_set(&chain.far_users)
                    );
                    for (link_index, link) in chain.increments.iter().enumerate() {
                        let increment = Registers::new(&mut analysis, header)?
                            .constant_value(&link.increment)?
                            .map(|v| format!("c:{v}"))
                            .unwrap_or("v".into());
                        let slots = link
                            .use_
                            .slots
                            .iter()
                            .map(|&s| m.operand(s).unwrap().index.to_string())
                            .collect::<Vec<_>>()
                            .join(",");
                        println!(
                            "link\t{fname}\t{hname}\t{index}\t{link_index}\t{}\t{}\t{}\t{increment}\t{slots}",
                            position(link.use_.user),
                            m.name_str(link.use_.operand)?.unwrap_or(""),
                            m.name_str(link.use_.wide_operand)?.unwrap_or("")
                        );
                    }
                }
                continue;
            }
            let Some(inventory) = collect_chain_uses(&mut analysis, header, &counter.processed)?
            else {
                println!("skip\t{fname}\t{hname}");
                continue;
            };
            let path: Vec<_> = inventory
                .path
                .iter()
                .map(|&b| m.name_str(m.block(b).unwrap().value).unwrap().unwrap_or(""))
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
                    m.name_str(block.value)?.unwrap_or(""),
                    m.name_str(use_.operand)?.unwrap_or(""),
                    m.name_str(use_.wide_operand)?.unwrap_or(""),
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
