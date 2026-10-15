A vector of up to 16 bytes is passed and returned in one XMM register, the
next of the ones floats and doubles take (x86/cconv.py), as llc's
CC_X86_64_C and RetCC_X86_64_C do: `<2 x double>` in all of XMM0, `<2 x
float>` in its low half.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o vector_abi.s ${TESTDIR}/vector_abi.ll
  $ grep -vE '^\s*\.(text|globl|p2align|type|size|section|quad|zero)|^\.L' vector_abi.s
  pair:
  \tshufpd\t$0, %xmm1, %xmm0 (esc)
  \tretq (esc)
  sum:
  \tpushq\t%rax (esc)
  \tmovsd\t.Lconst.sum.f64.3ff0000000000000(%rip), %xmm0 (esc)
  \tmovsd\t.Lconst.sum.f64.4000000000000000(%rip), %xmm1 (esc)
  \tcallq\tpair@PLT (esc)
  \tmovaps\t%xmm0, %xmm1 (esc)
  \tpsrldq\t$8, %xmm1 (esc)
  \taddsd\t%xmm1, %xmm0 (esc)
  \tpopq\t%rax (esc)
  \tretq (esc)
  fpair:
  \tandps\t.Lconst.fpair.v128.000000000000000000000000ffffffff(%rip), %xmm1 (esc)
  \tpslldq\t$4, %xmm1 (esc)
  \tandps\t.Lconst.fpair.v128.ffffffffffffffff00000000ffffffff(%rip), %xmm0 (esc)
  \torps\t%xmm1, %xmm0 (esc)
  \tretq (esc)
  takes:
  \tpsrldq\t$8, %xmm0 (esc)
  \tretq (esc)
