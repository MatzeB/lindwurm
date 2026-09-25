add, sub and bitwise operations narrower than 32 bits are selected as 32-bit
instructions, so only their low bits are defined; the program checks that
extensions, narrow comparisons, division, right shifts, stores and returns of
such results still see the right values, and that an 8-bit counter wraps.
Needs a linux host with a C toolchain to assemble and link.

  $ [ "$(uname -s)" = Linux ] && command -v cc > /dev/null || exit 80

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o narrow_arith.s ${TESTDIR}/narrow_arith.ll
  $ cc -o narrow_arith narrow_arith.s 2> /dev/null
  $ ./narrow_arith
  44 -56 1 0 0 65036 160 0 0 44 -128 1 0 -125989 125006

The sum that is zero in 8 bits is compared as a byte:

  $ sed -n '/^add_is_zero:/,/^\.Lfunc_end/p' narrow_arith.s | grep -E 'add|cmp|test|set'
  add_is_zero:
  \taddl\t%esi, %edi (esc)
  \ttestb\t%dil, %dil (esc)
  \tsete\t%al (esc)
