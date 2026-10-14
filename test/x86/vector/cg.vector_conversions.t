Keep: CLI rejects vector code when SSE2 is explicitly disabled.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ export PYTHON_COLORS=0
  $ sed 's/+sse2/-sse2/' ${TESTDIR}/vector_conversions.ll > disabled.ll
  $ cg_test.py disabled.ll 2>&1 | tail -1
  ValueError: @signed_pair: X86 vector selection requires SSE2 (and SSE)
