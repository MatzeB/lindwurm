  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/read_modify_write.ll
  .text
  .globl\tinc_global (esc)
  .p2align\t4, 0x90 (esc)
  .type\tinc_global,@function (esc)
  inc_global:
  \tmovq\tg@GOTPCREL(%rip), %rax (esc)
  \taddl\t$1, (%rax) (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tinc_global, .Lfunc_end0-inc_global (esc)
  .text
  .globl\tor_field (esc)
  .p2align\t4, 0x90 (esc)
  .type\tor_field,@function (esc)
  or_field:
  \torl\t$4, 24(%rdi) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tor_field, .Lfunc_end1-or_field (esc)
  .text
  .globl\tsub_reg (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsub_reg,@function (esc)
  sub_reg:
  \tsubq\t%rsi, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tsub_reg, .Lfunc_end2-sub_reg (esc)
  .text
  .globl\treversed_sub (esc)
  .p2align\t4, 0x90 (esc)
  .type\treversed_sub,@function (esc)
  reversed_sub:
  \tsubq\t(%rdi), %rsi (esc)
  \tmovq\t%rsi, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\treversed_sub, .Lfunc_end3-reversed_sub (esc)
  .text
  .globl\tand_byte (esc)
  .p2align\t4, 0x90 (esc)
  .type\tand_byte,@function (esc)
  and_byte:
  \tandb\t%sil, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tand_byte, .Lfunc_end4-and_byte (esc)
  .text
  .globl\txor_word (esc)
  .p2align\t4, 0x90 (esc)
  .type\txor_word,@function (esc)
  xor_word:
  \txorw\t$65535, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\txor_word, .Lfunc_end5-xor_word (esc)
  .text
  .globl\tvalue_used (esc)
  .p2align\t4, 0x90 (esc)
  .type\tvalue_used,@function (esc)
  value_used:
  \tmovl\t(%rdi), %eax (esc)
  \taddl\t$5, %eax (esc)
  \tmovl\t%eax, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\tvalue_used, .Lfunc_end6-value_used (esc)
  .text
  .globl\tcall_between (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcall_between,@function (esc)
  call_between:
  \tsubq\t$24, %rsp (esc)
  \tmovl\t(%rdi), %eax (esc)
  \tmovq\t%rbx, (%rsp) (esc)
  \tleal\t5(%rax), %ebx (esc)
  \tmovq\t%rdi, 8(%rsp) (esc)
  \tcallq\tf@PLT (esc)
  \tmovq\t8(%rsp), %rax (esc)
  \tmovl\t%ebx, (%rax) (esc)
  \tmovq\t(%rsp), %rbx (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end7:
  .size\tcall_between, .Lfunc_end7-call_between (esc)
  .text
  .globl\tother_address (esc)
  .p2align\t4, 0x90 (esc)
  .type\tother_address,@function (esc)
  other_address:
  \tmovl\t(%rdi), %edi (esc)
  \taddl\t$5, %edi (esc)
  \tmovl\t%edi, (%rsi) (esc)
  \tretq (esc)
  .Lfunc_end8:
  .size\tother_address, .Lfunc_end8-other_address (esc)
  .text
  .globl\tvolatile_store (esc)
  .p2align\t4, 0x90 (esc)
  .type\tvolatile_store,@function (esc)
  volatile_store:
  \tmovl\t(%rdi), %eax (esc)
  \taddl\t$5, %eax (esc)
  \tmovl\t%eax, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end9:
  .size\tvolatile_store, .Lfunc_end9-volatile_store (esc)
  .text
  .globl\tconstant_address (esc)
  .p2align\t4, 0x90 (esc)
  .type\tconstant_address,@function (esc)
  constant_address:
  \tmovq\tarray@GOTPCREL(%rip), %rax (esc)
  \taddl\t$1, 12(%rax) (esc)
  \tretq (esc)
  .Lfunc_end10:
  .size\tconstant_address, .Lfunc_end10-constant_address (esc)
  .bss
  .p2align\t2 (esc)
  .globl\tg (esc)
  .type\tg,@object (esc)
  g:
  \t.zero\t4 (esc)
  .size\tg, 4 (esc)
  .bss
  .p2align\t3 (esc)
  .globl\tq (esc)
  .type\tq,@object (esc)
  q:
  \t.zero\t8 (esc)
  .size\tq, 8 (esc)
  .bss
  .p2align\t2 (esc)
  .globl\tarray (esc)
  .type\tarray,@object (esc)
  array:
  \t.zero\t32 (esc)
  .size\tarray, 32 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
