Operations, stores and comparisons of integers of odd widths, against llc's
code.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ]; then
  >   cg_test.py -o check.s ${TESTDIR}/odd_integers_check.ll
  >   sed 's/@t_/@o_/' ${TESTDIR}/odd_integers.ll > oracle.ll
  >   llc -O3 -relocation-model=pic oracle.ll -o oracle.s
  >   cg_test.py --check-regalloc -o odd.s ${TESTDIR}/odd_integers.ll &&
  >   cc -w odd.s oracle.s check.s -o check && ./check || echo "$? failed"
  > fi
