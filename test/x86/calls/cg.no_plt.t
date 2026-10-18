  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc -o no_plt.s "${TESTDIR}/no_plt.ll"
  $ clang -w -Qunused-arguments -O2 -fPIC -shared "${TESTDIR}/no_plt_support.c" -o libno_plt.so
  $ clang -w -Qunused-arguments -O2 -c "${TESTDIR}/no_plt_check.c" -o check.o
  $ clang++ -w -Qunused-arguments no_plt.s check.o -L. -lno_plt -Wl,-rpath,"$PWD" -lm -o check
  $ ./check
