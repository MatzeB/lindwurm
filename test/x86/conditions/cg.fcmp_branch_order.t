Compound floating-point branches preserve every ordered/unordered truth
value with either fall-through edge and with neither successor following.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --run-pass=x86.emit.x86_emit_function --asm=full -o branches.s ${TESTDIR}/fcmp_branch_order.mi &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/fcmp_branch_order_check.ll &&
  >   cc -w -o check branches.s check.s &&
  >   ./check || echo "$? failed"
  > fi
