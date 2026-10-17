//! Query effective debug subprogram flags using native fields and defaults.
use llparse::llvm_parse;

fn main() -> Result<(), String> {
    let path = std::env::args()
        .nth(1)
        .ok_or("usage: debug_subprogram_flags FILE.ll")?;
    let source = std::fs::read_to_string(path).map_err(|error| error.to_string())?;
    let module = llvm_parse::parse_module(&source).map_err(|error| format!("{error:?}"))?;
    for (_, node) in module.metadata_nodes() {
        if let Some(data) = &node.data
            && let Some(flags) = data
                .debug_subprogram_flags()
                .map_err(|error| format!("{error:?}"))?
        {
            println!("flags={flags}");
        }
    }
    Ok(())
}
