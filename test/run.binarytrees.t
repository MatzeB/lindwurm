Compile and run all four functions, including pointer PHIs, recursive calls,
pointer loads/stores, null comparisons, and 64-bit accumulation.

  $ [ "$(uname -s)" = Linux ] && command -v cc > /dev/null || exit 80
  $ PATH=${TESTDIR}/..:$PATH
  $ cg_test.py -o binarytrees.s ${TESTDIR}/binarytrees.ll
  $ cc -no-pie -o binarytrees binarytrees.s 2> /dev/null

  $ ./binarytrees 3
  check: 0
  $ ./binarytrees 4
  check: 31
  $ ./binarytrees 6
  check: 158
  $ ./binarytrees 8
  check: 669
  $ ./binarytrees
  check: 10907
