Zero is a valid poison/undef choice. Defined values must still survive the
call and phi paths, and a poison store must use its real destination pointer.

`poison` and `undef` allow any value: the backend may choose zero or leave
an arbitrary register value. Record the defined call/phi paths and store
address, without requiring one particular poison value at the ABI boundary.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o poison.s ${TESTDIR}/isel_poison.ll
  $ sed -n '/^_.*:/,/^\.Lfunc_end/p' poison.s
  _poison_argument:
  \tjmp\t_callee@PLT (esc)
  .Lfunc_end0:
  _poison_phi:
  \ttestl\t%edi, %edi (esc)
  \tmovl\t$7, %eax (esc)
  \tjg\t.LBB1_2 (esc)
  \ttestl\t%edi, %edi (esc)
  \tcmovgl\t%eax, %eax (esc)
  \tretq (esc)
  .LBB1_2:
  \ttestl\t%edi, %edi (esc)
  \tleal\t(%rdi,%rdi), %edi (esc)
  \tcmovgl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  _poison_return:
  \tretq (esc)
  .Lfunc_end2:
  _undef_operand:
  \tleal\t(%rdi,%rax), %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tsubl\t%eax, %ecx (esc)
  \tmovq\t%rcx, %rax (esc)
  \tretq (esc)
  .Lfunc_end3:
  _poison_store:
  \tmovw\t$0, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end4:
  _poison_narrow:
  \timull\t$0, %edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
