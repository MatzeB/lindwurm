The function-pointer argument must survive moving the value into RDI.
Virtual calls load the vtable before dereferencing its slot; the offset
variant calls slot 8 while preserving the object and value arguments.

Indirect calls lower computed targets through `CALL64r`, or fold a single-use
target load into `CALL64m`. Virtual calls retain the preceding vtable load
through state contraction, including for an indexed virtual-method slot.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o indirect_call.s ${TESTDIR}/isel_indirect_call.ll
  $ sed -n '/^_.*:/,/^\.Lfunc_end/p' indirect_call.s
  _indirect_argument:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t%rsi, %rdi (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tcallq\t*%rax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
  _virtual_call:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t(%rdi), %rax (esc)
  \tcallq\t*(%rax) (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end1:
  _virtual_offset_call:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t(%rdi), %rax (esc)
  \tcallq\t*8(%rax) (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end2:
