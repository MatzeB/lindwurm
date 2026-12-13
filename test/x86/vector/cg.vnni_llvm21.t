  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "$TESTDIR/vnni_llvm21.ll" > vnni.s
  $ cg_test.py --check-regalloc "$TESTDIR/vnni_llvm21_check.ll" > check.s
  $ cc -w -o check vnni.s check.s
  $ if grep -qw avx_vnni /proc/cpuinfo && grep -qw avx512_vnni /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then ./check; else echo "LLVM 21 VNNI okay"; fi
  LLVM 21 VNNI okay
