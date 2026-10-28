Expanded x87 instructions and scratch reads/writes contribute to the cost.
The expression has register-stack duplicates; those are instructions without
memory penalties. The SSE2 fallback also prices control-word memory accesses.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --emit-cost --function chain ${TESTDIR}/fp80_expressions.ll -o chain.s
  Function cost after block layout for chain (heuristic units):
    static: 20.000
    weighted per entry: 20.000
  $ cg_test.py --emit-cost --function fptosi32_sse3 --function fptosi32_sse2 ${TESTDIR}/fp80_conversions.ll -o conversions.s
  Function cost after block layout for fptosi32_sse3 (heuristic units):
    static: 11.000
    weighted per entry: 11.000
  Function cost after block layout for fptosi32_sse2 (heuristic units):
    static: 22.000
    weighted per entry: 22.000
