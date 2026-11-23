//! Tables generated from LLVM's X86.td by `scripts/generate_x86_tables.py`, run by `build.rs` into
//! `OUT_DIR` (doc/x86_tables_plan.md). They are not in git.

macro_rules! generated {
    ($($(#[$attr:meta])* $name:ident),*) => {
        $(
            $(#[$attr])*
            pub mod $name {
                include!(concat!(env!("OUT_DIR"), "/x86_tables/", stringify!($name), ".rs"));
            }
        )*
    };
}

generated! {
    #[allow(non_upper_case_globals)] features,
    #[allow(non_upper_case_globals)] registers,
    folds,
    #[allow(non_upper_case_globals)] instructions
}
