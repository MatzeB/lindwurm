SHLD starts with the left operand; SHRD starts with the right operand.
Variable counts go in CL and are masked by the hardware, including zero;
rotates use one input while funnel shifts retain both inputs.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o funnel_shift.s ${TESTDIR}/isel_funnel_shift.ll
  $ sed -n '/^_.*:/,/^\.Lfunc_end/p' funnel_shift.s
  _fshl32:
  \tmovq\t%rdx, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshldl\t%cl, %esi, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  _fshl64_7:
  \tmovq\t%rdi, %rax (esc)
  \tshldq\t$7, %rsi, %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  _fshr32:
  \tmovq\t%rdx, %rcx (esc)
  \tmovq\t%rsi, %rax (esc)
  \tshrdl\t%cl, %edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  _fshr64_7:
  \tmovq\t%rsi, %rax (esc)
  \tshrdq\t$7, %rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end3:
  _rotl32:
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \troll\t%cl, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  _rotl64_7:
  \tmovq\t%rdi, %rax (esc)
  \trolq\t$7, %rax (esc)
  \tretq (esc)
  .Lfunc_end5:
  _rotr32:
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \trorl\t%cl, %eax (esc)
  \tretq (esc)
  .Lfunc_end6:
  _rotr64_7:
  \tmovq\t%rdi, %rax (esc)
  \trorq\t$7, %rax (esc)
  \tretq (esc)
  .Lfunc_end7:
  _rotl32_pattern:
  \tmovq\t%rsi, %rcx (esc)
  \tandl\t$31, %ecx (esc)
  \tmovq\t%rdi, %rax (esc)
  \troll\t%cl, %eax (esc)
  \tretq (esc)
  .Lfunc_end8:
  _fshl32_pattern:
  \tmovq\t%rdi, %rax (esc)
  \tshldl\t$7, %esi, %eax (esc)
  \tretq (esc)
  .Lfunc_end9:
