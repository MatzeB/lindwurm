//! Inspect function-local immediate post-dominators (None is the virtual exit).
use llparse::llvm_parse;
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let path = std::env::args().nth(1).ok_or("expected input .ll path")?;
    let module = llvm_parse::parse_module(&std::fs::read_to_string(path)?)?;
    for (function, data) in module.functions() {
        if data.declaration {
            continue;
        }
        let info = module.post_dominance_info(function)?;
        for &block in data.blocks() {
            let label = |b| -> Result<String, Box<dyn std::error::Error>> {
                Ok(module
                    .name_str(module.block(b)?.value)?
                    .map(str::to_owned)
                    .unwrap_or_else(|| format!("{b:?}")))
            };
            let parent = match info.immediate_post_dominator(block)? {
                Some(b) => label(b)?,
                None => "<virtual>".into(),
            };
            println!(
                "{}\t{}\t{}",
                module.name_str(data.value)?.unwrap_or("<unnamed>"),
                label(block)?,
                parent
            );
        }
    }
    Ok(())
}
