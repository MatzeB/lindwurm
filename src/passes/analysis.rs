//! Read-only analyses of one function, shared across pass invocations.
//! The IR view is supplied at query time so a pass can mutate the function
//! between queries without keeping a borrow alive.

use std::any::{Any, TypeId};
use std::rc::Rc;

pub trait Function: 'static {
    type View<'a>: Copy;
}

impl Function for crate::mir::MIFunction {
    type View<'a> = (&'a crate::mir::Context, &'a Self);
}

/// Rust's counterpart of @analysis. A builder's type identifies the function,
/// and its fields are the positional arguments. Names are for diagnostics only.
pub trait Analysis<F: Function>: Copy + Eq + 'static {
    type Result: 'static;
    const NAME: &'static str;
    const CFG: bool = false;
    fn compare(function: F::View<'_>, old: &Self::Result, new: &Self::Result) -> Option<String>;
    fn arguments(self) -> String {
        "()".into()
    }
    fn build(self, function: F::View<'_>, am: &mut AnalysisManager<'_, F>) -> Self::Result;
}

type Replay<F> =
    fn(&Entry<F>, <F as Function>::View<'_>, &mut AnalysisManager<'_, F>) -> Option<String>;

fn replay<F: Function, A: Analysis<F>>(
    entry: &Entry<F>,
    function: F::View<'_>,
    fresh: &mut AnalysisManager<'_, F>,
) -> Option<String> {
    let build = *entry.key.downcast_ref::<A>().unwrap();
    let old = entry.result.downcast_ref::<A::Result>().unwrap();
    let new = fresh.get_analysis(function, build);
    A::compare(function, old, &new)
        .map(|diff| format!("Stale analysis {}{}: {diff}", A::NAME, build.arguments()))
}

struct Entry<F: Function> {
    replay: Replay<F>,
    key: Rc<dyn Any>,
    cfg: bool,
    result: Rc<dyn Any>,
    dependencies: Vec<Rc<dyn Any>>,
}

impl<F: Function> Default for AnalysisCache<F> {
    fn default() -> Self {
        Self {
            entries: Vec::new(),
        }
    }
}

pub struct AnalysisCache<F: Function> {
    // Completion order puts dependencies before their users. There are only
    // four parameterless analyses in the machine pipeline.
    entries: Vec<Entry<F>>,
}

struct Frame {
    name: &'static str,
    key: Rc<dyn Any>,
    dependencies: Vec<Rc<dyn Any>>,
}

pub struct AnalysisManager<'a, F: Function> {
    cache: &'a mut AnalysisCache<F>,
    active: Vec<Frame>,
    all: bool,
    cfg: bool,
    named: Vec<TypeId>,
}

impl<'a, F: Function> AnalysisManager<'a, F> {
    pub fn new(cache: &'a mut AnalysisCache<F>) -> Self {
        Self {
            cache,
            active: Vec::new(),
            all: false,
            cfg: false,
            named: Vec::new(),
        }
    }

    pub fn get_analysis<A: Analysis<F>>(
        &mut self,
        function: F::View<'_>,
        build: A,
    ) -> Rc<A::Result> {
        if let Some(result) = self.get_cached_analysis(build) {
            return result;
        }
        if self
            .active
            .iter()
            .any(|frame| frame.key.downcast_ref() == Some(&build))
        {
            let mut names: Vec<_> = self.active.iter().map(|frame| frame.name).collect();
            names.push(A::NAME);
            panic!("Analysis cycle: {}", names.join(" -> "));
        }
        self.active.push(Frame {
            name: A::NAME,
            key: Rc::new(build),
            dependencies: Vec::new(),
        });
        // Pop even on failure, without publishing a partial result.
        let result =
            std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| build.build(function, self)));
        let frame = self.active.pop().unwrap();
        let result = Rc::new(result.unwrap_or_else(|error| std::panic::resume_unwind(error)));
        self.cache.entries.push(Entry {
            replay: replay::<F, A>,
            key: frame.key,
            cfg: A::CFG,
            dependencies: frame.dependencies,
            result: result.clone(),
        });
        if let Some(parent) = self.active.last_mut() {
            parent
                .dependencies
                .push(self.cache.entries.last().unwrap().key.clone());
        }
        result
    }

    pub fn get_cached_analysis<A: Analysis<F>>(&mut self, build: A) -> Option<Rc<A::Result>> {
        let entry = self
            .cache
            .entries
            .iter()
            .find(|e| e.key.downcast_ref() == Some(&build))?;
        if let Some(parent) = self.active.last_mut()
            && !parent
                .dependencies
                .iter()
                .any(|key| Rc::ptr_eq(key, &entry.key))
        {
            parent.dependencies.push(entry.key.clone());
        }
        Some(
            entry
                .result
                .clone()
                .downcast()
                .expect("analysis result type"),
        )
    }

    /// Replay in insertion order. All nested lookups use the same fresh
    /// cache, never a surviving result of this pass.
    pub fn audit(
        &self,
        function: F::View<'_>,
        fresh: &mut AnalysisManager<'_, F>,
    ) -> Option<String> {
        assert!(
            fresh.cache.entries.is_empty(),
            "Audit requires a fresh manager"
        );
        self.cache
            .entries
            .iter()
            .find_map(|entry| (entry.replay)(entry, function, fresh))
    }

    fn check_writing(&self) {
        assert!(
            self.active.is_empty(),
            "An analysis cannot change preservation or invalidate"
        );
    }

    pub fn mark_all_analyses_preserved(&mut self) {
        self.check_writing();
        self.all = true;
    }

    pub fn mark_cfg_analyses_preserved(&mut self) {
        self.check_writing();
        self.cfg = true;
    }

    pub fn mark_analyses_preserved<A: Analysis<F>>(&mut self, _: A) {
        self.check_writing();
        self.named.push(TypeId::of::<A>());
    }

    pub fn invalidate_all(&mut self) {
        self.check_writing();
        self.cache.entries.clear();
        self.named.clear();
        self.cfg = false;
        self.all = false;
    }

    /// Consuming the view closes it. Filter in completion order, keeping
    /// an entry only if every direct dependency has already survived.
    pub fn finish(self) {
        self.check_writing();
        if self.all {
            return;
        }
        let entries = &mut self.cache.entries;
        let mut kept = 0;
        for i in 0..entries.len() {
            let entry = &entries[i];
            if (self.cfg && entry.cfg || self.named.contains(&entry.key.as_ref().type_id()))
                && entry
                    .dependencies
                    .iter()
                    .all(|dep| entries[..kept].iter().any(|e| Rc::ptr_eq(&e.key, dep)))
            {
                entries.swap(kept, i);
                kept += 1;
            }
        }
        entries.truncate(kept);
    }
}
