Pointer lanes retain addresses through unaligned memory, shuffles, calls and phis.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ export PYTHON_COLORS=0
  $ cg_test.py -o pointers.s ${TESTDIR}/vector_pointers.ll

The shuffle exchanges complete 64-bit lanes. Its result spills in a full
16-byte slot across clobber and feeds the next iteration. Broadcast and
insert/extract keep both halves of every pointer, using MOVQ rather than MOVD.

  $ sed -n '/^swap_loop:/,/^\.Lfunc_end/p; /^broadcast:/,/^\.Lfunc_end/p; /^replace:/,/^\.Lfunc_end/p; /^single:/,/^\.Lfunc_end/p' pointers.s
  swap_loop:
  \tpushq\t%r15 (esc)
  \tsubq\t$32, %rsp (esc)
  \tmovq\t%rsi, (%rsp) (esc)
  \tmovups\t(%rdi), %xmm0 (esc)
  \tmovq\t%rdx, %r15 (esc)
  \tjmp\t.LBB1_2 (esc)
  \t.p2align\t4 (esc)
  .LBB1_1:
  \tmovups\t16(%rsp), %xmm0 (esc)
  .LBB1_2:
  \tmovaps\t%xmm0, %xmm1 (esc)
  \tshufpd\t$1, %xmm0, %xmm1 (esc)
  \tmovups\t%xmm1, 16(%rsp) (esc)
  \tcallq\tclobber@PLT (esc)
  \tdecl\t%r15d (esc)
  \tjne\t.LBB1_1 (esc)
  \tmovups\t16(%rsp), %xmm0 (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tmovups\t%xmm0, (%rax) (esc)
  \taddq\t$32, %rsp (esc)
  \tpopq\t%r15 (esc)
  \tretq (esc)
  .Lfunc_end1:
  broadcast:
  \tmovq\t%rdi, %xmm0 (esc)
  \tmovaps\t%xmm0, %xmm1 (esc)
  \tshufpd\t$0, %xmm0, %xmm1 (esc)
  \tmovups\t%xmm1, (%rsi) (esc)
  \tretq (esc)
  .Lfunc_end2:
  replace:
  \txorl\t%eax, %eax (esc)
  \tmovq\t%rax, %xmm0 (esc)
  \tmovq\tfirst@GOTPCREL(%rip), %rax (esc)
  \tmovq\t%rax, %xmm1 (esc)
  \tshufpd\t$0, %xmm0, %xmm1 (esc)
  \tmovq\t%rdi, %xmm0 (esc)
  \tshufpd\t$0, %xmm0, %xmm1 (esc)
  \tpsrldq\t$8, %xmm1 (esc)
  \tmovq\t%xmm1, %rax (esc)
  \tretq (esc)
  .Lfunc_end3:
  single:
  \tmovq\t%rdi, %xmm0 (esc)
  \txorl\t%eax, %eax (esc)
  \tmovq\t%rax, %xmm1 (esc)
  \tshufpd\t$2, %xmm1, %xmm0 (esc)
  \tmovq\t%xmm0, %rax (esc)
  \tretq (esc)
  .Lfunc_end4:

  $ sed 's/+sse2/-sse2/' ${TESTDIR}/vector_pointers.ll > disabled.ll
  $ cg_test.py disabled.ll 2>&1 | tail -1
  ValueError: @swap_loop: X86 vector selection requires SSE2 (and SSE)
