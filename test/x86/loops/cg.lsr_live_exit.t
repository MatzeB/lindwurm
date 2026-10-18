Keep live induction values at loop exits and check the stored values too.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o live.s ${TESTDIR}/lsr_live_exit.ll &&
  >   cc -w -o live live.s 2> /dev/null &&
  >   ./live
  > fi
