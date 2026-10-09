Loops whose exit test reads the counter from before its update get the update
rotated to the top of the loop before selection (isel/induction.py).
The results must not change: fib2's recursion, a 32-bit counter stepping by
-3 and read after the loop, a start value that wraps when rotated, and a
counter entering its loop from two blocks. Needs a linux host with a C
toolchain to assemble and link.

  $ [ "$(uname -s)" = Linux ] && command -v cc > /dev/null || exit 80

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o induction.s ${TESTDIR}/induction.ll
  $ cc -o induction induction.s 2> /dev/null
  $ ./induction
  121393 2077 -2147480646 -2147474640 2002 5253 166667775

The loop of fib() is one block: the counter is decremented in place at its
top, and the preheader falls into it.

  $ sed -n '/^fib:/,/^\.Lfunc_end/p' induction.s | grep -A6 'p2align'
  \t.p2align\t4 (esc)
  .LBB0_2:
  \tleaq\t-3(%rbx), %rdi (esc)
  \tcallq\tfib@PLT (esc)
  \taddq\t%rax, %r15 (esc)
  \tdecq\t%rbx (esc)
  \tcmpq\t$3, %rbx (esc)
