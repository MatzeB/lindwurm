Preserve fixed incoming GPRs and XMMs, including duplicated/permuted call inputs.
Also check that a later spill reads the original value before its first move.

  $ [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null || exit 80
  $ PATH=${TESTDIR}/..:$PATH
  $ cg_test.py -o preserve.s ${TESTDIR}/regalloc_preserve.ll
  $ cc -O2 -no-pie -o preserve preserve.s ${TESTDIR}/regalloc_preserve.c
  $ ./preserve
  register preservation: OK
