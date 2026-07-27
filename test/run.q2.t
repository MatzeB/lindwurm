Compile the n-queens program and check that it actually computes the right
answers. Needs a linux host with a C toolchain to assemble and link.

  $ [ "$(uname -s)" = Linux ] && command -v cc > /dev/null || exit 80

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o q2.s ${TESTDIR}/q2.ll
  $ cc -no-pie -o q2 q2.s 2> /dev/null

ELF functions and private objects carry type and size metadata:

  $ grep -E '^\.(type|size)[[:space:]]+(main|\.L\.str),' q2.s
  .type	main,@function
  .size	main, .Lfunc_end0-main
  .type	.L.str,@object
  .size	.L.str, 7

All three null-terminated strings use the null-appending directive:

  $ grep -c '^[[:space:]]*\.asciz' q2.s
  3

Default board size is 8:

  $ ./q2
  The 8-queens problem has 92 solutions.

  $ ./q2 1
  The 1-queens problem has 1 solutions.
  $ ./q2 4
  The 4-queens problem has 2 solutions.
  $ ./q2 5
  The 5-queens problem has 10 solutions.
  $ ./q2 6
  The 6-queens problem has 4 solutions.
  $ ./q2 9
  The 9-queens problem has 352 solutions.
  $ ./q2 10
  The 10-queens problem has 724 solutions.

Wrong number of arguments prints the usage:

  $ ./q2 a b
  usage: queens
