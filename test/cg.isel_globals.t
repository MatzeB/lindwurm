  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_globals.ll
  .text
  .globl\t_get_self (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_get_self,@function (esc)
  _get_self:
  .LBB0_0:
  \tleaq\t_get_self(%rip), %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\t_get_self, .Lfunc_end0-_get_self (esc)
  .text
  .globl\t_get_ptr (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_get_ptr,@function (esc)
  _get_ptr:
  .LBB1_0:
  \tleaq\t_g_var(%rip), %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\t_get_ptr, .Lfunc_end1-_get_ptr (esc)
  .text
  .globl\t_get_a (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_get_a,@function (esc)
  _get_a:
  .LBB2_0:
  \tmovq\t_g_array(%rip,%rdi,2), %rax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\t_get_a, .Lfunc_end2-_get_a (esc)
  .data
  .globl\t_g_var (esc)
  .type\t_g_var,@object (esc)
  _g_var:
  \t.long\t42 (esc)
  .size\t_g_var, 4 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
