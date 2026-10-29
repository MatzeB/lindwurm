The carry out of an addition as C computes it, `a + b <u a`, read from the
`add`'s carry flag; a sum plus such a carry, a difference less a borrow, as
one `adc` or `sbb`; the low half of a word as a 32-bit move; and a
multiply-accumulate loop of word halves, as OpenSSL's portable
bn_mul_add_words: against precomputed results.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/carry_idiom.ll" > idiom.s
  $ cg_test.py "${TESTDIR}/carry_idiom_check.ll" > check.s
  $ cc -w idiom.s check.s -o check
  $ ./check
