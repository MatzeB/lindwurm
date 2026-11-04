A returning-twice call can resume after the caller changed memory. The read
must keep the value observed before the initial setjmp, for both direct and
indirect calls. The oversized aligned buffer accommodates Linux jmp_buf.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o subject.s ${TESTDIR}/guarded_load_returns_twice.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/guarded_load_returns_twice_check.ll &&
  >   cc -w -o check subject.s check.s &&
  >   ./check || echo "$? failed"
  > fi
