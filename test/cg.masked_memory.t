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
  \tpushq\t%r15 (esc)
  \tsubq\t$16, %rsp (esc)
  \tmovq\t$-1, %rax (esc)
  \ttestl\t%esi, %esi (esc)
  \tjbe\t.LBB0_2 (esc)
  \tmovl\t(%rdi), %eax (esc)
  .LBB0_2:
  \tmovq\t$-2, %rcx (esc)
  \tcmpl\t$1, %esi (esc)
  \tjbe\t.LBB0_4 (esc)
  \tmovl\t4(%rdi), %ecx (esc)
  .LBB0_4:
  \tmovq\t$-3, %r8 (esc)
  \tcmpl\t$2, %esi (esc)
  \tjbe\t.LBB0_6 (esc)
  \tmovl\t8(%rdi), %r8d (esc)
  .LBB0_6:
  \tmovq\t$-4, %r9 (esc)
  \tcmpl\t$3, %esi (esc)
  \tjbe\t.LBB0_8 (esc)
  \tmovl\t12(%rdi), %r9d (esc)
  .LBB0_8:
  \tmovq\t$-5, %r10 (esc)
  \tcmpl\t$4, %esi (esc)
  \tjbe\t.LBB0_10 (esc)
  \tmovl\t16(%rdi), %r10d (esc)
  .LBB0_10:
  \tmovq\t$-6, %r11 (esc)
  \tcmpl\t$5, %esi (esc)
  \tjbe\t.LBB0_12 (esc)
  \tmovl\t20(%rdi), %r11d (esc)
  .LBB0_12:
  \tcmpl\t$6, %esi (esc)
  \tjbe\t.LBB0_14 (esc)
  \tmovq\t%rbx, (%rsp) (esc)
  \tmovl\t24(%rdi), %ebx (esc)
  \tmovq\t%r14, %r15 (esc)
  \tmovq\t(%rsp), %r14 (esc)
  \tjmp\t.LBB0_15 (esc)
  .LBB0_14:
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t%r14, %r15 (esc)
  \tmovq\t%rbx, %r14 (esc)
  \tmovq\t$-7, %rbx (esc)
  \tmovq\t(%rsp), %rdi (esc)
  .LBB0_15:
  \tcmpl\t$7, %esi (esc)
  \tmovq\t$-8, %rsi (esc)
  \tjbe\t.LBB0_17 (esc)
  \tmovl\t28(%rdi), %edi (esc)
  \tmovq\t%rdi, %rsi (esc)
  .LBB0_17:
  \tmovl\t%eax, (%rdx) (esc)
  \tmovl\t%ecx, 4(%rdx) (esc)
  \tmovl\t%r8d, 8(%rdx) (esc)
  \tmovl\t%r9d, 12(%rdx) (esc)
  \tmovl\t%r10d, 16(%rdx) (esc)
  \tmovl\t%r11d, 20(%rdx) (esc)
  \tmovl\t%ebx, 24(%rdx) (esc)
  \tmovl\t%esi, 28(%rdx) (esc)
  \tmovq\t%r14, %rbx (esc)
  \tmovq\t%r15, %r14 (esc)
  \taddq\t$16, %rsp (esc)
  \tpopq\t%r15 (esc)
  \tretq (esc)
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
  \tmovq\t%rax, (%rsp) (esc)
  \tmovl\t24(%rdx), %ecx (esc)
  \tmovl\t20(%rdx), %r8d (esc)
  \tmovl\t16(%rdx), %r9d (esc)
  \tmovl\t12(%rdx), %r10d (esc)
  \tmovl\t8(%rdx), %r11d (esc)
  \tmovl\t4(%rdx), %eax (esc)
  \tmovl\t(%rdx), %edx (esc)
  \tjbe\t.LBB1_2 (esc)
  \tmovl\t%edx, (%rdi) (esc)
  .LBB1_2:
  \tcmpl\t$1, %esi (esc)
  \tjbe\t.LBB1_4 (esc)
  \tmovl\t%eax, 4(%rdi) (esc)
  .LBB1_4:
  \tcmpl\t$2, %esi (esc)
  \tjbe\t.LBB1_6 (esc)
  \tmovl\t%r11d, 8(%rdi) (esc)
  .LBB1_6:
  \tcmpl\t$3, %esi (esc)
  \tjbe\t.LBB1_8 (esc)
  \tmovl\t%r10d, 12(%rdi) (esc)
  .LBB1_8:
  \tcmpl\t$4, %esi (esc)
  \tjbe\t.LBB1_10 (esc)
  \tmovl\t%r9d, 16(%rdi) (esc)
  .LBB1_10:
  \tcmpl\t$5, %esi (esc)
  \tjbe\t.LBB1_12 (esc)
  \tmovl\t%r8d, 20(%rdi) (esc)
  .LBB1_12:
  \tcmpl\t$6, %esi (esc)
  \tjbe\t.LBB1_14 (esc)
  \tmovl\t%ecx, 24(%rdi) (esc)
  .LBB1_14:
  \tcmpl\t$7, %esi (esc)
  \tjbe\t.LBB1_16 (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tmovl\t%eax, 28(%rdi) (esc)
  .LBB1_16:
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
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
  \txorps\t%xmm4, %xmm4 (esc)
  \tjbe\t.LBB2_2 (esc)
  \tmovsd\t(%rdi), %xmm4 (esc)
  .LBB2_2:
  \tucomisd\t%xmm1, %xmm3 (esc)
  \txorps\t%xmm3, %xmm3 (esc)
  \tjbe\t.LBB2_4 (esc)
  \tmovsd\t8(%rdi), %xmm3 (esc)
  .LBB2_4:
  \tucomisd\t%xmm1, %xmm2 (esc)
  \txorps\t%xmm2, %xmm2 (esc)
  \tjbe\t.LBB2_6 (esc)
  \tmovsd\t16(%rdi), %xmm2 (esc)
  .LBB2_6:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \txorps\t%xmm0, %xmm0 (esc)
  \tjbe\t.LBB2_8 (esc)
  \tmovsd\t24(%rdi), %xmm0 (esc)
  .LBB2_8:
  \tmovsd\t%xmm4, (%rdx) (esc)
  \tmovsd\t%xmm3, 8(%rdx) (esc)
  \tmovsd\t%xmm2, 16(%rdx) (esc)
  \tmovsd\t%xmm0, 24(%rdx) (esc)
  \tretq (esc)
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
