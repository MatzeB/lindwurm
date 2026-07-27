  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_shift.ll
  .text
  .globl\t_shl_7 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_shl_7,@function (esc)
  _shl_7:
  .LBB0_0:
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
  .LBB1_0:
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
  .LBB2_0:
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
  .LBB3_0:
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
  .LBB4_0:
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
  .LBB5_0:
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshrl\t%cl, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\t_lshr, .Lfunc_end5-_lshr (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

The ELF block labels are unique across functions, so the complete output
assembles without duplicate symbols:

  $ if [ "$(uname -s)" = Linux ] && command -v cc > /dev/null; then
  >   cg_test.py -o isel_shift.s ${TESTDIR}/isel_shift.ll &&
  >   cc -c -o isel_shift.o isel_shift.s 2> /dev/null
  > fi
