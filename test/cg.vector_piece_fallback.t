  $ PATH=${TESTDIR}/..:$PATH

A conversion of a value that splits into pieces takes the scalar fallback.

  $ cg_test.py -o fallback.s ${TESTDIR}/vector_piece_fallback.ll
  $ cat fallback.s
  .text
  .globl\tnarrow (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnarrow,@function (esc)
  narrow:
  \tmovsd\t(%rdi), %xmm0 (esc)
  \tcvtsd2ss\t%xmm0, %xmm0 (esc)
  \tmovsd\t24(%rdi), %xmm1 (esc)
  \tmovsd\t16(%rdi), %xmm2 (esc)
  \tmovsd\t8(%rdi), %xmm3 (esc)
  \tmovss\t%xmm0, (%rsi) (esc)
  \tcvtsd2ss\t%xmm3, %xmm3 (esc)
  \tmovss\t%xmm3, 4(%rsi) (esc)
  \tcvtsd2ss\t%xmm2, %xmm2 (esc)
  \tmovss\t%xmm2, 8(%rsi) (esc)
  \tcvtsd2ss\t%xmm1, %xmm1 (esc)
  \tmovss\t%xmm1, 12(%rsi) (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tnarrow, .Lfunc_end0-narrow (esc)
  .text
  .globl\twiden (esc)
  .p2align\t4, 0x90 (esc)
  .type\twiden,@function (esc)
  widen:
  \tmovss\t(%rdi), %xmm0 (esc)
  \tcvtss2sd\t%xmm0, %xmm0 (esc)
  \tmovss\t12(%rdi), %xmm1 (esc)
  \tmovss\t8(%rdi), %xmm2 (esc)
  \tmovss\t4(%rdi), %xmm3 (esc)
  \tmovsd\t%xmm0, (%rsi) (esc)
  \tcvtss2sd\t%xmm3, %xmm3 (esc)
  \tmovsd\t%xmm3, 8(%rsi) (esc)
  \tcvtss2sd\t%xmm2, %xmm2 (esc)
  \tmovsd\t%xmm2, 16(%rsi) (esc)
  \tcvtss2sd\t%xmm1, %xmm1 (esc)
  \tmovsd\t%xmm1, 24(%rsi) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\twiden, .Lfunc_end1-widen (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

vector_piece_fallback_check.ll runs them.

  $ cg_test.py -o check.s ${TESTDIR}/vector_piece_fallback_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o fallback fallback.s check.s && ./fallback
  > fi
  failed 3
  [1]
