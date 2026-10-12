Scalar/vector bitcasts preserve lane order, sign bits, and NaN payloads in
both directions; the inverse direction uses an independent load.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ export PYTHON_COLORS=0
  $ cg_test.py -o bitcasts.s ${TESTDIR}/vector_bitcasts.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o bitcasts bitcasts.s && ./bitcasts
  > fi
  $ sed 's/+sse2/-sse2/' ${TESTDIR}/vector_bitcasts.ll > disabled.ll
  $ cg_test.py disabled.ll 2>&1 | tail -1
  ValueError: @cast0: X86 vector selection requires SSE2 (and SSE)
