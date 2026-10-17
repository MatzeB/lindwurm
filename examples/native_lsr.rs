//! Run native LSR stages; --report prints per-loop outcomes on stderr.
#[path = "support/lsr.rs"]
mod lsr;
fn main() {
    if let Err(error) = lsr::run("native_lsr") {
        eprintln!("{error}");
        std::process::exit(1);
    }
}
