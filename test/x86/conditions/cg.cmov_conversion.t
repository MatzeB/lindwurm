Keep: the CLI override and final CMOV counts cover pipeline integration.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py -o - ${TESTDIR}/cmov_conversion.ll | grep -cE '^[[:space:]]cmov'
  2
  $ cg_test.py --no-cmov-conversion -o - ${TESTDIR}/cmov_conversion.ll | grep -cE '^[[:space:]]cmov'
  22
