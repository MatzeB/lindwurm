  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --asm=full --start-before=x86.passes.x86_merge_identical_blocks "$TESTDIR/merge_colored_slots.mi" > colored.s
  $ cg_test.py --check-regalloc "$TESTDIR/merge_colored_slots_check.ll" > check.s
  $ cc -w -o check colored.s check.s
  $ ./check
  colored slots ok
