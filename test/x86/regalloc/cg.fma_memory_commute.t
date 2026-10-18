Run the scalar and packed FMA commutations with exact finite inputs. The
single-pass cases in fma_memory_commute.mi cover liveness and opcode choice.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo && grep -qw fma /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o fma.s ${TESTDIR}/fma_memory_commute.ll &&
  >   cc -w -o fma fma.s 2> /dev/null &&
  >   ./fma
  > fi
