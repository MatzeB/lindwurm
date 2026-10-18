Keep the loop count in the header's register through its join. Check the
original sieve, including bounds that bypass the loop and the 10M workload.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/../../inputs/nsieve.ll -o nsieve.s
  $ clang -Wno-unused-command-line-argument nsieve.s -o nsieve
  $ for n in 0 1 2 3 10 100 20000 10000000; do ./nsieve "$n" || exit 1; done
  Primes up to 0: 0
  Primes up to 1: 0
  Primes up to 2: 0
  Primes up to 3: 1
  Primes up to 10: 4
  Primes up to 100: 25
  Primes up to 20000: 2262
  Primes up to 10000000: 664579
