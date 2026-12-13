Struct results whose members fill the result registers, and a struct with
vector members on the stack: our callers and callees interoperate with llc's
both ways. The assembly is struct_members_asm.mi.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v llc > /dev/null; then
  >   cg_test.py -o callee.s ${TESTDIR}/struct_members.ll &&
  >   cg_test.py -o caller.s ${TESTDIR}/struct_members_check.ll &&
  >   llc -relocation-model=pic -o llc_callee.s ${TESTDIR}/struct_members.ll &&
  >   llc -relocation-model=pic -o llc_caller.s ${TESTDIR}/struct_members_check.ll &&
  >   for pair in "caller callee" "caller llc_callee" "llc_caller callee"; do
  >     set -- $pair
  >     cc -w -o members $1.s $2.s -lgcc -lm && ./members || echo "$pair: $? failed"
  >   done
  > fi
