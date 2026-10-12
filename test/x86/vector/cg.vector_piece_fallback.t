  $ PATH=${TESTDIR}/../../..:$PATH

A conversion of a value that splits into pieces converts piece by piece:
two `cvtpd2ps` whose halves are put together, two `cvtps2pd` of the low
and the high half.

  $ cg_test.py -o fallback.s ${TESTDIR}/vector_piece_fallback.ll
  $ cat fallback.s
  .text
  .globl\tnarrow (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnarrow,@function (esc)
  narrow:
  \tmovups\t(%rdi), %xmm0 (esc)
  \tcvtpd2ps\t%xmm0, %xmm0 (esc)
  \tmovups\t16(%rdi), %xmm1 (esc)
  \tcvtpd2ps\t%xmm1, %xmm1 (esc)
  \tpunpcklqdq\t%xmm1, %xmm0 (esc)
  \tmovups\t%xmm0, (%rsi) (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tnarrow, .Lfunc_end0-narrow (esc)
  .text
  .globl\twiden (esc)
  .p2align\t4, 0x90 (esc)
  .type\twiden,@function (esc)
  widen:
  \tmovups\t(%rdi), %xmm0 (esc)
  \tcvtps2pd\t%xmm0, %xmm1 (esc)
  \tmovups\t%xmm1, (%rsi) (esc)
  \tpsrldq\t$8, %xmm0 (esc)
  \tcvtps2pd\t%xmm0, %xmm0 (esc)
  \tmovups\t%xmm0, 16(%rsi) (esc)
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
