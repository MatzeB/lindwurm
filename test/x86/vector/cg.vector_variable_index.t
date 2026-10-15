Lanes at a variable index go through a stack slot: legal, split and
three-lane vectors, an insert, and TSVC's search for the first lane over a
limit, read at the index cttz.elts finds.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --function extract_v4f64 ${TESTDIR}/vector_variable_index.ll | sed -n '/^extract_v4f64:/,/retq/p'
  extract_v4f64:
  \tsubq\t$40, %rsp (esc)
  \tmovups\t(%rdi), %xmm0 (esc)
  \tmovups\t%xmm0, (%rsp) (esc)
  \tmovups\t16(%rdi), %xmm0 (esc)
  \tmovups\t%xmm0, 16(%rsp) (esc)
  \tandl\t$3, %esi (esc)
  \tmovsd\t(%rsp,%rsi,8), %xmm0 (esc)
  \taddq\t$40, %rsp (esc)
  \tretq (esc)
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py -o index.s ${TESTDIR}/vector_variable_index.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/vector_variable_index_check.ll &&
  >   cc -w -o index index.s check.s 2> /dev/null &&
  >   ./index; echo "failures $?"
  > fi
  failures 0
