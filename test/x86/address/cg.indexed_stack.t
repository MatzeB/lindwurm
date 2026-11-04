Indexed incoming arrays keep displacement, scale and frame-object identity.
The oracle covers private stores, negative indices, reversed terms, RBP,
dynamic stack changes, wrapping narrow indices and whole-source canaries.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/indexed_stack.ll" -o tested.s
  $ cg_test.py --check-regalloc "${TESTDIR}/indexed_stack_check.ll" -o checker.s
  $ cc -w tested.s checker.s -o checker
  $ ./checker
