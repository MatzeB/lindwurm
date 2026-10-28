Long double and the third/fourth scalar FP return members cross ST0/ST1.
LLVM and llpc callers/callees interoperate in both directions. Returned x87
values are drained before later calls; stack slots preserve extended precision.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc --reparse-after=x86_select_instructions ${TESTDIR}/fp80_abi.ll -o abi.s
  $ cg_test.py --check-regalloc ${TESTDIR}/fp80_abi_check.ll -o check.s
  $ clang++ -w abi.s check.s -lm -o check
  $ ./check
  $ llc -O3 -relocation-model=pic ${TESTDIR}/fp80_abi.ll -o oracle.s
LLVM 23's generic va_arg fp80 lowering reads the XMM save area even though
SysV passes long double in memory. Use an explicit overflow-area oracle for
that function, as a C frontend lowers this boundary, rather than adopting it.

  $ llc -O3 -relocation-model=pic ${TESTDIR}/fp80_va_arg_oracle.ll -o va-oracle.s
  $ clang++ -w oracle.s va-oracle.s check.s -lm -o oracle
  $ ./oracle
  $ llc -O3 -relocation-model=pic ${TESTDIR}/fp80_abi_check.ll -o caller.s
  $ clang++ -w abi.s caller.s -lm -o caller
  $ ./caller
