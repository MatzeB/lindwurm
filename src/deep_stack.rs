//! Running deep recursion on a stack large enough for it.
//!
//! The recurrence analysis follows Python's recursive functions, whose depth only Python's own
//! bounds (`_warm_up`, `_MAX_NESTING`) limit. [`run`] gives such work a thread with a large
//! stack, once: work already on such a thread runs in place. The driver runs a compile this way,
//! and the analysis's entry points do for callers that use it directly.

use std::cell::Cell;

/// The stack of a deep thread: address space, of which only what is used is ever touched.
const STACK_BYTES: usize = 256 << 20;

thread_local! {
    static DEEP: Cell<bool> = const { Cell::new(false) };
}

/// Run `work` on a thread with a large stack, or in place on such a thread. A panic of `work`
/// goes on in the caller.
pub fn run<R: Send>(work: impl FnOnce() -> R + Send) -> R {
    if DEEP.get() {
        return work();
    }
    std::thread::scope(|scope| {
        let thread = std::thread::Builder::new()
            .name("deep stack".into())
            .stack_size(STACK_BYTES)
            .spawn_scoped(scope, || {
                DEEP.set(true);
                work()
            })
            .expect("a thread for deep recursion");
        thread
            .join()
            .unwrap_or_else(|panic| std::panic::resume_unwind(panic))
    })
}
