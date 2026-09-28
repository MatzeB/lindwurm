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

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o compare.s ${TESTDIR}/isel_compare.ll
  $ rg '^(_\w+:|\t(cmp[bwlq]|test[bwlq]|bt[lq]|sh[lr][lq]|sub[lq]|add[lq]|and[lq]|or[lq]|inc[lq]|dec[lq]|j\w+|mov[lq]?|set\w+|cmov\w+)\t)' compare.s
  _cmp_rr:
  \tcmpl\t%esi, %edi (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovll\t%ecx, %eax (esc)
  _cmp_ri64:
  \tcmpq\t$1000, %rdi (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmoval\t%ecx, %eax (esc)
  _cmp_rm:
  \tcmpl\t(%rsi), %edi (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovll\t%ecx, %eax (esc)
  _cmp_mr:
  \tcmpq\t%rsi, (%rdi) (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovbl\t%ecx, %eax (esc)
  _cmp_mi:
  \tcmpl\t$7, (%rdi) (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovgl\t%ecx, %eax (esc)
  _cmp_m0:
  \tcmpq\t$0, (%rdi) (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovel\t%ecx, %eax (esc)
  _test_rr:
  \ttestl\t%edi, %edi (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovnel\t%ecx, %eax (esc)
  _test_mask:
  \ttestl\t$12, %edi (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovel\t%ecx, %eax (esc)
  _test_and_rr:
  \ttestq\t%rsi, %rdi (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovnel\t%ecx, %eax (esc)
  _test_mask_mem:
  \ttestl\t$256, (%rdi) (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovnel\t%ecx, %eax (esc)
  _sign_nonneg:
  \ttestl\t%edi, %edi (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovnsl\t%ecx, %eax (esc)
  _sign_neg:
  \ttestq\t%rdi, %rdi (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovsl\t%ecx, %eax (esc)
  _load_used_twice:
  \tmovl\t(%rdi), %edi (esc)
  \tcmpl\t$7, %edi (esc)
  \tmovl\t$0, %eax (esc)
  \tcmovgl\t%edi, %eax (esc)
  _const_left:
  \tcmpl\t$5, %edi (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovgl\t%ecx, %eax (esc)
  _sub_swapped:
  \tsubl\t%esi, %edi (esc)
  \tmovl\t$0, %eax (esc)
  \tcmovgl\t%edi, %eax (esc)
  _flags_dec:
  \tmovq\t%rdi, %rax (esc)
  \tdecl\t%eax (esc)
  \tjne\t.LBB15_1 (esc)
  _flags_and_signed:
  \tandl\t%esi, %edi (esc)
  \tmovl\t$7, %eax (esc)
  \tcmovsl\t%edi, %eax (esc)
  _flags_and_greater:
  \torl\t%esi, %edi (esc)
  \tmovl\t$7, %eax (esc)
  \tcmovgl\t%edi, %eax (esc)
  _flags_add_greater:
  \taddl\t%esi, %edi (esc)
  \ttestl\t%edi, %edi (esc)
  \tmovl\t$0, %eax (esc)
  \tcmovgl\t%edi, %eax (esc)
  _flags_sub_equal:
  \tmovq\t%rdi, %rax (esc)
  \tsubl\t%esi, %eax (esc)
  \tmovl\t$100, %ecx (esc)
  \tcmovel\t%ecx, %eax (esc)
  _flags_add_memory:
  \taddq\t(%rdi), %rsi (esc)
  \tmovl\t$5, %eax (esc)
  \tcmovneq\t%rsi, %rax (esc)
  _bt_shl32:
  \tbtl\t%esi, %edi (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovbl\t%ecx, %eax (esc)
  _bt_lshr64:
  \tbtq\t%rsi, %rdi (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovael\t%ecx, %eax (esc)
  _bt_const64:
  \tbtq\t$40, %rdi (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovbl\t%ecx, %eax (esc)
  _bt_load:
  \tmovl\t(%rdi), %edi (esc)
  \tbtl\t%esi, %edi (esc)
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmovbl\t%ecx, %eax (esc)
  _shl_masked:
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshll\t%cl, %eax (esc)

The results agree with the C compiler's.

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -o compare compare.s ${TESTDIR}/compare.c && ./compare
  > fi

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
