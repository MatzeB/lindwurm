Keep: command-line disable options control the whole pipeline; early and late
return-duplication transformations are recorded in tail_duplication*.mi.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --early-tail-duplication 0 --tail-duplication 0 -o - ${TESTDIR}/tail_duplication.ll | sed -n '/^varint:/,/^\.Lfunc_end/p' | grep -cE '^[[:space:]]jmp'
  1
