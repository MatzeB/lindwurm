  $ PATH=${TESTDIR}/../../..:$PATH
  $ export PYTHON_COLORS=0
  $ cg_test.py -o conversions.s ${TESTDIR}/vector_conversions.ll

The nonnegative promise uses the same signed packed conversion as sitofp.
The loop converts (-3,0) after five increments, yielding (2,5), and uses
unaligned-safe stores. Record the loop bound and its placement around PADDD.

  $ sed -n '/^signed_pair:/,/^\.Lfunc_end/p; /^unsigned_pair:/,/^\.Lfunc_end/p; /^loop_pair:/,/^\.Lfunc_end/p' conversions.s
  signed_pair:
  \tmovsd\t(%rdi), %xmm0 (esc)
  \tcvtdq2pd\t%xmm0, %xmm0 (esc)
  \tmovups\t%xmm0, (%rsi) (esc)
  \tretq (esc)
  .Lfunc_end0:
  unsigned_pair:
  \tmovsd\t(%rdi), %xmm0 (esc)
  \tcvtdq2pd\t%xmm0, %xmm0 (esc)
  \tmovups\t%xmm0, (%rsi) (esc)
  \tretq (esc)
  .Lfunc_end1:
  loop_pair:
  \tmovl\t$6, %eax (esc)
  \tmovups\t.Lconst.loop_pair.v128.000000000000000000000000fffffffd(%rip), %xmm0 (esc)
  \tmovups\t.Lconst.loop_pair.v128.00000000000000000000000100000001(%rip), %xmm1 (esc)
  \tjmp\t.LBB2_2 (esc)
  \t.p2align\t4 (esc)
  .LBB2_1:
  \tpaddd\t%xmm1, %xmm0 (esc)
  .LBB2_2:
  \tdecl\t%eax (esc)
  \tjne\t.LBB2_1 (esc)
  \tcvtdq2pd\t%xmm0, %xmm0 (esc)
  \tmovups\t%xmm0, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end2:
  $ grep -c cvtdq2pd conversions.s
  3

Unsigned inputs without the nonnegative promise use a full-range expansion.

  $ sed 's/uitofp nneg/uitofp/' ${TESTDIR}/vector_conversions.ll > unsigned.ll
  $ cg_test.py -o unsigned.s unsigned.ll

Without nneg, add 2^32 times each lane's sign bit to the signed conversion.
The correction must be lane-wise and must not change low unsigned inputs.

  $ sed -n '/^unsigned_pair:/,/^\.Lfunc_end/p' unsigned.s
  unsigned_pair:
  \tmovsd\t(%rdi), %xmm0 (esc)
  \tcvtdq2pd\t%xmm0, %xmm1 (esc)
  \tpsrld\t$31, %xmm0 (esc)
  \tcvtdq2pd\t%xmm0, %xmm0 (esc)
  \tmulpd\t.Lconst.unsigned_pair.v128.41f000000000000041f0000000000000(%rip), %xmm0 (esc)
  \taddpd\t%xmm0, %xmm1 (esc)
  \tmovups\t%xmm1, (%rsi) (esc)
  \tretq (esc)
  .Lfunc_end1:

Feature checking applies to conversions as well as arithmetic.

  $ sed 's/+sse2/-sse2/' ${TESTDIR}/vector_conversions.ll > disabled.ll
  $ cg_test.py disabled.ll 2>&1 | tail -1
  ValueError: @signed_pair: X86 vector selection requires SSE2 (and SSE)
