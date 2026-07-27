  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_gep.ll
  .text
  .globl\t_gep_7 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_gep_7,@function (esc)
  _gep_7:
  .LBB0_0:
  \tleaq\t28(%rdi), %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\t_gep_7, .Lfunc_end0-_gep_7 (esc)
  .text
  .globl\t_gep_a (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_gep_a,@function (esc)
  _gep_a:
  .LBB1_0:
  \tleaq\t(%rdi,%rsi,4), %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\t_gep_a, .Lfunc_end1-_gep_a (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
