The bits of a register above a narrow value are unspecified, so whatever
reads them extends the value first: a right shift zero- or sign-extends its
operand, `abs` tests the original sign bit, and `zext` masks odd widths. A
comparison is 0 or 1 in the whole register already, so extending it is free.
So is anything else whose register is extended that way already, as
`isel/extension.py` knows:
a narrow load, a 32-bit result, a loop variable through its block argument.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o narrow_ops.s ${TESTDIR}/isel_narrow_ops.ll
  $ sed -n '/^_.*:/,/^\.Lfunc_end/p' narrow_ops.s
  _lshr8:
  \tmovzbl\t%dil, %eax (esc)
  \tshrl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  _ashr16:
  \tmovswl\t%di, %eax (esc)
  \tsarl\t$3, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  _lshr8_var:
  \tmovzbl\t%dil, %eax (esc)
  \tmovq\t%rsi, %rcx (esc)
  \tshrl\t%cl, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  _ashr8_var:
  \tmovsbl\t%dil, %eax (esc)
  \tmovq\t%rsi, %rcx (esc)
  \tsarl\t%cl, %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  _ashr12:
  \tmovq\t%rdi, %rax (esc)
  \tshll\t$20, %eax (esc)
  \tsarl\t$20, %eax (esc)
  \tsarl\t$2, %eax (esc)
  \tshll\t$20, %eax (esc)
  \tsarl\t$20, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  _lshr48:
  \tmovabsq\t$281474976710655, %rax (esc)
  \tandq\t%rax, %rdi (esc)
  \tshrq\t$5, %rdi (esc)
  \tandq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end5:
  _abs8:
  \tmovq\t%rdi, %rax (esc)
  \tnegl\t%eax (esc)
  \ttestb\t%dil, %dil (esc)
  \tcmovnsl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end6:
  _abs16:
  \tmovq\t%rdi, %rax (esc)
  \tnegl\t%eax (esc)
  \ttestw\t%di, %di (esc)
  \tcmovnsl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end7:
  _abs32:
  \tmovq\t%rdi, %rax (esc)
  \tnegl\t%eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tcmovnsl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end8:
  _abs64:
  \tmovq\t%rdi, %rax (esc)
  \tnegq\t%rax (esc)
  \ttestq\t%rdi, %rdi (esc)
  \tcmovnsq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end9:
  _zext_compare:
  \txorl\t%eax, %eax (esc)
  \tcmpl\t%esi, %edi (esc)
  \tsetl\t%al (esc)
  \tretq (esc)
  .Lfunc_end10:
  _zext_compare64:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetb\t%al (esc)
  \tretq (esc)
  .Lfunc_end11:
  _zext_i1:
  \tmovq\t%rdi, %rax (esc)
  \tandl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end12:
  _zext_i12:
  \tmovq\t%rdi, %rax (esc)
  \tandl\t$4095, %eax (esc)
  \tretq (esc)
  .Lfunc_end13:
  _lshr_load8:
  \tmovzbl\t(%rdi), %eax (esc)
  \tshrl\t$2, %eax (esc)
  \tretq (esc)
  .Lfunc_end14:
  _zext_add32:
  \tleal\t(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end15:
  _zext_loop:
  \txorl\t%eax, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \t.p2align\t4 (esc)
  .LBB16_1:
  \taddq\t%rcx, %rax (esc)
  \tincl\t%ecx (esc)
  \tcmpl\t%ecx, %edi (esc)
  \tjne\t.LBB16_1 (esc)
  \tretq (esc)
  .Lfunc_end16:
  _zext_argument:
  \tmovl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end17:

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
