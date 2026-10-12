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
  $ grep -cE '^[[:space:]]cmov' cmov.s
  2
  $ cg_test.py --no-cmov-conversion -o - ${TESTDIR}/cmov_conversion.ll | grep -cE '^[[:space:]]cmov'
  22

A converted group's results are block arguments of the block behind the
branch, the CMOVs gone:

  $ cg_test.py --stop-after=x86.cmov_conversion.x86_convert_cmovs -o - ${TESTDIR}/cmov_conversion.ll | sed -n '/^mi_function sift_pair/,/^}/p' | grep -E 'cmov|CMOV|JCC'
      JCC_1 %CC.LESS | v.10:%EFLAGS
      JCC_1 %CC.LESS | v.30:%EFLAGS
      > loop.cmov.true
      > loop.cmov.false
    loop.cmov.true {
      > loop.cmov.end v.31, v.29, v.25, v.28
    loop.cmov.false {
      > loop.cmov.end v.31, v.28, v.21, v.29
    loop.cmov.end(v.32:state, v.18:GR64, v.33:GR64, v.34:GR64) {
      JCC_1 %CC.LESS | v.35:%EFLAGS

The remaining loops must select the matching key and index on both edges;
maximum and larger_child keep their conditional moves. Include the complete
minimum-index chain so each comparison sees the preceding winning value.

  $ sed -n '/^sift_pair:/,/^\.Lfunc_end/p; /^maximum:/,/^\.Lfunc_end/p; /^larger_child:/,/^\.Lfunc_end/p; /^minimum_index:/,/^\.Lfunc_end/p' cmov.s
  sift_pair:
  \tleaq\t2(%rdx,%rdx), %rax (esc)
  \tcmpq\t%rsi, %rax (esc)
  \tmovl\t$0, %eax (esc)
  \tjl\t.LBB1_2 (esc)
  \taddq\t%rdx, %rax (esc)
  \tretq (esc)
  \t.p2align\t4 (esc)
  .LBB1_2:
  \tleaq\t(%rdx,%rdx), %rcx (esc)
  \tmovq\t8(%rdi,%rcx,8), %r8 (esc)
  \tmovq\t16(%rdi,%rcx,8), %r9 (esc)
  \tcmpq\t%r9, %r8 (esc)
  \tleaq\t1(%rcx), %r8 (esc)
  \tleaq\t2(%rcx), %r9 (esc)
  \tjl\t.LBB1_4 (esc)
  \tmovq\t%rdx, %rcx (esc)
  \tmovq\t%r8, %r10 (esc)
  \tmovq\t%r9, %r8 (esc)
  \tmovq\t%r10, %r9 (esc)
  .LBB1_4:
  \txorq\t%r8, %rcx (esc)
  \taddq\t%rcx, %rax (esc)
  \tmovq\t(%rdi,%r8,8), %r8 (esc)
  \tmovq\t(%rdi,%r9,8), %rcx (esc)
  \tmovq\t%rcx, (%rdi,%rdx,8) (esc)
  \tmovq\t%r8, (%rdi,%r9,8) (esc)
  \tleaq\t2(%r9,%r9), %rcx (esc)
  \tmovq\t%r9, %rdx (esc)
  \tcmpq\t%rsi, %rcx (esc)
  \tjl\t.LBB1_2 (esc)
  \taddq\t%r9, %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  maximum:
  \txorl\t%eax, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \t.p2align\t4 (esc)
  .LBB2_1:
  \tmovq\t(%rdi,%rcx,8), %rdx (esc)
  \tcmpq\t%rax, %rdx (esc)
  \tcmovgq\t%rdx, %rax (esc)
  \tincq\t%rcx (esc)
  \tcmpq\t%rsi, %rcx (esc)
  \tjb\t.LBB2_1 (esc)
  \tretq (esc)
  .Lfunc_end2:
  larger_child:
  \taddq\t%rsi, %rsi (esc)
  \tmovsd\t16(%rdi,%rsi,8), %xmm0 (esc)
  \tucomisd\t8(%rdi,%rsi,8), %xmm0 (esc)
  \tleaq\t1(%rsi), %rax (esc)
  \tleaq\t2(%rsi), %rsi (esc)
  \tcmovaq\t%rsi, %rax (esc)
  \tretq (esc)
  .Lfunc_end3:
  minimum_index:
  \tpushq\t%r15 (esc)
  \tpushq\t%r14 (esc)
  \tpushq\t%r12 (esc)
  \tpushq\t%rbx (esc)
  \tsubq\t$8, %rsp (esc)
  \tmovl\t$1, %eax (esc)
  \tmovl\t(%rdi), %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \tmovq\t%rdx, (%rsp) (esc)
  \tjmp\t.LBB4_2 (esc)
  \t.p2align\t4 (esc)
  .LBB4_1:
  \tmovq\t%rdx, (%rsp) (esc)
  .LBB4_2:
  \tmovl\t(%rdi,%rax,4), %edx (esc)
  \tcmpl\t%ecx, %edx (esc)
  \tmovl\t28(%rdi,%rax,4), %r8d (esc)
  \tmovl\t24(%rdi,%rax,4), %r9d (esc)
  \tmovl\t20(%rdi,%rax,4), %r10d (esc)
  \tmovl\t16(%rdi,%rax,4), %r11d (esc)
  \tmovl\t12(%rdi,%rax,4), %ebx (esc)
  \tmovl\t8(%rdi,%rax,4), %r14d (esc)
  \tmovl\t4(%rdi,%rax,4), %r15d (esc)
  \tjae\t.LBB4_4 (esc)
  \tmovq\t%rdx, %rcx (esc)
  \tmovq\t%rax, %rdx (esc)
  \tjmp\t.LBB4_5 (esc)
  \t.p2align\t4 (esc)
  .LBB4_4:
  \tmovq\t(%rsp), %rdx (esc)
  .LBB4_5:
  \tcmpl\t%ecx, %r15d (esc)
  \tleaq\t1(%rax), %r12 (esc)
  \tjae\t.LBB4_7 (esc)
  \tmovq\t%r15, %rcx (esc)
  \tmovq\t%r12, %rdx (esc)
  .LBB4_7:
  \tcmpl\t%ecx, %r14d (esc)
  \tleaq\t2(%rax), %r15 (esc)
  \tjae\t.LBB4_9 (esc)
  \tmovq\t%r14, %rcx (esc)
  \tmovq\t%r15, %rdx (esc)
  .LBB4_9:
  \tcmpl\t%ecx, %ebx (esc)
  \tleaq\t3(%rax), %r14 (esc)
  \tjae\t.LBB4_11 (esc)
  \tmovq\t%rbx, %rcx (esc)
  \tmovq\t%r14, %rdx (esc)
  .LBB4_11:
  \tcmpl\t%ecx, %r11d (esc)
  \tleaq\t4(%rax), %rbx (esc)
  \tjae\t.LBB4_13 (esc)
  \tmovq\t%r11, %rcx (esc)
  \tmovq\t%rbx, %rdx (esc)
  .LBB4_13:
  \tcmpl\t%ecx, %r10d (esc)
  \tleaq\t5(%rax), %r11 (esc)
  \tjae\t.LBB4_15 (esc)
  \tmovq\t%r10, %rcx (esc)
  \tmovq\t%r11, %rdx (esc)
  .LBB4_15:
  \tcmpl\t%ecx, %r9d (esc)
  \tleaq\t6(%rax), %r10 (esc)
  \tjae\t.LBB4_17 (esc)
  \tmovq\t%r9, %rcx (esc)
  \tmovq\t%r10, %rdx (esc)
  .LBB4_17:
  \tcmpl\t%ecx, %r8d (esc)
  \tleaq\t7(%rax), %r9 (esc)
  \tjae\t.LBB4_19 (esc)
  \tmovq\t%r9, %rdx (esc)
  \tmovq\t%r8, %rcx (esc)
  .LBB4_19:
  \taddq\t$8, %rax (esc)
  \tcmpq\t%rsi, %rax (esc)
  \tjb\t.LBB4_1 (esc)
  \tmovq\t%rdx, %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tpopq\t%rbx (esc)
  \tpopq\t%r12 (esc)
  \tpopq\t%r14 (esc)
  \tpopq\t%r15 (esc)
  \tretq (esc)
  .Lfunc_end4:
