Every `icmp` becomes its final instruction: `cmp` in the form its operands
allow, `test` against zero and for a masked value, and a sign test where the
condition is one. Memory can be on either side of a `cmp` and go with an
immediate; `test` takes memory only once, so zero in memory is `cmp $0`. A load
is folded only when nothing else needs its value.

A comparison against zero of what an `add`, `sub`, `and`, `or` or `xor` just
computed reuses that instruction's flags, selecting it as the instruction
rather than as a LEA; adding one or minus one is `inc`/`dec`. After the
arithmetic ones only ZF and SF agree with a `test`, so greater than zero keeps
its `test` there.

A single bit is tested with `bt`, on a register, and the `and 31` or `and 63`
in front of a `bt` or shift count goes where the value has the register's
width, since the instruction takes the count modulo that width itself.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o compare.s ${TESTDIR}/isel_compare.ll
  $ sed -n '/^_.*:/,/^\.Lfunc_end/p' compare.s
  _cmp_rr:
  \txorl\t%eax, %eax (esc)
  \tcmpl\t%esi, %edi (esc)
  \tsetl\t%al (esc)
  \tretq (esc)
  .Lfunc_end0:
  _cmp_ri64:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t$1000, %rdi (esc)
  \tseta\t%al (esc)
  \tretq (esc)
  .Lfunc_end1:
  _cmp_rm:
  \txorl\t%eax, %eax (esc)
  \tcmpl\t(%rsi), %edi (esc)
  \tsetl\t%al (esc)
  \tretq (esc)
  .Lfunc_end2:
  _cmp_mr:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, (%rdi) (esc)
  \tsetb\t%al (esc)
  \tretq (esc)
  .Lfunc_end3:
  _cmp_mi:
  \txorl\t%eax, %eax (esc)
  \tcmpl\t$7, (%rdi) (esc)
  \tsetg\t%al (esc)
  \tretq (esc)
  .Lfunc_end4:
  _cmp_m0:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t$0, (%rdi) (esc)
  \tsete\t%al (esc)
  \tretq (esc)
  .Lfunc_end5:
  _test_rr:
  \txorl\t%eax, %eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tsetne\t%al (esc)
  \tretq (esc)
  .Lfunc_end6:
  _test_mask:
  \txorl\t%eax, %eax (esc)
  \ttestl\t$12, %edi (esc)
  \tsete\t%al (esc)
  \tretq (esc)
  .Lfunc_end7:
  _test_and_rr:
  \txorl\t%eax, %eax (esc)
  \ttestq\t%rsi, %rdi (esc)
  \tsetne\t%al (esc)
  \tretq (esc)
  .Lfunc_end8:
  _test_mask_mem:
  \txorl\t%eax, %eax (esc)
  \ttestl\t$256, (%rdi) (esc)
  \tsetne\t%al (esc)
  \tretq (esc)
  .Lfunc_end9:
  _sign_nonneg:
  \txorl\t%eax, %eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tsetns\t%al (esc)
  \tretq (esc)
  .Lfunc_end10:
  _sign_neg:
  \txorl\t%eax, %eax (esc)
  \ttestq\t%rdi, %rdi (esc)
  \tsets\t%al (esc)
  \tretq (esc)
  .Lfunc_end11:
  _load_used_twice:
  \tmovl\t(%rdi), %edi (esc)
  \txorl\t%eax, %eax (esc)
  \tcmpl\t$7, %edi (esc)
  \tcmovgl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end12:
  _const_left:
  \txorl\t%eax, %eax (esc)
  \tcmpl\t$5, %edi (esc)
  \tsetg\t%al (esc)
  \tretq (esc)
  .Lfunc_end13:
  _sub_swapped:
  \txorl\t%eax, %eax (esc)
  \tsubl\t%esi, %edi (esc)
  \tcmovgl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end14:
  _flags_dec:
  \tmovq\t%rdi, %rax (esc)
  \t.p2align\t4 (esc)
  .LBB15_1:
  \tdecl\t%eax (esc)
  \tjne\t.LBB15_1 (esc)
  \tleal\t(%rdi,%rdi,2), %eax (esc)
  \tretq (esc)
  .Lfunc_end15:
  _flags_and_signed:
  \tandl\t%esi, %edi (esc)
  \tmovl\t$7, %eax (esc)
  \tcmovsl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end16:
  _flags_and_greater:
  \torl\t%esi, %edi (esc)
  \tmovl\t$7, %eax (esc)
  \tcmovgl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end17:
  _flags_add_greater:
  \taddl\t%esi, %edi (esc)
  \ttestl\t%edi, %edi (esc)
  \tmovl\t$7, %eax (esc)
  \tcmovgl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end18:
  _flags_sub_equal:
  \tmovq\t%rdi, %rax (esc)
  \tsubl\t%esi, %eax (esc)
  \tmovl\t$100, %ecx (esc)
  \tcmovel\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end19:
  _flags_add_memory:
  \taddq\t(%rdi), %rsi (esc)
  \tmovl\t$5, %eax (esc)
  \tcmovneq\t%rsi, %rax (esc)
  \tretq (esc)
  .Lfunc_end20:
  _bt_shl32:
  \txorl\t%eax, %eax (esc)
  \tbtl\t%esi, %edi (esc)
  \tsetb\t%al (esc)
  \tretq (esc)
  .Lfunc_end21:
  _bt_lshr64:
  \txorl\t%eax, %eax (esc)
  \tbtq\t%rsi, %rdi (esc)
  \tsetae\t%al (esc)
  \tretq (esc)
  .Lfunc_end22:
  _bt_const64:
  \txorl\t%eax, %eax (esc)
  \tbtq\t$40, %rdi (esc)
  \tsetb\t%al (esc)
  \tretq (esc)
  .Lfunc_end23:
  _bt_load:
  \tmovl\t(%rdi), %edi (esc)
  \txorl\t%eax, %eax (esc)
  \tbtl\t%esi, %edi (esc)
  \tsetb\t%al (esc)
  \tretq (esc)
  .Lfunc_end24:
  _shl_masked:
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshll\t%cl, %eax (esc)
  \tretq (esc)
  .Lfunc_end25:

With --no-flag-reuse the comparisons keep their `test`. Late combining can
still form DEC for the counter without reusing its flags.

  $ cg_test.py --no-flag-reuse -o no_reuse.s ${TESTDIR}/isel_compare.ll
  $ rg -A6 '^_flags_(dec|sub_equal):' no_reuse.s
  _flags_dec:
  \tmovq\t%rdi, %rax (esc)
  \t.p2align\t4 (esc)
  .LBB15_1:
  \tdecl\t%eax (esc)
  \ttestl\t%eax, %eax (esc)
  \tjne\t.LBB15_1 (esc)
  --
  _flags_sub_equal:
  \tmovq\t%rdi, %rax (esc)
  \tsubl\t%esi, %eax (esc)
  \ttestl\t%eax, %eax (esc)
  \tmovl\t$100, %ecx (esc)
  \tcmovel\t%ecx, %eax (esc)
  \tretq (esc)
