Stack objects that share storage keep their contents when exceptions and
calls that do not return leave the function while one of them is live.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v clang++ > /dev/null; then
  >   cg_test.py "${TESTDIR}/lifetime_throw_check.ll" > check.s &&
  >   cg_test.py --check-regalloc "${TESTDIR}/lifetime_throw.ll" > colored.s &&
  >   clang++ -w colored.s check.s -o colored &&
  >   ./colored &&
  >   cg_test.py --check-regalloc --no-stack-coloring "${TESTDIR}/lifetime_throw.ll" > separate.s &&
  >   clang++ -w separate.s check.s -o separate &&
  >   ./separate
  > fi
