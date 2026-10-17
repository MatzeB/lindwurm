//! Run native LSR stages; --report prints per-loop outcomes on stderr.
#[path = "support/lsr.rs"]
mod lsr;
fn main() {
    if let Err(error) = lsr::run("x86_strength_reduce") {
        eprintln!("{error}");
        std::process::exit(1);
    }
}
