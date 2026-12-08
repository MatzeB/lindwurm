Check nonlocal returns and both invoke edges with either frame policy.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --stop-before=x86.frame.x86_layout_frame "${TESTDIR}/lifetime_nonlocal.ll" > frame.mi
  $ grep '^func @.*exposes_returns_twice' frame.mi
  func @resume_direct scheduled registers_assigned exposes_returns_twice {
  func @resume_indirect scheduled registers_assigned exposes_returns_twice {

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v clang++ > /dev/null; then
  >   cg_test.py "${TESTDIR}/lifetime_nonlocal_check.ll" > check.s &&
  >   cg_test.py --check-regalloc "${TESTDIR}/lifetime_nonlocal.ll" > colored.s &&
  >   clang++ -w colored.s check.s -o colored &&
  >   ./colored &&
  >   cg_test.py --check-regalloc --no-stack-coloring "${TESTDIR}/lifetime_nonlocal.ll" > separate.s &&
  >   clang++ -w separate.s check.s -o separate &&
  >   ./separate
  > fi
