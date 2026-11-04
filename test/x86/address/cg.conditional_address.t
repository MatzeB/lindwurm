Indexed pointers with local memory accesses and conditional register uses:
check both paths, signed offsets, all-path register uses, escaping pointers
and memory reads in another block.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o address.s ${TESTDIR}/conditional_address.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/conditional_address_check.ll &&
  >   cc -w -o check address.s check.s &&
  >   ./check || echo "$? failed"
  > fi
