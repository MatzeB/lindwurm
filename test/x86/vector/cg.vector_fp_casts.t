SSE2 conversions cover signed/unsigned boundaries, rounding ties, fractional
truncation, subnormals, signed zero, and valid lanes beside poison results.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ export PYTHON_COLORS=0
  $ cg_test.py -o casts.s ${TESTDIR}/vector_fp_casts.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o casts casts.s && ./casts
  > fi
  $ sed 's/+sse2/-sse2/' ${TESTDIR}/vector_fp_casts.ll > disabled.ll
  $ cg_test.py disabled.ll 2>&1 | tail -1
  ValueError: @signed1: X86 vector selection requires SSE2 (and SSE)
