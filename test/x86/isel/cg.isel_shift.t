  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_shift.ll
  .text
  .globl\t_shl_7 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_shl_7,@function (esc)
  _shl_7:
  \tmovq\t%rdi, %rax (esc)
  \tshll\t$7, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\t_shl_7, .Lfunc_end0-_shl_7 (esc)
  .text
  .globl\t_shl (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_shl,@function (esc)
  _shl:
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshll\t%cl, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\t_shl, .Lfunc_end1-_shl (esc)
  .text
  .globl\t_ashr_7 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_ashr_7,@function (esc)
  _ashr_7:
  \tmovq\t%rdi, %rax (esc)
  \tsarl\t$7, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\t_ashr_7, .Lfunc_end2-_ashr_7 (esc)
  .text
  .globl\t_ashr (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_ashr,@function (esc)
  _ashr:
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsarl\t%cl, %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\t_ashr, .Lfunc_end3-_ashr (esc)
  .text
  .globl\t_lshr_7 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_lshr_7,@function (esc)
  _lshr_7:
  \tmovq\t%rdi, %rax (esc)
  \tshrl\t$7, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\t_lshr_7, .Lfunc_end4-_lshr_7 (esc)
  .text
  .globl\t_lshr (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_lshr,@function (esc)
  _lshr:
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshrl\t%cl, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\t_lshr, .Lfunc_end5-_lshr (esc)
  .text
  .globl\t_shl64_7 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_shl64_7,@function (esc)
  _shl64_7:
  \tmovq\t%rdi, %rax (esc)
  \tshlq\t$7, %rax (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\t_shl64_7, .Lfunc_end6-_shl64_7 (esc)
  .text
  .globl\t_shl64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_shl64,@function (esc)
  _shl64:
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshlq\t%cl, %rax (esc)
  \tretq (esc)
  .Lfunc_end7:
  .size\t_shl64, .Lfunc_end7-_shl64 (esc)
  .text
  .globl\t_ashr64_7 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_ashr64_7,@function (esc)
  _ashr64_7:
  \tmovq\t%rdi, %rax (esc)
  \tsarq\t$7, %rax (esc)
  \tretq (esc)
  .Lfunc_end8:
  .size\t_ashr64_7, .Lfunc_end8-_ashr64_7 (esc)
  .text
  .globl\t_ashr64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_ashr64,@function (esc)
  _ashr64:
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsarq\t%cl, %rax (esc)
  \tretq (esc)
  .Lfunc_end9:
  .size\t_ashr64, .Lfunc_end9-_ashr64 (esc)
  .text
  .globl\t_lshr64_7 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_lshr64_7,@function (esc)
  _lshr64_7:
  \tmovq\t%rdi, %rax (esc)
  \tshrq\t$7, %rax (esc)
  \tretq (esc)
  .Lfunc_end10:
  .size\t_lshr64_7, .Lfunc_end10-_lshr64_7 (esc)
  .text
  .globl\t_lshr64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_lshr64,@function (esc)
  _lshr64:
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshrq\t%cl, %rax (esc)
  \tretq (esc)
  .Lfunc_end11:
  .size\t_lshr64, .Lfunc_end11-_lshr64 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

The ELF block labels are unique across functions, so the complete output
assembles without duplicate symbols:

  $ if [ "$(uname -s)" = Linux ] && command -v cc > /dev/null; then
  >   cg_test.py -o isel_shift.s ${TESTDIR}/isel_shift.ll &&
  >   cc -c -o isel_shift.o isel_shift.s 2> /dev/null
  > fi
