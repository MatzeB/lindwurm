fp128 values in vector registers and their arithmetic in the runtime library
(isel/quad.py), with arguments in registers and on the stack, against llc's
code.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ]; then
  >   cg_test.py -o check.s ${TESTDIR}/fp128_check.ll
  >   sed 's/@t_/@o_/' ${TESTDIR}/fp128.ll > oracle.ll
  >   llc -O3 -relocation-model=pic oracle.ll -o oracle.s
  >   cg_test.py --check-regalloc -o quad.s ${TESTDIR}/fp128.ll &&
  >   cc -w quad.s oracle.s check.s -lm -o check && ./check || echo "$? failed"
  > fi
