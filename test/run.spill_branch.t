Same pressure as run.spill.t, but with a fork and a join inside the loop, so
the values also have to be reconciled at a join with two predecessors. Needs a
linux host with a C toolchain to assemble and link.

  $ [ "$(uname -s)" = Linux ] && command -v cc > /dev/null || exit 80

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py --target linux -o spill_branch.s ${TESTDIR}/spill_branch.ll
  $ cc -no-pie -o spill_branch spill_branch.s 2> /dev/null

Half the iterations add k to each accumulator and half subtract it again, so
the sum is back to 1+2+...+20:

  $ ./spill_branch
  [210]
