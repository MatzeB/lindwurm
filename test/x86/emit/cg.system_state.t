Run the intrinsics of system_state.ll that user code may run, and those of the
features this machine has.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o state.s ${TESTDIR}/system_state.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/system_state_check.ll &&
  >   cc -w -o check state.s check.s &&
  >   ./check $(grep -ow "fsgsbase\|ospke\|movdiri\|movdir64b" /proc/cpuinfo | sort -u) || echo "$? failed"
  > fi

Each needs the target feature llc needs.

  $ sed 's/+rtm/-rtm/' ${TESTDIR}/system_state.ll > plain.ll
  $ cg_test.py --function=transaction plain.ll 2>&1 | tail -1
  ValueError: llvm.x86.xbegin requires the rtm target feature
  $ cg_test.py --function=in_transaction plain.ll 2>&1 | tail -1
  ValueError: llvm.x86.xtest requires the rtm target feature
