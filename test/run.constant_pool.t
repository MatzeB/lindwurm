Constants recreated from the constant pool after a call keep their values.

  $ [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null || exit 80
  $ PATH=${TESTDIR}/..:$PATH
  $ cg_test.py -o pool.s ${TESTDIR}/constant_pool.ll
  $ cg_test.py -o check.s ${TESTDIR}/constant_pool_check.ll
  $ cc -w -o pool pool.s check.s
  $ ./pool
  constant pool: OK
