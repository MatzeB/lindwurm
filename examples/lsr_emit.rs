//! Exercise native LSR instruction emission on its integration fixture.
use llparse::{llvm_parse, llvm_print};
#[path = "support/emitter_smoke.rs"]
mod emitter_smoke;
fn main() -> Result<(), String> {
    let path = std::env::args()
        .nth(1)
        .ok_or("usage: lsr_emit tests/fixtures/lsr_expand_emitter.ll")?;
    let mut module =
        llvm_parse::parse_module(&std::fs::read_to_string(path).map_err(|e| e.to_string())?)
            .map_err(|e| e.to_string())?;
    emitter_smoke::run(&mut module).map_err(|e| e.to_string())?;
    print!(
        "{}",
        llvm_print::print_module(&module).map_err(|e| e.to_string())?
    );
    Ok(())
}
