A jump table with duplicate edges into a block with a struct phi.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/switch_struct_phi.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/switch_struct_phi_check.ll" -o check.s
  $ cc -w implementation.s check.s -o check
  $ ./check
