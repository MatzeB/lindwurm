Addresses of symbols as immediates, resolved by the linker in an executable
without PIE (symbol_immediates_asm.mi has the code).

  $ PATH="${TESTDIR}/../../../..:$PATH"
  $ cg_test.py --relocation-model=static "${TESTDIR}/symbol_immediates.ll" -o tested.s
  $ cg_test.py "${TESTDIR}/symbol_immediates_check.ll" -o check.s
  $ cc -w -no-pie tested.s check.s -o check
  $ ./check

Position-independent code has no such immediates.

  $ cg_test.py "${TESTDIR}/symbol_immediates.ll" -o pic.s
  $ grep -cE '\$(g|alias|big|absent|first|second)\b' pic.s
  0
  [1]
