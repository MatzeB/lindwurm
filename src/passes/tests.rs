use super::analysis::{Analysis, AnalysisManager, Function};
use super::run::PassRunContext;

struct Ir;
impl Function for Ir {
    type View<'a> = &'a [i32];
}

type Manager<'a> = AnalysisManager<'a, Ir>;

#[derive(Clone, Copy, PartialEq, Eq)]
struct Size;
impl Analysis<Ir> for Size {
    type Result = usize;
    fn compare(_: &[i32], old: &usize, new: &usize) -> Option<String> {
        (old != new).then(|| "changed".into())
    }
    const NAME: &'static str = "size";
    const CFG: bool = true;
    fn build(self, ir: &[i32], _: &mut Manager<'_>) -> usize {
        ir.len()
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
struct Scaled(usize);
impl Analysis<Ir> for Scaled {
    type Result = usize;
    fn compare(_: &[i32], old: &usize, new: &usize) -> Option<String> {
        (old != new).then(|| "changed".into())
    }
    const NAME: &'static str = "scaled";
    fn arguments(self) -> String {
        format!("({},)", self.0)
    }
    fn build(self, ir: &[i32], am: &mut Manager<'_>) -> usize {
        if self.0 == 0 {
            return 0;
        }
        self.0
            * *am
                .get_cached_analysis(Size)
                .unwrap_or_else(|| am.get_analysis(ir, Size))
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
struct Other;
impl Analysis<Ir> for Other {
    type Result = usize;
    fn compare(_: &[i32], old: &usize, new: &usize) -> Option<String> {
        (old != new).then(|| "changed".into())
    }
    const NAME: &'static str = "other";
    fn build(self, ir: &[i32], am: &mut Manager<'_>) -> usize {
        *am.get_analysis(ir, Scaled(2))
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
struct Cycle;
impl Analysis<Ir> for Cycle {
    type Result = usize;
    fn compare(_: &[i32], old: &usize, new: &usize) -> Option<String> {
        (old != new).then(|| "changed".into())
    }
    const NAME: &'static str = "cycle";
    fn build(self, ir: &[i32], am: &mut Manager<'_>) -> usize {
        *am.get_analysis(ir, Cycle)
    }
}

#[test]
fn nested_queries() {
    let mut run = PassRunContext::<Ir>::default();
    let mut ir = vec![1];
    let mut am = run.analyses();
    assert!(am.get_cached_analysis(Scaled(0)).is_none());
    assert_eq!(*am.get_analysis(&ir, Size), 1);
    assert_eq!(*am.get_analysis(&ir, Scaled(0)), 0);
    assert_eq!(*am.get_analysis(&ir, Other), 2);
    assert_eq!(*am.get_cached_analysis(Scaled(2)).unwrap(), 2);
    assert!(
        PassRunContext::<Ir>::default()
            .analyses()
            .get_cached_analysis(Size)
            .is_none()
    );
    run.managed_pass(|am: &mut Manager<'_>| {
        am.mark_cfg_analyses_preserved();
        am.mark_analyses_preserved(Scaled(0));
        am.mark_analyses_preserved(Other);
        Ok::<_, ()>(())
    })
    .unwrap();
    assert_eq!(*run.analyses().get_cached_analysis(Other).unwrap(), 2);
    run.managed_pass(|am: &mut Manager<'_>| {
        ir.push(1);
        am.mark_analyses_preserved(Scaled(0));
        am.mark_analyses_preserved(Other);
        Ok::<_, ()>(())
    })
    .unwrap();
    let mut am = run.analyses();
    assert!(am.get_cached_analysis(Other).is_none());
    assert!(am.get_cached_analysis(Scaled(2)).is_none());
    assert_eq!(*am.get_cached_analysis(Scaled(0)).unwrap(), 0);
    assert_eq!(*am.get_analysis(&ir, Other), 4);
}

#[test]
fn failure_and_invalidation() {
    let mut run = PassRunContext::<Ir>::default();
    let mut am = run.analyses();
    let failure = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        am.get_analysis(&[1], Cycle)
    }));
    assert_eq!(
        failure.unwrap_err().downcast_ref::<String>().unwrap(),
        "Analysis cycle: cycle -> cycle"
    );
    assert!(am.get_cached_analysis(Cycle).is_none());
    assert_eq!(*am.get_analysis(&[1], Other), 2);
    am.mark_all_analyses_preserved();
    am.invalidate_all();
    assert!(am.get_cached_analysis(Other).is_none());
    am.finish();
}

#[test]
fn unmarked_and_replaced() {
    let mut run = PassRunContext::<Ir>::default();
    run.analyses().get_analysis(&[1], Size);
    run.run_pass(|| ());
    assert!(run.analyses().get_cached_analysis(Size).is_none());
    run.analyses().get_analysis(&[1], Size);
    run.forget();
    assert!(run.analyses().get_cached_analysis(Size).is_none());
}

#[test]
fn failed_pass_drops_marked_results() {
    let mut run = PassRunContext::<Ir>::default();
    let mut ir = vec![1];
    run.analyses().get_analysis(&ir, Size);
    let failed: Result<(), _> = run.managed_pass(|am| {
        am.mark_all_analyses_preserved();
        ir.push(1);
        Err("failed pass")
    });
    assert_eq!(failed, Err("failed pass"));
    assert!(run.analyses().get_cached_analysis(Size).is_none());
}

#[test]
fn audit_replays_parameters_and_keeps_the_live_cache() {
    let mut ir = vec![1];
    let mut run = PassRunContext::<Ir>::default();
    let mut am = run.analyses();
    am.get_analysis(&ir, Other);
    am.get_analysis(&ir, Scaled(3));
    let mut scratch = Default::default();
    let mut fresh = Manager::new(&mut scratch);
    assert_eq!(am.audit(&ir, &mut fresh), None);
    assert_eq!(*fresh.get_cached_analysis(Other).unwrap(), 2);
    assert_eq!(*fresh.get_cached_analysis(Scaled(3)).unwrap(), 3);
    ir.push(2);
    assert!(
        am.audit(&ir, &mut Manager::new(&mut Default::default()))
            .is_some()
    );
    assert_eq!(*am.get_cached_analysis(Size).unwrap(), 1);
}
