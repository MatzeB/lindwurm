Value and block names do not enter the labels of blockaddress constants: a
module and its copy without names give the same assembly.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/indirectbr_names.ll -o named.s
  $ cg_test.py ${TESTDIR}/indirectbr_names_stripped.ll -o stripped.s
  $ diff named.s stripped.s
  $ grep -o '\.LBA[0-9A-Za-z_]*' named.s | sort -u
  .LBA8_dispatch_1
  .LBA8_dispatch_2
