`llvm.eh.typeid.for` is the constant type ID of its type info: its position
from 1 among the types the function's landing pads catch, each landing pad's
clauses counted from the last, as LLVM's addLandingPadInfo() and
getTypeIDFor() number them (x86/isel/lower_generic.py). The catch-all's
null is 1, int 2, A 3 and B 4, as llc compares them; a type no clause names
takes the next number. No LSDA is emitted yet (TODO.md, "Unwind
information"), so the dispatch is never reached, but programs that throw no
exception through it compile and run.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o typeid.s ${TESTDIR}/eh_typeid.ll
  $ grep -P 'cmpl|movl\t\$\d+, %eax' typeid.s
  \tcmpl\t$4, %edx (esc)
  \tcmpl\t$3, %edx (esc)
  \tcmpl\t$2, (%rsp) (esc)
  \tmovl\t$2, %eax (esc)
  \tmovl\t$1, %eax (esc)
  \tmovl\t$1, %eax (esc)
