  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "$TESTDIR/return_address.ll" > code.s
  $ cg_test.py --check-regalloc "$TESTDIR/return_address_check.ll" > check.s
  $ cc -w code.s check.s -o check
  $ ./check
  return address ok
  $ sed 's/"frame-pointer"="all"/"frame-pointer"="none"/' "$TESTDIR/return_address.ll" > omitted.ll
  $ cg_test.py --function=caller_addresses omitted.ll 2>&1 | grep '^ValueError:'
  ValueError: llvm.frameaddress level 1 requires "frame-pointer"="all"
  $ sed 's/@llvm.returnaddress(i32 0)/@llvm.returnaddress(i32 1)/' omitted.ll > omitted-pc.ll
  $ cg_test.py --function=return_pc omitted-pc.ll 2>&1 | grep '^ValueError:'
  ValueError: llvm.returnaddress level 1 requires "frame-pointer"="all"
