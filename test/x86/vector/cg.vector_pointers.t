Pointer lanes retain addresses through unaligned memory, shuffles, calls and phis.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ export PYTHON_COLORS=0
  $ cg_test.py -o pointers.s ${TESTDIR}/vector_pointers.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o pointers pointers.s && ./pointers
  > fi

  $ sed 's/+sse2/-sse2/' ${TESTDIR}/vector_pointers.ll > disabled.ll
  $ cg_test.py disabled.ll 2>&1 | tail -1
  ValueError: @swap_loop: X86 vector selection requires SSE2 (and SSE)
