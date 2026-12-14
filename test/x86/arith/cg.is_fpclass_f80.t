The classes of x86_fp80 values, encodings the x87 refuses included,
against llc's.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ]; then
  >   cg_test.py -o check.s ${TESTDIR}/is_fpclass_f80_check.ll
  >   sed 's/@t_/@o_/' ${TESTDIR}/is_fpclass_f80.ll > oracle.ll
  >   llc -O3 -relocation-model=pic oracle.ll -o oracle.s
  >   cg_test.py --check-regalloc -o classes.s ${TESTDIR}/is_fpclass_f80.ll
  >   cc -w classes.s oracle.s check.s -o check && ./check || echo "$? failed"
  > fi
