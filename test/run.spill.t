Compile a function with more live values than allocatable registers and check
that it still computes the right answer. Needs a linux host with a C toolchain
to assemble and link.

  $ [ "$(uname -s)" = Linux ] && command -v cc > /dev/null || exit 80

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py --target linux -o spill.s ${TESTDIR}/spill.ll
  $ cc -no-pie -o spill spill.s 2> /dev/null

The accumulators' increments cancel out, so the result is their starting sum
1+2+...+20 no matter how many times the loop runs:

  $ ./spill
  [210]
