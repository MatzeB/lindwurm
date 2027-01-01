Integer reads repeated in every lane, broadcast from memory: every lane
holds the value, the read stays before a store to the same place, and a
scalar that is read too is kept.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/integer_load_splats.ll -o splats.s
  $ cg_test.py --check-regalloc ${TESTDIR}/integer_load_splats_check.ll -o check.s
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx512vl /proc/cpuinfo; then
  >   cc -w -no-pie splats.s check.s -o check
  >   ./check
  > fi
