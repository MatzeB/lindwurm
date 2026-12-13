//! The recurrence analysis of the loop being strength-reduced, kept while the loop changes.
//!
//! Python makes one `LoopRecurrences` per loop (`_prepare`) and keeps its descriptions through
//! the plan and its implementation: a value described before a change is not described again.
//! Rust's analysis borrows the module, so it is suspended while the module changes and taken
//! up again where it stopped ([`open`]). The pipeline says which loop the state belongs to
//! ([`Scope`]); without a scope every [`open`] starts a new analysis.
use std::cell::RefCell;
use std::ops::{Deref, DerefMut};

use crate::llvm_analysis::recurrence::{LoopRecurrences, RecurrenceError, RecurrenceState};
use crate::llvm_ir::{DataLayout, FunctionId, Module};

thread_local! {
    /// Whether a loop is being reduced, and the suspended analysis of it if there is one.
    static CURRENT: RefCell<Option<Option<RecurrenceState>>> = const { RefCell::new(None) };
}

/// The reduction of one loop: the analyses opened while it lives are one analysis.
pub struct Scope(());
impl Scope {
    pub fn enter() -> Self {
        CURRENT.with(|current| *current.borrow_mut() = Some(None));
        Self(())
    }
    /// Drop the suspended analysis: the next [`open`] starts a new one.
    pub fn restart(&mut self) {
        CURRENT.with(|current| *current.borrow_mut() = Some(None));
    }
}
impl Drop for Scope {
    fn drop(&mut self) {
        CURRENT.with(|current| *current.borrow_mut() = None);
    }
}

/// Keep `state` for the next [`open`] of the current scope.
pub fn store(state: RecurrenceState) {
    CURRENT.with(|current| {
        if let Some(slot) = current.borrow_mut().as_mut() {
            *slot = Some(state);
        }
    });
}

/// The function's graph changes: the suspended analysis finds its loops again.
pub fn graph_changed() {
    CURRENT.with(|current| {
        if let Some(Some(state)) = current.borrow_mut().as_mut() {
            state.forget_graph();
        }
    });
}

/// An analysis that goes back to its scope when it is dropped.
pub struct Opened<'m>(Option<LoopRecurrences<'m>>);
impl<'m> Opened<'m> {
    /// The analysis itself, for a consumer that keeps its state another way.
    pub fn into_inner(mut self) -> LoopRecurrences<'m> {
        self.0.take().expect("an open analysis")
    }
}
impl<'m> Deref for Opened<'m> {
    type Target = LoopRecurrences<'m>;
    fn deref(&self) -> &Self::Target {
        self.0.as_ref().expect("an open analysis")
    }
}
impl DerefMut for Opened<'_> {
    fn deref_mut(&mut self) -> &mut Self::Target {
        self.0.as_mut().expect("an open analysis")
    }
}
impl Drop for Opened<'_> {
    fn drop(&mut self) {
        if let Some(analysis) = self.0.take() {
            store(analysis.suspend());
        }
    }
}

/// The analysis of the current scope, taken up where it was suspended, or a new one.
pub fn open<'m>(
    module: &'m Module,
    function: FunctionId,
    layout: &'m DataLayout,
) -> Result<Opened<'m>, RecurrenceError> {
    let state = CURRENT.with(|current| current.borrow_mut().as_mut().and_then(Option::take));
    let analysis = match state {
        Some(state) => LoopRecurrences::resume(module, function, layout, state)?,
        None => LoopRecurrences::new(module, function, layout)?,
    };
    Ok(Opened(Some(analysis)))
}
