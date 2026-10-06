CMOV groups in innermost loops become branches when a branch shortens the
loop's critical path (x86/cmov_conversion.py, doc/x86_cmov_conversion.md).
The sifting loops and the unrolled minimum search choose between cheap
indices on a comparison of loaded keys and branch; the running maximum and
the code outside of loops keep their cmovs. Of the minimum search's eight
groups, each reading the minimum of the one before, the first two stay:
their comparisons are not far enough ahead of their values.

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o cmov.s ${TESTDIR}/cmov_conversion.ll
  $ sed -n '/^sift:/,/^\.Lfunc_end0/p' cmov.s
  sift:
  \tleaq\t2(%rdx,%rdx), %rax (esc)
  \tcmpq\t%rsi, %rax (esc)
  \tmovq\t%rdx, %rax (esc)
  \tjge\t.LBB0_3 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tleaq\t(%rdx,%rdx), %rax (esc)
  \tleaq\t2(%rax), %rcx (esc)
  \tincq\t%rax (esc)
  \tmovsd\t(%rdi,%rcx,8), %xmm0 (esc)
  \tucomisd\t(%rdi,%rax,8), %xmm0 (esc)
  \tja\t.LBB0_4 (esc)
  .LBB0_2:
  \tmovsd\t(%rdi,%rax,8), %xmm0 (esc)
  \tmovsd\t%xmm0, (%rdi,%rdx,8) (esc)
  \tleaq\t2(%rax,%rax), %rcx (esc)
  \tmovq\t%rax, %rdx (esc)
  \tcmpq\t%rsi, %rcx (esc)
  \tjl\t.LBB0_1 (esc)
  .LBB0_3:
  \tretq (esc)
  \t.p2align\t4 (esc)
  .LBB0_4:
  \tmovq\t%rcx, %rax (esc)
  \tjmp\t.LBB0_2 (esc)
  .Lfunc_end0:
  $ grep -cP '^\tcmov' cmov.s
  6
  $ cg_test.py --no-cmov-conversion -o - ${TESTDIR}/cmov_conversion.ll | grep -cP '^\tcmov'
  22

A converted group's results are block arguments of the block behind the
branch, the CMOVs gone:

  $ cg_test.py --stop-after=x86.cmov_conversion.x86_convert_cmovs -o - ${TESTDIR}/cmov_conversion.ll | sed -n '/^mi_function sift_pair/,/^}/p' | grep -E 'cmov|CMOV|JCC'
      JCC_1 LESS | v.10:%EFLAGS
      JCC_1 LESS | v.32:%EFLAGS
      > loop.cmov.true: 
      > loop.cmov.false: 
    loop.cmov.true {
      > loop.cmov.end: v.33, v.30, v.31, v.27
    loop.cmov.false {
      > loop.cmov.end: v.33, v.27, v.23, v.30
    loop.cmov.end(v.34:state, v.20:GR64, v.35:GR64, v.36:GR64) {
      JCC_1 LESS | v.37:%EFLAGS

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
