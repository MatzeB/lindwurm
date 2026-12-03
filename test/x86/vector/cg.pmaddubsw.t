  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "$TESTDIR/pmaddubsw.ll" > pmaddubsw.s
  $ cg_test.py --check-regalloc "$TESTDIR/pmaddubsw_check.ll" > check.s
  $ cc -w -o check pmaddubsw.s check.s
  $ if grep -qw ssse3 /proc/cpuinfo; then
  >   args=()
  >   if grep -qw avx /proc/cpuinfo; then args+=(avx); fi
  >   if grep -qw avx2 /proc/cpuinfo; then args+=(avx2); fi
  >   ./check "${args[@]}"
  > else
  >   echo "pmaddubsw ok"
  > fi
  pmaddubsw ok
  $ sed 's/+ssse3,-avx/-ssse3,-avx/; s/+avx2/-avx2/' "$TESTDIR/pmaddubsw.ll" > unsupported.ll
  $ if cg_test.py --function=ssse3_reg unsupported.ll > /dev/null 2> error; then exit 1; fi
  $ grep -o 'llvm.x86.ssse3.pmadd.ub.sw.128 requires the ssse3 target feature' error
  llvm.x86.ssse3.pmadd.ub.sw.128 requires the ssse3 target feature
  $ if cg_test.py --function=avx2_reg unsupported.ll > /dev/null 2> error; then exit 1; fi
  $ grep -o 'llvm.x86.avx2.pmadd.ub.sw requires the avx2 target feature' error
  llvm.x86.avx2.pmadd.ub.sw requires the avx2 target feature
