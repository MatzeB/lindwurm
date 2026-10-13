  $ PATH=${TESTDIR}/../../..:$PATH

Arithmetic results have only their low bits defined too. 200+100 must
zero-extend to 44, while 100+100 sign-extends to -56. The zero and sign
comparisons test a byte and a word, respectively, rather than the widened
arithmetic flags. Subtraction and bitwise results are truncated on extension.

  $ cg_test.py -o narrow_arith.s ${TESTDIR}/narrow_arith.ll
  $ sed -n '/^add_zext:/,/^\.Lfunc_end/p; /^add_sext:/,/^\.Lfunc_end/p; /^add_is_zero:/,/^\.Lfunc_end/p; /^sub_.*:/,/^\.Lfunc_end/p; /^bitwise:/,/^\.Lfunc_end/p' narrow_arith.s
  add_zext:
  \taddl\t%esi, %edi (esc)
  \tmovzbl\t%dil, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  add_sext:
  \taddl\t%esi, %edi (esc)
  \tmovsbl\t%dil, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  add_is_zero:
  \taddl\t%esi, %edi (esc)
  \txorl\t%eax, %eax (esc)
  \ttestb\t%dil, %dil (esc)
  \tsete\t%al (esc)
  \tretq (esc)
  .Lfunc_end2:
  sub_slt:
  \tsubl\t%esi, %edi (esc)
  \txorl\t%eax, %eax (esc)
  \ttestw\t%di, %di (esc)
  \tsets\t%al (esc)
  \tretq (esc)
  .Lfunc_end3:
  sub_immediate:
  \tsubl\t$1000, %edi (esc)
  \tmovzwl\t%di, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  bitwise:
  \txorl\t%esi, %edi (esc)
  \torl\t$3, %edi (esc)
  \tandl\t$4294967280, %edi (esc)
  \tmovzbl\t%dil, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:

250+10 wraps to 4 before unsigned division or a logical right shift. The
multiply by 293 and shift by 11 implement division by 7 for an unsigned byte.
Stores write a byte and reload it with zero extension; returns place the
low byte in AL. Boolean inversion remains exactly 0 or 1.

  $ sed -n '/^add_udiv:/,/^\.Lfunc_end/p; /^add_lshr:/,/^\.Lfunc_end/p; /^add_store:/,/^\.Lfunc_end/p; /^add_return:/,/^\.Lfunc_end/p; /^not_i1:/,/^\.Lfunc_end/p' narrow_arith.s
  add_udiv:
  \taddl\t%esi, %edi (esc)
  \tmovzbl\t%dil, %edi (esc)
  \timulq\t$293, %rdi, %rdi (esc)
  \tshrq\t$11, %rdi (esc)
  \tmovzbl\t%dil, %eax (esc)
  \tretq (esc)
  .Lfunc_end6:
  add_lshr:
  \taddl\t%esi, %edi (esc)
  \tmovzbl\t%dil, %edi (esc)
  \tshrl\t$3, %edi (esc)
  \tmovzbl\t%dil, %eax (esc)
  \tretq (esc)
  .Lfunc_end7:
  add_store:
  \taddl\t%edx, %esi (esc)
  \tmovb\t%sil, (%rdi) (esc)
  \tmovzbl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end8:
  add_return:
  \tmovq\t%rdi, %rax (esc)
  \taddl\t%esi, %eax (esc)
  \tretq (esc)
  .Lfunc_end9:
  not_i1:
  \txorl\t%eax, %eax (esc)
  \tcmpl\t$5, %edi (esc)
  \tsetg\t%al (esc)
  \txorl\t$1, %eax (esc)
  \tandl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end10:

The loop counts from 120 through n inclusive, including signed-byte wrap.
Its transformed bound is n-119 modulo 256: CMPB stops after 11 iterations
for n=-126, then MOVSBL recovers -126 before multiplying by 1000.

  $ sed -n '/^count_i8:/,/^\.Lfunc_end/p' narrow_arith.s
  count_i8:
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
