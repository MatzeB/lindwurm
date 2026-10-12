CMOV groups in innermost loops become branches when a branch shortens the
loop's critical path (x86/cmov_conversion.py, doc/x86_cmov_conversion.md).
The sifting loops and the unrolled minimum search choose between cheap
indices on a comparison of loaded keys and branch; the running maximum and
the code outside of loops keep their cmovs. Of the minimum search's eight
groups, each reading the minimum of the one before, the first two stay:
their comparisons are not far enough ahead of their values.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o cmov.s ${TESTDIR}/cmov_conversion.ll
  $ sed -n '/^sift:/,/^\.Lfunc_end0/p' cmov.s
  sift:
  \tleaq\t2(%rdx,%rdx), %rax (esc)
  \tcmpq\t%rsi, %rax (esc)
  \tjl\t.LBB0_2 (esc)
  \tmovq\t%rdx, %rax (esc)
  \tretq (esc)
  \t.p2align\t4 (esc)
  .LBB0_2:
  \tleaq\t(%rdx,%rdx), %rax (esc)
  \tmovsd\t16(%rdi,%rax,8), %xmm0 (esc)
  \tucomisd\t8(%rdi,%rax,8), %xmm0 (esc)
  \tleaq\t1(%rax), %rcx (esc)
  \tleaq\t2(%rax), %rax (esc)
  \tja\t.LBB0_4 (esc)
  \tmovq\t%rcx, %rax (esc)
  .LBB0_4:
  \tmovsd\t(%rdi,%rax,8), %xmm0 (esc)
  \tmovsd\t%xmm0, (%rdi,%rdx,8) (esc)
  \tleaq\t2(%rax,%rax), %rcx (esc)
  \tmovq\t%rax, %rdx (esc)
  \tcmpq\t%rsi, %rcx (esc)
  \tjl\t.LBB0_2 (esc)
  \tretq (esc)
  .Lfunc_end0:
  $ grep -cP '^\tcmov' cmov.s
  2
  $ cg_test.py --no-cmov-conversion -o - ${TESTDIR}/cmov_conversion.ll | grep -cP '^\tcmov'
  22

A converted group's results are block arguments of the block behind the
branch, the CMOVs gone:

  $ cg_test.py --stop-after=x86.cmov_conversion.x86_convert_cmovs -o - ${TESTDIR}/cmov_conversion.ll | sed -n '/^mi_function sift_pair/,/^}/p' | grep -E 'cmov|CMOV|JCC'
      JCC_1 LESS | v.10:%EFLAGS
      JCC_1 LESS | v.30:%EFLAGS
      > loop.cmov.true: 
      > loop.cmov.false: 
    loop.cmov.true {
      > loop.cmov.end: v.31, v.29, v.25, v.28
    loop.cmov.false {
      > loop.cmov.end: v.31, v.28, v.21, v.29
    loop.cmov.end(v.32:state, v.18:GR64, v.33:GR64, v.34:GR64) {
      JCC_1 LESS | v.35:%EFLAGS

The results agree with llc's build of the same functions:

  $ cg_test.py -o check.s ${TESTDIR}/cmov_conversion_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o cmov cmov.s check.s && ./cmov
  > fi
  sift 13 1385
  sift 9 1475
  sift_pair 23 3079
  sift_pair 22 3089
  maximum 90 3366
  larger_child 7 1483
  minimum_index 1 3366
  minimum_index 1 3366
