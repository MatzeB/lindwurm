  $ PATH=${TESTDIR}/..:$PATH

Bitcasts that change the lane count put each scalarized lane together from
the bits of the source lanes it covers.

  $ cg_test.py -o regroup.s ${TESTDIR}/vector_regrouping_bitcasts.ll
  $ cat regroup.s
  .text
  .globl\tsplit_v2i64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsplit_v2i64,@function (esc)
  split_v2i64:
  \tmovq\t(%rdi), %rax (esc)
  \tmovq\t8(%rdi), %rdi (esc)
  \tmovq\t%rax, (%rsi) (esc)
  \tmovq\t%rdi, 8(%rsi) (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tsplit_v2i64, .Lfunc_end0-split_v2i64 (esc)
  .text
  .globl\tjoin_v16i8 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tjoin_v16i8,@function (esc)
  join_v16i8:
  \tmovzbl\t8(%rdi), %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \torq\t%rcx, %rax (esc)
  \tmovzbl\t9(%rdi), %edx (esc)
  \tshlq\t$8, %rdx (esc)
  \torq\t%rdx, %rax (esc)
  \tmovzbl\t10(%rdi), %edx (esc)
  \tshlq\t$16, %rdx (esc)
  \torq\t%rdx, %rax (esc)
  \tmovzbl\t11(%rdi), %edx (esc)
  \tshlq\t$24, %rdx (esc)
  \torq\t%rdx, %rax (esc)
  \tmovzbl\t12(%rdi), %edx (esc)
  \tshlq\t$32, %rdx (esc)
  \torq\t%rdx, %rax (esc)
  \tmovzbl\t13(%rdi), %edx (esc)
  \tshlq\t$40, %rdx (esc)
  \torq\t%rdx, %rax (esc)
  \tmovzbl\t14(%rdi), %edx (esc)
  \tshlq\t$48, %rdx (esc)
  \torq\t%rdx, %rax (esc)
  \tmovzbl\t15(%rdi), %edx (esc)
  \tshlq\t$56, %rdx (esc)
  \torq\t%rdx, %rax (esc)
  \tmovzbl\t(%rdi), %edx (esc)
  \torq\t%rdx, %rcx (esc)
  \tmovzbl\t1(%rdi), %edx (esc)
  \tshlq\t$8, %rdx (esc)
  \torq\t%rdx, %rcx (esc)
  \tmovzbl\t2(%rdi), %edx (esc)
  \tshlq\t$16, %rdx (esc)
  \torq\t%rdx, %rcx (esc)
  \tmovzbl\t3(%rdi), %edx (esc)
  \tshlq\t$24, %rdx (esc)
  \torq\t%rdx, %rcx (esc)
  \tmovzbl\t4(%rdi), %edx (esc)
  \tshlq\t$32, %rdx (esc)
  \torq\t%rdx, %rcx (esc)
  \tmovzbl\t5(%rdi), %edx (esc)
  \tshlq\t$40, %rdx (esc)
  \torq\t%rdx, %rcx (esc)
  \tmovzbl\t6(%rdi), %edx (esc)
  \tshlq\t$48, %rdx (esc)
  \torq\t%rdx, %rcx (esc)
  \tmovzbl\t7(%rdi), %edi (esc)
  \tshlq\t$56, %rdi (esc)
  \torq\t%rdi, %rcx (esc)
  \tmovq\t%rcx, (%rsi) (esc)
  \tmovq\t%rax, 8(%rsi) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tjoin_v16i8, .Lfunc_end1-join_v16i8 (esc)
  .text
  .globl\tsplit_i64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsplit_i64,@function (esc)
  split_i64:
  \tmovzwl\t%di, %eax (esc)
  \tmovw\t%ax, (%rsi) (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshrq\t$16, %rax (esc)
  \tmovzwl\t%ax, %eax (esc)
  \tmovw\t%ax, 2(%rsi) (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshrq\t$32, %rax (esc)
  \tmovzwl\t%ax, %eax (esc)
  \tmovw\t%ax, 4(%rsi) (esc)
  \tshrq\t$48, %rdi (esc)
  \tmovw\t%di, 6(%rsi) (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tsplit_i64, .Lfunc_end2-split_i64 (esc)
  .text
  .globl\tjoin_v4f32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tjoin_v4f32,@function (esc)
  join_v4f32:
  \tmovss\t(%rdi), %xmm0 (esc)
  \tmovd\t%xmm0, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \torq\t%rcx, %rax (esc)
  \tmovss\t4(%rdi), %xmm0 (esc)
  \tmovd\t%xmm0, %edx (esc)
  \tshlq\t$32, %rdx (esc)
  \torq\t%rdx, %rax (esc)
  \tmovss\t8(%rdi), %xmm0 (esc)
  \tmovd\t%xmm0, %edx (esc)
  \torq\t%rdx, %rcx (esc)
  \tmovss\t12(%rdi), %xmm0 (esc)
  \tmovq\t%rax, (%rsi) (esc)
  \tmovd\t%xmm0, %eax (esc)
  \tshlq\t$32, %rax (esc)
  \torq\t%rax, %rcx (esc)
  \tmovq\t%rcx, 8(%rsi) (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tjoin_v4f32, .Lfunc_end3-join_v4f32 (esc)
  .text
  .globl\tsplit_v2f64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsplit_v2f64,@function (esc)
  split_v2f64:
  \tmovsd\t(%rdi), %xmm0 (esc)
  \tmovq\t%xmm0, %rax (esc)
  \tmovsd\t8(%rdi), %xmm0 (esc)
  \tmovl\t%eax, (%rsi) (esc)
  \tshrq\t$32, %rax (esc)
  \tmovl\t%eax, 4(%rsi) (esc)
  \tmovq\t%xmm0, %rax (esc)
  \tmovl\t%eax, 8(%rsi) (esc)
  \tshrq\t$32, %rax (esc)
  \tmovl\t%eax, 12(%rsi) (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tsplit_v2f64, .Lfunc_end4-split_v2f64 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

vector_regrouping_bitcasts_check.ll runs them.

  $ cg_test.py -o check.s ${TESTDIR}/vector_regrouping_bitcasts_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o regroup regroup.s check.s && ./regroup
  > fi
