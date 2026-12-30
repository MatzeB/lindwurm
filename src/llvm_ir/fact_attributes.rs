//! Function attributes a backend may ignore on every target.
pub(crate) const FACT_FUNCTION_ATTRIBUTES: &[&str] = &[
    // Facts the optimizer established or the frontend promises.
    "memory",
    "mustprogress",
    "nofree",
    "nosync",
    "willreturn",
    "norecurse",
    "noreturn",
    "nocallback",
    "speculatable",
    "hot",
    "noinline",
    "alwaysinline",
    "inlinehint",
    "local_unnamed_addr",
    "null_pointer_is_valid",
    "nocreateundeforpoison",
    "nodivergencesource",
    // Inlining, outlining and interprocedural contracts. Lindwurm does
    // not run an inliner or outliner or rename functions.
    "flatten",
    "builtin",
    "noduplicate",
    "noipa",
    "nooutline",
    "inline-max-stacksize",
    "no-inline-line-tables",
    "sample-profile-suffix-elision-policy",
    "profile-checksum-mismatch",
    "profile-sample-accurate",
    "use-sample-profile",
    "thinlto-internalize",
    "fmv-features",
    "optdebug",
    "optforfuzzing",
    "noprofile",
    "skipprofile",
    // Coroutines, diagnostics, profiling and frontend annotations that
    // are handled in IR before the backend runs.
    "coro_elide_safe",
    "coro_only_destroy_when_complete",
    "presplitcoroutine",
    "cfi-canonical-jump-table",
    "device-init",
    "instcombine-no-verify-fixpoint",
    // PassBuilder inserts the pre-inlining hooks while optimizing IR.
    // TargetPassConfig owns the distinct *-inlined spellings.
    "instrument-function-entry",
    "instrument-function-exit",
    "memprof",
    "modular-format",
    "kernel",
    "no_openmp",
    "no_openmp_constructs",
    "no_openmp_routines",
    "objc_arc_inert",
    "sycl-module-id",
    "thunk",
    // Interface for GC rewriting and section names for global variables.
    "gc-leaf-function",
    "guard_nocf",
    "instrument",
    "jumptable",
    "bss-section",
    "data-section",
    "relro-section",
    "rodata-section",
    // Sanitizer passes run before the backend, which introduces no
    // sanitizer instrumentation of its own. Attributes that also
    // affect native frames are refused (see doc/x86_attributes.md).
    "disable_sanitizer_instrumentation",
    "no_sanitize_thread",
    "nosanitize_bounds",
    "nosanitize_coverage",
    "sanitize_alloc_token",
    "sanitize_numerical_stability",
    "sanitize_realtime",
    "sanitize_realtime_blocking",
    "sanitize_thread_no_checking_at_run_time",
    // What an allocator is and returns, for the optimizer
    // (doc/memory_disambiguation.md, "Allocation attributes"): the
    // size of the block, from C's alloc_size (jemalloc's je_malloc);
    // alloc, realloc or free and how the block starts out; the family
    // whose free releases it. Clang writes them on the C library's
    // allocators by name, on a definition only from alloc_size or
    // after linking. A fresh block is a separate object only through
    // `noalias` on the return, which is read where calls are.
    "allocsize",
    "allockind",
    "alloc-family",
    "alloc-variant-zeroed",
    // Permissions about floating point.
    "no-trapping-math",
    "no-infs-fp-math",
    "no-nans-fp-math",
    "no-signed-zeros-fp-math",
    "approx-func-fp-math",
    "unsafe-fp-math",
    "less-precise-fpmad",
];
