Unwind through a record-only call frame, saved-register pushes and dynamic
allocations. Tail calls release the record before jumping; both exits of a
conditional function restore it. Silent success; failures print their names.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc ${TESTDIR}/frame_record.ll -o frames.s &&
  >   cg_test.py --check-regalloc ${TESTDIR}/frame_record_check.ll -o check.s &&
  >   cc -w frames.s check.s -o check &&
  >   ./check
  > fi
