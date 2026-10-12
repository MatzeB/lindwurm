  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_address.ll
  .text
  .globl\t_l1 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l1,@function (esc)
  _l1:
  \tmovl\t(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\t_l1, .Lfunc_end0-_l1 (esc)
  .text
  .globl\t_l2 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l2,@function (esc)
  _l2:
  \tmovl\t(%rdi,%rsi,8), %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\t_l2, .Lfunc_end1-_l2 (esc)
  .text
  .globl\t_l3 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l3,@function (esc)
  _l3:
  \tmovl\t(%rdi,%rsi,8), %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\t_l3, .Lfunc_end2-_l3 (esc)
  .text
  .globl\t_l4 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l4,@function (esc)
  _l4:
  \tmovl\tg(%rip), %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\t_l4, .Lfunc_end3-_l4 (esc)
  .text
  .globl\t_l10 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l10,@function (esc)
  _l10:
  \tmovl\tarr+28(%rip), %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\t_l10, .Lfunc_end4-_l10 (esc)
  .text
  .globl\t_l11 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l11,@function (esc)
  _l11:
  \tleaq\tarr(%rip), %rax (esc)
  \tmovl\t(%rax,%rdi,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\t_l11, .Lfunc_end5-_l11 (esc)
  .text
  .globl\t_l20 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l20,@function (esc)
  _l20:
  \tmovl\t12345, %eax (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\t_l20, .Lfunc_end6-_l20 (esc)
  .text
  .globl\t_l21 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l21,@function (esc)
  _l21:
  \tmovl\t12345(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end7:
  .size\t_l21, .Lfunc_end7-_l21 (esc)
  .text
  .globl\t_l22 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l22,@function (esc)
  _l22:
  \tmovl\t12345(,%rdi,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end8:
  .size\t_l22, .Lfunc_end8-_l22 (esc)
  .text
  .globl\t_l23 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l23,@function (esc)
  _l23:
  \tmovl\t12345(%rdi,%rsi,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end9:
  .size\t_l23, .Lfunc_end9-_l23 (esc)
  .data
  .p2align\t2 (esc)
  .type\tg,@object (esc)
  g:
  \t.long\t42 (esc)
  .size\tg, 4 (esc)
  .bss
  .p2align\t2 (esc)
  .type\tarr,@object (esc)
  arr:
  \t.zero\t40 (esc)
  .size\tarr, 40 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

Reassociated 32-bit arithmetic must wrap at 32 bits; the corresponding 64-bit
forms retain all pointer bits. Check the displacement and scale for each
placement of the constant in the expression.

  $ cg_test.py -o addresses.s ${TESTDIR}/address_modes.ll
  $ sed -n '/^lea32_.*:/,/^\.Lfunc_end/p; /^lea64_.*:/,/^\.Lfunc_end/p' addresses.s
  lea32_left:
  \tleal\t7(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  lea32_right:
  \tleal\t7(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  lea32_outer:
  \tleal\t7(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  lea32_scaled:
  \tleal\t(%rsi,%rdi,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  lea32_scaled_offset:
  \tleal\t12(%rdi,%rsi,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  lea32_negative:
  \tleal\t-7(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  lea64_left:
  \tleaq\t7(%rdi,%rsi), %rax (esc)
  \tretq (esc)
  .Lfunc_end6:
  lea64_right:
  \tleaq\t7(%rdi,%rsi), %rax (esc)
  \tretq (esc)
  .Lfunc_end7:
  lea64_outer:
  \tleaq\t7(%rdi,%rsi), %rax (esc)
  \tretq (esc)
  .Lfunc_end8:
  lea64_scaled:
  \tleaq\t(%rsi,%rdi,4), %rax (esc)
  \tretq (esc)
  .Lfunc_end9:
  lea64_scaled_offset:
  \tleaq\t12(%rdi,%rsi,4), %rax (esc)
  \tretq (esc)
  .Lfunc_end10:
  lea64_negative:
  \tleaq\t-7(%rdi,%rsi), %rax (esc)
  \tretq (esc)
  .Lfunc_end11:

Memory operands use the same arithmetic, including the scaled store's source
in EDX and its 12-byte displacement.

  $ sed -n '/^load_.*:/,/^\.Lfunc_end/p; /^store_scaled_offset:/,/^\.Lfunc_end/p' addresses.s
  load_left:
  \tmovl\t7(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end12:
  load_right:
  \tmovl\t7(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end13:
  load_outer:
  \tmovl\t7(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end14:
  load_scaled:
  \tmovl\t(%rsi,%rdi,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end15:
  load_scaled_offset:
  \tmovl\t12(%rdi,%rsi,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end16:
  load_negative:
  \tmovl\t-7(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end17:
  store_scaled_offset:
  \tmovl\t%edx, 12(%rdi,%rsi,4) (esc)
  \tretq (esc)
  .Lfunc_end18:

Signed displacements cover -2^31 through 2^31-1. Positive 2^31 must instead
be zero-extended into a register before the 64-bit add. Nested GEPs retain
both variable indices; two scales and three terms need separate arithmetic.

  $ sed -n '/^gep_.*:/,/^\.Lfunc_end/p; /^lea_min:/,/^\.Lfunc_end/p; /^lea_max:/,/^\.Lfunc_end/p; /^lea_too_large:/,/^\.Lfunc_end/p; /^three_terms:/,/^\.Lfunc_end/p; /^two_scales:/,/^\.Lfunc_end/p; /^nested_gep:/,/^\.Lfunc_end/p' addresses.s
  gep_negative:
  \tleaq\t-4(%rdi), %rax (esc)
  \tretq (esc)
  .Lfunc_end19:
  gep_large:
  \tmovl\t$2147483648, %eax (esc)
  \taddq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end20:
  lea_min:
  \tleaq\t-2147483648(%rdi,%rsi), %rax (esc)
  \tretq (esc)
  .Lfunc_end21:
  lea_max:
  \tleaq\t2147483647(%rdi,%rsi), %rax (esc)
  \tretq (esc)
  .Lfunc_end22:
  lea_too_large:
  \tmovl\t$2147483648, %eax (esc)
  \taddq\t%rax, %rdi (esc)
  \tleaq\t(%rdi,%rsi), %rax (esc)
  \tretq (esc)
  .Lfunc_end23:
  three_terms:
  \taddq\t%rsi, %rdi (esc)
  \tleaq\t(%rdi,%rdx), %rax (esc)
  \tretq (esc)
  .Lfunc_end24:
  two_scales:
  \tshlq\t$3, %rsi (esc)
  \tleaq\t(%rsi,%rdi,4), %rax (esc)
  \tretq (esc)
  .Lfunc_end25:
  nested_gep:
  \taddq\t%rsi, %rdi (esc)
  \tmovl\t(%rdi,%rdx,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end26:

Shared arithmetic must still reach its other uses. In shared_flags the zero
branch adds the subtraction's result, while the other branch returns b.
For narrow_address(UINT32_MAX), ADDL wraps the index to 6 before the load;
folding +7 into the 64-bit memory operand would address 4 GiB too far away.
The pointer truncation likewise clears the high 32 bits.

  $ sed -n '/^shared_.*:/,/^\.Lfunc_end/p; /^narrow_.*:/,/^\.Lfunc_end/p' addresses.s
  shared_add:
  \tleaq\t7(%rdi,%rsi), %rax (esc)
  \taddq\t$7, %rdi (esc)
  \tsubq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end27:
  shared_gep_index:
  \tmovq\t7(%rdi,%rsi), %rax (esc)
  \taddq\t$7, %rsi (esc)
  \tsubq\t%rsi, %rax (esc)
  \tretq (esc)
  .Lfunc_end28:
  shared_flags:
  \tsubq\t$7, %rdi (esc)
  \tje\t.LBB29_2 (esc)
  \tmovq\t%rsi, %rax (esc)
  \tretq (esc)
  .LBB29_2:
  \taddq\t%rdi, %rsi (esc)
  \tmovq\t%rsi, %rax (esc)
  \tretq (esc)
  .Lfunc_end29:
  narrow_address:
  \taddl\t$7, %esi (esc)
  \tmovl\t(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end30:
  narrow_pointer:
  \tmovl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end31:
