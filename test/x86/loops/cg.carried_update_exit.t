The post-increment exit uses the updated counter, without making the old
counter live around the backedge. Check stores and exit values, descending
and wrapping updates, genuine old-value reads and unrelated arithmetic.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o subject.s ${TESTDIR}/carried_update_exit.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/carried_update_exit_check.ll &&
  >   cc -w -o check subject.s check.s &&
  >   ./check || echo "$? failed"
  > fi

The existing strength-reduction example also crosses INT_MAX at 32 bits.

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o induction.s ${TESTDIR}/induction.ll &&
  >   cc -w -o induction induction.s &&
  >   induction_output=$(./induction) &&
  >   test "$induction_output" = "121393 2077 -2147480646 -2147474640 2002 5253 166667775" || echo "wrapping induction failed"
  > fi
