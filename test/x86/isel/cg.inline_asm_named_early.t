A fixed early-clobber result may read its tied input before writing that
register. Any other input needs its own home even when it reads the same
SSA value.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/inline_asm_named_early.ll" -o early.s
  $ cc -w early.s -o early
  $ ./early
