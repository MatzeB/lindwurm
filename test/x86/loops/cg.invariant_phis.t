Operations on block arguments of loop invariants move into the edges that
feed them (isel/invariant_phis.py; invariant_phis.mi shows the rewrite). In
@steps8 the steps are spilled: each path adds its own from their slots,
without copying them from slot to slot or reloading them.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc ${TESTDIR}/invariant_phis.ll -o loop.s
  $ awk '/^steps8:/,/^\.Lfunc_end0/' loop.s > steps8.s
  $ grep -cP 'addl\t\d*\(%rsp\), ' steps8.s
  11
  $ grep -P 'movl\t\d*\(%rsp\), %' steps8.s
  [1]

  $ cg_test.py --check-regalloc ${TESTDIR}/invariant_phis_check.ll -o check.s
  $ cc -w loop.s check.s -o check
  $ ./check
