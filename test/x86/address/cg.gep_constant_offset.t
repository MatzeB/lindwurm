  $ PATH=${TESTDIR}/../../..:$PATH

A constant added to a GEP index ends up in the address displacement.

  $ cg_test.py -o gep.s ${TESTDIR}/gep_constant_offset.ll
  $ cat gep.s
  .text
  .globl\tupper_left (esc)
  .p2align\t4, 0x90 (esc)
  .type\tupper_left,@function (esc)
  upper_left:
  \tmovslq\t8(%rdi), %rax (esc)
  \tleaq\t(%rax,%rax,4), %rax (esc)
  \tshlq\t$6, %rax (esc)
  \taddq\t%rax, %rsi (esc)
  \tmovslq\t12(%rdi), %rdi (esc)
  \tmovq\t-328(%rsi,%rdi,8), %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tupper_left, .Lfunc_end0-upper_left (esc)
  .text
  .globl\tnarrow_index (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnarrow_index,@function (esc)
  narrow_index:
  \tmovslq\t%esi, %rsi (esc)
  \tmovl\t12(%rdi,%rsi,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tnarrow_index, .Lfunc_end1-narrow_index (esc)
  .text
  .globl\twide_index (esc)
  .p2align\t4, 0x90 (esc)
  .type\twide_index,@function (esc)
  wide_index:
  \tmovq\t40(%rdi,%rsi,8), %rax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\twide_index, .Lfunc_end2-wide_index (esc)
  .text
  .globl\twrapping_index (esc)
  .p2align\t4, 0x90 (esc)
  .type\twrapping_index,@function (esc)
  wrapping_index:
  \tdecl\t%esi (esc)
  \tmovslq\t%esi, %rsi (esc)
  \tmovl\t(%rdi,%rsi,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\twrapping_index, .Lfunc_end3-wrapping_index (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

gep_constant_offset_check.ll runs them.

  $ cg_test.py -o check.s ${TESTDIR}/gep_constant_offset_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o gep gep.s check.s && ./gep
  > fi
