The sign and carry of one folded ADD are needed in different blocks.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/flag_remat_add_load.ll" -o regression.s
  $ cc -w regression.s -o regression
  $ ./regression
