LLVM IR oracle for address_arguments.mi: both alternatives of fixed-field
joins, nested negative offsets, loop entries/backedges, escaping pointers,
independent bases and variable indices.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o joins.s ${TESTDIR}/address_arguments.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/address_arguments_check.ll &&
  >   cc -w -o check joins.s check.s &&
  >   ./check || echo "$? failed"
  > fi
