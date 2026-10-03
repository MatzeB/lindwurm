  $ PATH=${TESTDIR}/..:$PATH

Masked loads and stores become ordinary accesses, a branch around each lane
where the mask is not constant.

  $ cg_test.py -o masked.s ${TESTDIR}/masked_memory.ll
  $ cat masked.s
  .text
  .globl\tload_first_v8i32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tload_first_v8i32,@function (esc)
  load_first_v8i32:
  \tpushq\t%rbx (esc)
  \tsubq\t$16, %rsp (esc)
  \tmovq\t$-1, %rax (esc)
  \ttestl\t%esi, %esi (esc)
  \tja\t.LBB0_10 (esc)
  .LBB0_1:
  \tmovq\t$-2, %rcx (esc)
  \tcmpl\t$1, %esi (esc)
  \tja\t.LBB0_11 (esc)
  .LBB0_2:
  \tmovq\t$-3, %r8 (esc)
  \tcmpl\t$2, %esi (esc)
  \tja\t.LBB0_12 (esc)
  .LBB0_3:
  \tmovq\t$-4, %r9 (esc)
  \tcmpl\t$3, %esi (esc)
  \tja\t.LBB0_13 (esc)
  .LBB0_4:
  \tmovq\t$-5, %r10 (esc)
  \tcmpl\t$4, %esi (esc)
  \tja\t.LBB0_14 (esc)
  .LBB0_5:
  \tmovq\t$-6, %r11 (esc)
  \tcmpl\t$5, %esi (esc)
  \tja\t.LBB0_15 (esc)
  .LBB0_6:
  \tcmpl\t$6, %esi (esc)
  \tja\t.LBB0_16 (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t$-7, %rdi (esc)
  .LBB0_8:
  \tcmpl\t$7, %esi (esc)
  \tmovq\t$-8, %rsi (esc)
  \tja\t.LBB0_17 (esc)
  .LBB0_9:
  \tmovl\t%eax, (%rdx) (esc)
  \tmovl\t%ecx, 4(%rdx) (esc)
  \tmovl\t%r8d, 8(%rdx) (esc)
  \tmovl\t%r9d, 12(%rdx) (esc)
  \tmovl\t%r10d, 16(%rdx) (esc)
  \tmovl\t%r11d, 20(%rdx) (esc)
  \tmovl\t%edi, 24(%rdx) (esc)
  \tmovl\t%esi, 28(%rdx) (esc)
  \taddq\t$16, %rsp (esc)
  \tpopq\t%rbx (esc)
  \tretq (esc)
  .LBB0_10:
  \tmovl\t(%rdi), %eax (esc)
  \tjmp\t.LBB0_1 (esc)
  .LBB0_11:
  \tmovl\t4(%rdi), %ecx (esc)
  \tjmp\t.LBB0_2 (esc)
  .LBB0_12:
  \tmovl\t8(%rdi), %r8d (esc)
  \tjmp\t.LBB0_3 (esc)
  .LBB0_13:
  \tmovl\t12(%rdi), %r9d (esc)
  \tjmp\t.LBB0_4 (esc)
  .LBB0_14:
  \tmovl\t16(%rdi), %r10d (esc)
  \tjmp\t.LBB0_5 (esc)
  .LBB0_15:
  \tmovl\t20(%rdi), %r11d (esc)
  \tjmp\t.LBB0_6 (esc)
  .LBB0_16:
  \tmovl\t24(%rdi), %ebx (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t%rbx, %rdi (esc)
  \tjmp\t.LBB0_8 (esc)
  .LBB0_17:
  \tmovq\t(%rsp), %rsi (esc)
  \tmovl\t28(%rsi), %esi (esc)
  \tjmp\t.LBB0_9 (esc)
  .Lfunc_end0:
  .size\tload_first_v8i32, .Lfunc_end0-load_first_v8i32 (esc)
  .text
  .globl\tstore_first_v8i32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tstore_first_v8i32,@function (esc)
  store_first_v8i32:
  \tsubq\t$8, %rsp (esc)
  \ttestl\t%esi, %esi (esc)
  \tmovl\t28(%rdx), %eax (esc)
  \tmovl\t24(%rdx), %ecx (esc)
  \tmovl\t20(%rdx), %r8d (esc)
  \tmovl\t16(%rdx), %r9d (esc)
  \tmovl\t12(%rdx), %r10d (esc)
  \tmovl\t8(%rdx), %r11d (esc)
  \tmovq\t%rax, (%rsp) (esc)
  \tmovl\t4(%rdx), %eax (esc)
  \tmovl\t(%rdx), %edx (esc)
  \tja\t.LBB1_9 (esc)
  .LBB1_1:
  \tcmpl\t$1, %esi (esc)
  \tja\t.LBB1_10 (esc)
  .LBB1_2:
  \tcmpl\t$2, %esi (esc)
  \tja\t.LBB1_11 (esc)
  .LBB1_3:
  \tcmpl\t$3, %esi (esc)
  \tja\t.LBB1_12 (esc)
  .LBB1_4:
  \tcmpl\t$4, %esi (esc)
  \tja\t.LBB1_13 (esc)
  .LBB1_5:
  \tcmpl\t$5, %esi (esc)
  \tja\t.LBB1_14 (esc)
  .LBB1_6:
  \tcmpl\t$6, %esi (esc)
  \tja\t.LBB1_15 (esc)
  .LBB1_7:
  \tcmpl\t$7, %esi (esc)
  \tja\t.LBB1_16 (esc)
  .LBB1_8:
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .LBB1_9:
  \tmovl\t%edx, (%rdi) (esc)
  \tjmp\t.LBB1_1 (esc)
  .LBB1_10:
  \tmovl\t%eax, 4(%rdi) (esc)
  \tjmp\t.LBB1_2 (esc)
  .LBB1_11:
  \tmovl\t%r11d, 8(%rdi) (esc)
  \tjmp\t.LBB1_3 (esc)
  .LBB1_12:
  \tmovl\t%r10d, 12(%rdi) (esc)
  \tjmp\t.LBB1_4 (esc)
  .LBB1_13:
  \tmovl\t%r9d, 16(%rdi) (esc)
  \tjmp\t.LBB1_5 (esc)
  .LBB1_14:
  \tmovl\t%r8d, 20(%rdi) (esc)
  \tjmp\t.LBB1_6 (esc)
  .LBB1_15:
  \tmovl\t%ecx, 24(%rdi) (esc)
  \tjmp\t.LBB1_7 (esc)
  .LBB1_16:
  \tmovq\t(%rsp), %rax (esc)
  \tmovl\t%eax, 28(%rdi) (esc)
  \tjmp\t.LBB1_8 (esc)
  .Lfunc_end1:
  .size\tstore_first_v8i32, .Lfunc_end1-store_first_v8i32 (esc)
  .text
  .globl\tload_positive_v4f64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tload_positive_v4f64,@function (esc)
  load_positive_v4f64:
  \tmovsd\t(%rsi), %xmm0 (esc)
  \txorps\t%xmm1, %xmm1 (esc)
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tmovsd\t24(%rsi), %xmm0 (esc)
  \tmovsd\t16(%rsi), %xmm2 (esc)
  \tmovsd\t8(%rsi), %xmm3 (esc)
  \tmovaps\t%xmm1, %xmm4 (esc)
  \tja\t.LBB2_5 (esc)
  .LBB2_1:
  \tucomisd\t%xmm1, %xmm3 (esc)
  \tmovaps\t%xmm1, %xmm3 (esc)
  \tja\t.LBB2_6 (esc)
  .LBB2_2:
  \tucomisd\t%xmm1, %xmm2 (esc)
  \tmovaps\t%xmm1, %xmm2 (esc)
  \tja\t.LBB2_7 (esc)
  .LBB2_3:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tmovaps\t%xmm1, %xmm0 (esc)
  \tja\t.LBB2_8 (esc)
  .LBB2_4:
  \tmovsd\t%xmm4, (%rdx) (esc)
  \tmovsd\t%xmm3, 8(%rdx) (esc)
  \tmovsd\t%xmm2, 16(%rdx) (esc)
  \tmovsd\t%xmm0, 24(%rdx) (esc)
  \tretq (esc)
  .LBB2_5:
  \tmovsd\t(%rdi), %xmm4 (esc)
  \tjmp\t.LBB2_1 (esc)
  .LBB2_6:
  \tmovsd\t8(%rdi), %xmm3 (esc)
  \tjmp\t.LBB2_2 (esc)
  .LBB2_7:
  \tmovsd\t16(%rdi), %xmm2 (esc)
  \tjmp\t.LBB2_3 (esc)
  .LBB2_8:
  \tmovsd\t24(%rdi), %xmm0 (esc)
  \tjmp\t.LBB2_4 (esc)
  .Lfunc_end2:
  .size\tload_positive_v4f64, .Lfunc_end2-load_positive_v4f64 (esc)
  .text
  .globl\tstore_inner_v8i32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tstore_inner_v8i32,@function (esc)
  store_inner_v8i32:
  \tmovabsq\t$4294967297, %rax (esc)
  \tmovq\t%rax, 4(%rdi) (esc)
  \tmovq\t%rax, 12(%rdi) (esc)
  \tmovq\t%rax, 20(%rdi) (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tstore_inner_v8i32, .Lfunc_end3-store_inner_v8i32 (esc)
  .text
  .globl\tload_all_v4i32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tload_all_v4i32,@function (esc)
  load_all_v4i32:
  \tmovups\t(%rdi), %xmm0 (esc)
  \tmovups\t%xmm0, (%rsi) (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tload_all_v4i32, .Lfunc_end4-load_all_v4i32 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

masked_memory_check.ll runs them, also right in front of an inaccessible
page, where touching a lane the mask turns off would fault.

  $ cg_test.py -o check.s ${TESTDIR}/masked_memory_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o masked masked.s check.s && ./masked
  > fi
