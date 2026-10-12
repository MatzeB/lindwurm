Only the low bits of these values are read. A signext i8 result is not
extended outside Darwin, so the load zero-extends, and its caller extends
it itself. `x % 255` stored as a byte adds the quotient instead of
subtracting 255 times it, and products read as bytes multiply by the
constant's 8-bit value (isel/demanded_bits.py).

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o low.s ${TESTDIR}/demanded_low_bits.ll
  $ sed -n '/^[a-z].*:/,/^\.Lfunc_end/p' low.s
  byte_at:
  \tmovzbl\t(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  widened:
  \tsubq\t$8, %rsp (esc)
  \tcallq\tbyte_at@PLT (esc)
  \tmovsbl\t%al, %eax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end1:
  remainders:
  \txorl\t%eax, %eax (esc)
  \tmovl\t$2155905153, %ecx (esc)
  \ttestl\t%esi, %esi (esc)
  \tjbe\t.LBB2_2 (esc)
  \t.p2align\t4 (esc)
  .LBB2_1:
  \tmovl\t%eax, %edx (esc)
  \timulq\t%rcx, %rdx (esc)
  \tshrq\t$39, %rdx (esc)
  \taddl\t%eax, %edx (esc)
  \tmovb\t%dl, (%rdi,%rax) (esc)
  \tincq\t%rax (esc)
  \tcmpl\t%esi, %eax (esc)
  \tjb\t.LBB2_1 (esc)
  .LBB2_2:
  \tretq (esc)
  .Lfunc_end2:
  times_255:
  \tleal\t(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  times_254:
  \taddl\t%esi, %esi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsubl\t%esi, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  times_255_wide:
  \timull\t$255, %esi, %esi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsubl\t%esi, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
