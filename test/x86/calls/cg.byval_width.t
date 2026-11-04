Byval snapshots, vector-register call arguments, bounded memcpy/memmove and
volatile scalar copies against a byte-pattern oracle and whole-buffer canaries.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc "${TESTDIR}/byval_width.ll" -o tested.s &&
  >   cg_test.py --check-regalloc "${TESTDIR}/byval_width_check.ll" -o checker.s &&
  >   cc -w tested.s checker.s -o checker &&
  >   ./checker || echo "$? failed"
  > fi

Static and dynamic outgoing areas share the supported ABI alignment limit.

  $ cg_test.py --start-before=x86.isel.call_rewrites.x86_rewrite_libcalls --function copy_align32 "${TESTDIR}/byval_width_reject.mi" > /dev/null 2> alignment.err; test "$?" -ne 0
  $ grep -F 'ValueError: Byval stack alignment above 16 bytes is unsupported' alignment.err
  ValueError: Byval stack alignment above 16 bytes is unsupported
  $ cg_test.py --start-before=x86.isel.call_rewrites.x86_rewrite_libcalls --function dynamic_align32 "${TESTDIR}/byval_width_reject.mi" > /dev/null 2> dynamic.err; test "$?" -ne 0
  $ grep -F 'ValueError: Byval stack alignment above 16 bytes is unsupported' dynamic.err
  ValueError: Byval stack alignment above 16 bytes is unsupported
