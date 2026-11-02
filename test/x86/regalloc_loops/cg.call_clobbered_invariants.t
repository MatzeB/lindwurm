Loop phi residency across a call that overwrites its loaded source and all
vector registers; check both halves of each vector and unchanged backedges.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx512vl /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o loop.s ${TESTDIR}/call_clobbered_invariants.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/call_clobbered_invariants_check.ll &&
  >   cc -w -o check loop.s check.s &&
  >   ./check || echo "$? failed"
  > fi
