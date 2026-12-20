//! The runner processes one function at a time. Its cache belongs to this
//! invocation of the pipeline and is dropped on exit, including stops and errors.
use super::analysis::{AnalysisCache, AnalysisManager, Function};

pub struct PassRunContext<F: Function = crate::mir::MIFunction> {
    cache: AnalysisCache<F>,
}

impl<F: Function> Default for PassRunContext<F> {
    fn default() -> Self {
        Self {
            cache: AnalysisCache::default(),
        }
    }
}
impl<F: Function> PassRunContext<F> {
    pub fn analyses(&mut self) -> AnalysisManager<'_, F> {
        AnalysisManager::new(&mut self.cache)
    }

    pub fn forget(&mut self) {
        self.cache = AnalysisCache::default();
    }

    pub fn run_pass<T>(&mut self, body: impl FnOnce() -> T) -> T {
        let result = body();
        // An unmanaged pass makes no preservation claims.
        self.forget();
        result
    }

    pub fn managed_pass<T, E>(
        &mut self,
        body: impl FnOnce(&mut AnalysisManager<'_, F>) -> Result<T, E>,
    ) -> Result<T, E> {
        let mut am = self.analyses();
        let result = body(&mut am);
        am.finish();
        if result.is_err() {
            self.forget();
        }
        result
    }
}
