Keep: argument permutations and frame teardown at the final tail jump.

  $ PATH=${TESTDIR}/../../..:$PATH

Tail calls forward integer, byte and pointer results directly from the callee.
Duplicated arguments populate all six argument registers; a permutation saves
each old input before overwriting it.

  $ cg_test.py -o tailcall.s ${TESTDIR}/tailcall.ll
  $ sed -n '/^tail_void:/,/^\.Lfunc_end/p; /^tail_integer:/,/^\.Lfunc_end/p; /^tail_byte:/,/^\.Lfunc_end/p; /^tail_pointer:/,/^\.Lfunc_end/p; /^tail_swap:/,/^\.Lfunc_end/p' tailcall.s
  tail_void:
  \t.cfi_startproc (esc)
  \tmovq\t%rdi, %rsi (esc)
  \tmovq\t%rdi, %rdx (esc)
  \tmovq\t%rdi, %rcx (esc)
  \tmovq\t%rdi, %r8 (esc)
  \tmovq\t%rdi, %r9 (esc)
  \tjmp\trecord@PLT (esc)
  .Lfunc_end0:
  tail_integer:
  \t.cfi_startproc (esc)
  \tjmp\tinteger_sink@PLT (esc)
  .Lfunc_end1:
  tail_byte:
  \t.cfi_startproc (esc)
  \tjmp\tbyte_sink@PLT (esc)
  .Lfunc_end2:
  tail_pointer:
  \t.cfi_startproc (esc)
  \tjmp\tpointer_sink@PLT (esc)
  .Lfunc_end3:
  tail_swap:
  \t.cfi_startproc (esc)
  \tmovq\t%rdi, %rax (esc)
  \tmovq\t%r9, %rdi (esc)
  \tmovq\t%rsi, %r10 (esc)
  \tmovq\t%r8, %rsi (esc)
  \tmovq\t%rdx, %r11 (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tmovq\t%r11, %rcx (esc)
  \tmovq\t%r10, %r8 (esc)
  \tmovq\t%rax, %r9 (esc)
  \tjmp\trecord@PLT (esc)
  .Lfunc_end4:

The variadic call needs AL=0 even though its result will occupy RAX. After an
ordinary call, the sum and original first argument must survive its clobbers.
RBX carries the sum and a stack slot carries the first argument. RBX must be
restored and the frame torn down before the jump. The target sees the
original return address and RSP alignment.

  $ sed -n '/^tail_variadic:/,/^\.Lfunc_end/p; /^tail_after_call:/,/^\.Lfunc_end/p' tailcall.s
  tail_variadic:
  \t.cfi_startproc (esc)
  \txorl\t%eax, %eax (esc)
  \tmovq\t%rdi, %rcx (esc)
  \tmovq\t%rsi, %rdi (esc)
  \tmovq\t%rcx, %rsi (esc)
  \tjmp\tvariadic_sink@PLT (esc)
  .Lfunc_end5:
  tail_after_call:
  \t.cfi_startproc (esc)
  \tpushq\t%rbx (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_offset %rbx, -16 (esc)
  \tsubq\t$16, %rsp (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \taddq\t%rdi, %rsi (esc)
  \taddq\t%rcx, %rdx (esc)
  \taddq\t%rdx, %rsi (esc)
  \taddq\t%r9, %r8 (esc)
  \tleaq\t(%rsi,%r8), %rbx (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tcallq\ttouch@PLT (esc)
  \tmovq\t%rbx, %rdi (esc)
  \tmovq\t(%rsp), %rsi (esc)
  \txorl\t%eax, %eax (esc)
  \taddq\t$16, %rsp (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tpopq\t%rbx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \t.cfi_restore %rbx (esc)
  \tjmp\tvariadic_sink@PLT (esc)
  .Lfunc_end6:

A modified or different result, a following store/load, and an alloca require
an ordinary call followed by the remaining work and a return. The recursive
case updates both arguments and jumps without growing the stack.

  $ sed -n '/^ordinary_modified:/,/^\.Lfunc_end/p; /^ordinary_different:/,/^\.Lfunc_end/p; /^ordinary_store:/,/^\.Lfunc_end/p; /^ordinary_load:/,/^\.Lfunc_end/p; /^ordinary_alloca:/,/^\.Lfunc_end/p; /^tail_count:/,/^\.Lfunc_end/p' tailcall.s
  ordinary_modified:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tcallq\tinteger_sink@PLT (esc)
  \tincq\t%rax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end7:
  ordinary_different:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tcallq\tinteger_sink@PLT (esc)
  \tmovl\t$42, %eax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end8:
  ordinary_store:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tmovq\t%rsi, (%rsp) (esc)
  \tcallq\tinteger_sink@PLT (esc)
  \tmovq\t(%rsp), %rcx (esc)
  \tmovq\t%rax, (%rcx) (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end9:
  ordinary_load:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tmovq\t%rsi, (%rsp) (esc)
  \tcallq\tinteger_sink@PLT (esc)
  \tmovq\t(%rsp), %rcx (esc)
  \tmovq\t(%rcx), %rcx (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end10:
  ordinary_alloca:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tcallq\ttouch@PLT (esc)
  \tpopq\t%rax (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end11:
  tail_count:
  \t.cfi_startproc (esc)
  \ttestq\t%rdi, %rdi (esc)
  \tje\t.LBB13_2 (esc)
  \taddq\t%rdi, %rsi (esc)
  \tdecq\t%rdi (esc)
  \tjmp\ttail_count (esc)
  .LBB13_2:
  \tmovq\t%rsi, %rax (esc)
  \tretq (esc)
  .Lfunc_end13:
