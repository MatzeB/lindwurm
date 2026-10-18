Compile the wrappers, checker and shared-library callees through our backend.
Check linkage choices, varargs, tail frames, memory routines and libm results.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc -o no_plt.s "${TESTDIR}/no_plt.ll"
  $ cg_test.py --check-regalloc -o support.s "${TESTDIR}/no_plt_support.ll"
  $ cc -w -shared support.s -o libno_plt.so
  $ cg_test.py --check-regalloc -o check.s "${TESTDIR}/no_plt_check.ll"
  $ cc -w no_plt.s check.s -L. -lno_plt -Wl,-rpath,"$PWD" -lm -lstdc++ -o check
  $ ./check
