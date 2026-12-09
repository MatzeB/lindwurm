Check nonlocal returns and both invoke edges with either frame policy. Both
setjmp functions reach frame layout with their abnormal edges, which
frame coloring sees (doc/returns_twice.md).

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --stop-before=x86.frame.x86_layout_frame "${TESTDIR}/lifetime_nonlocal.ll" > frame.mi
  $ grep -c 'g.abnormal_dispatch' frame.mi
  2

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v clang++ > /dev/null; then
  >   cg_test.py "${TESTDIR}/lifetime_nonlocal_check.ll" > check.s &&
  >   cg_test.py --check-regalloc "${TESTDIR}/lifetime_nonlocal.ll" > colored.s &&
  >   clang++ -w colored.s check.s -o colored &&
  >   ./colored &&
  >   cg_test.py --check-regalloc --no-stack-coloring "${TESTDIR}/lifetime_nonlocal.ll" > separate.s &&
  >   clang++ -w separate.s check.s -o separate &&
  >   ./separate
  > fi
