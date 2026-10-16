Narrow arithmetic across passes; what selection makes of each operation is
narrow_arith.mi.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o narrow_arith.s ${TESTDIR}/narrow_arith.ll

The loop counts from 120 through n inclusive, including signed-byte wrap.
Its transformed bound is n-119 modulo 256: CMPB stops after 11 iterations
for n=-126, then MOVSBL recovers -126 before multiplying by 1000.

  $ sed -n '/^count_i8:/,/^\.Lfunc_end/p' narrow_arith.s
  count_i8:
  \t.cfi_startproc (esc)
  \taddl\t$4294967177, %edi (esc)
  \txorl\t%eax, %eax (esc)
  \tjmp\t.LBB11_2 (esc)
  \t.p2align\t4 (esc)
  .LBB11_1:
  \tmovq\t%rcx, %rax (esc)
  .LBB11_2:
  \tleal\t1(%rax), %ecx (esc)
  \tcmpb\t%cl, %dil (esc)
  \tjne\t.LBB11_1 (esc)
  \taddl\t$120, %eax (esc)
  \tmovsbl\t%al, %eax (esc)
  \timull\t$1000, %eax, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end11:

The caller must sign-extend the returned byte, even after spilling it across
later calls. Record that reload through its outgoing argument store.

  $ sed -n '/movq.*168(%rsp), %rcx/,/movq.*%rcx, 40(%rsp)/p' narrow_arith.s
  \tmovq\t168(%rsp), %rcx (esc)
  \tmovsbl\t%cl, %ecx (esc)
  \tmovq\t%rcx, 40(%rsp) (esc)
