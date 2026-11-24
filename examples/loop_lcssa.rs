//! Close loop value uses through native SSA reconstruction, deepest loops first.
#[path = "support/loops.rs"]
mod loops;
fn main() {
    if let Err(error) = loops::run(|m, h| Ok(llparse::llvm_transform::form_lcssa(m, h)?.is_some()))
    {
        eprintln!("{error}");
        std::process::exit(1);
    }
}
