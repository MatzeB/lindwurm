Only the low bits of these values are read. A signext i8 result is not
extended outside Darwin, so the load zero-extends, and its caller extends
it itself. `x % 255` stored as a byte adds the quotient instead of
subtracting 255 times it, and products read as bytes multiply by the
constant's 8-bit value (isel/demanded_bits.py).

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o low.s ${TESTDIR}/demanded_low_bits.ll
  $ grep -P '^\t|^[a-z_0-9]+:' low.s | grep -vP '^\t\.'
  byte_at:
  \tmovzbl\t(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  widened:
  \tsubq\t$8, %rsp (esc)
  \tcallq\tbyte_at@PLT (esc)
  \tmovsbl\t%al, %eax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  remainders:
  \txorl\t%eax, %eax (esc)
  \tmovl\t$2155905153, %ecx (esc)
  \ttestl\t%esi, %esi (esc)
  \tjbe\t.LBB2_2 (esc)
  \tmovl\t%eax, %edx (esc)
  \timulq\t%rcx, %rdx (esc)
  \tshrq\t$39, %rdx (esc)
  \taddl\t%eax, %edx (esc)
  \tmovb\t%dl, (%rdi,%rax) (esc)
  \tincq\t%rax (esc)
  \tcmpl\t%esi, %eax (esc)
  \tjb\t.LBB2_1 (esc)
  \tretq (esc)
  times_255:
  \tleal\t(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  times_254:
  \taddl\t%esi, %esi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsubl\t%esi, %eax (esc)
  \tretq (esc)
  times_255_wide:
  \timull\t$255, %esi, %esi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsubl\t%esi, %eax (esc)
  \tretq (esc)

The results agree with llc's build of the same functions:

  $ cg_test.py -o check.s ${TESTDIR}/demanded_low_bits_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o low low.s check.s && ./low
  > fi
  -128
  127
  -1
  1
  21529000
  53
  78
  14829
