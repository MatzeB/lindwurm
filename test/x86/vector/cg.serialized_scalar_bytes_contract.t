Complete byte orders and partial stores keep their exact memory footprints.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/serialized_scalar_bytes_runtime.ll" -o bytes.s
  $ cg_test.py "${TESTDIR}/serialized_scalar_bytes_runtime_check.ll" -o check.s
  $ cc -w bytes.s check.s -o check
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ]; then ./check; fi
