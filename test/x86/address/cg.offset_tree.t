LLVM IR oracle for offset_tree.mi: nested offsets, negative indices,
materialized pointers and unaligned packed products, with store canaries.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o tree.s ${TESTDIR}/offset_tree.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/offset_tree_check.ll &&
  >   cc -w -o check tree.s check.s &&
  >   ./check || echo "$? failed"
  > fi
