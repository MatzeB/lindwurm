//! Prepare natural-loop preheaders, latches and dedicated exits in native IR.
#[path = "support/loops.rs"]
mod loops;
fn main() {
    if let Err(error) =
        loops::run(|m, h| Ok(llparse::llvm_transform::simplify_loop(m, h)?.is_some()))
    {
        eprintln!("{error}");
        std::process::exit(1);
    }
}
