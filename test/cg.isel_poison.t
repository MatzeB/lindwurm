`poison` and `undef` select as zero: any value is a correct one. That holds for
an argument the callee does not read, a phi input, a return value, an operand
of arithmetic (as an immediate where the instruction takes one) and a stored
value.

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o poison.s ${TESTDIR}/isel_poison.ll
  $ rg '^(_\w+:|\t(mov[lqw]|imull|leal)\t.*(\$0|%rax\)))' poison.s
  _poison_argument:
  \tmovl\t$0, %edx (esc)
  _poison_phi:
  \tmovl\t$0, %eax (esc)
  _poison_return:
  \tmovl\t$0, %eax (esc)
  _undef_operand:
  \tmovl\t$0, %eax (esc)
  \tleal\t(%rdi,%rax), %edi (esc)
  _poison_store:
  \tmovw\t$0, (%rdi) (esc)
  _poison_narrow:
  \timull\t$0, %edi, %eax (esc)

Everything that does not depend on the poison value still comes out right.

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -o poison poison.s ${TESTDIR}/poison.c && ./poison
  > fi
