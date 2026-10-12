  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_globals.ll
  .text
  .globl\t_get_self (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_get_self,@function (esc)
  _get_self:
  \tmovq\t_get_self@GOTPCREL(%rip), %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\t_get_self, .Lfunc_end0-_get_self (esc)
  .text
  .globl\t_get_ptr (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_get_ptr,@function (esc)
  _get_ptr:
  \tmovq\t_g_var@GOTPCREL(%rip), %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\t_get_ptr, .Lfunc_end1-_get_ptr (esc)
  .text
  .globl\t_get_a (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_get_a,@function (esc)
  _get_a:
  \tmovq\t_g_array@GOTPCREL(%rip), %rax (esc)
  \tmovq\t(%rax,%rdi,2), %rax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\t_get_a, .Lfunc_end2-_get_a (esc)
  .text
  .globl\t_get_local_ptr (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_get_local_ptr,@function (esc)
  _get_local_ptr:
  \tleaq\t_g_local(%rip), %rax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\t_get_local_ptr, .Lfunc_end3-_get_local_ptr (esc)
  .text
  .globl\t_get_local (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_get_local,@function (esc)
  _get_local:
  \tleaq\t_g_local(%rip), %rax (esc)
  \tmovl\t(%rax,%rdi,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\t_get_local, .Lfunc_end4-_get_local (esc)
  .data
  .p2align\t2 (esc)
  .globl\t_g_var (esc)
  .type\t_g_var,@object (esc)
  _g_var:
  \t.long\t42 (esc)
  .size\t_g_var, 4 (esc)
  .data
  .p2align\t2 (esc)
  .globl\t_g_local (esc)
  .type\t_g_local,@object (esc)
  _g_local:
  \t.long\t43 (esc)
  .size\t_g_local, 4 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
