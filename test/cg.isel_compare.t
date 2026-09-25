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
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmpl\t%esi, %edi (esc)
  \tcmovll\t%ecx, %eax (esc)
  _cmp_ri64:
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmpq\t$1000, %rdi (esc)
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
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmpl\t$7, (%rdi) (esc)
  \tcmovgl\t%ecx, %eax (esc)
  _cmp_m0:
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmpq\t$0, (%rdi) (esc)
  \tcmovel\t%ecx, %eax (esc)
  _test_rr:
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \ttestl\t%edi, %edi (esc)
  \tcmovnel\t%ecx, %eax (esc)
  _test_mask:
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \ttestl\t$12, %edi (esc)
  \tcmovel\t%ecx, %eax (esc)
  _test_and_rr:
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \ttestq\t%rsi, %rdi (esc)
  \tcmovnel\t%ecx, %eax (esc)
  _test_mask_mem:
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \ttestl\t$256, (%rdi) (esc)
  \tcmovnel\t%ecx, %eax (esc)
  _sign_nonneg:
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \ttestl\t%edi, %edi (esc)
  \tcmovnsl\t%ecx, %eax (esc)
  _sign_neg:
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \ttestq\t%rdi, %rdi (esc)
  \tcmovsl\t%ecx, %eax (esc)
  _load_used_twice:
  \tmovl\t(%rdi), %edi (esc)
  \tmovl\t$0, %eax (esc)
  \tcmpl\t$7, %edi (esc)
  \tcmovgl\t%edi, %eax (esc)
  _const_left:
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmpl\t$5, %edi (esc)
  \tcmovgl\t%ecx, %eax (esc)
  _sub_swapped:
  \tmovl\t$0, %eax (esc)
  \tsubl\t%esi, %edi (esc)
  \tcmovgl\t%edi, %eax (esc)
  _flags_dec:
  \tmovl\t$0, %eax (esc)
  \taddl\t$3, %eax (esc)
  \tdecl\t%edi (esc)
  \tjne\t.LBB15_1 (esc)
  _flags_and_signed:
  \tmovl\t$7, %eax (esc)
  \tandl\t%esi, %edi (esc)
  \tcmovsl\t%edi, %eax (esc)
  _flags_and_greater:
  \tmovl\t$7, %eax (esc)
  \torl\t%esi, %edi (esc)
  \tcmovgl\t%edi, %eax (esc)
  _flags_add_greater:
  \taddl\t%esi, %edi (esc)
  \tmovl\t$0, %eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tcmovgl\t%edi, %eax (esc)
  _flags_sub_equal:
  \tmovl\t$100, %eax (esc)
  \tsubl\t%esi, %edi (esc)
  \tcmovnel\t%edi, %eax (esc)
  _flags_add_memory:
  \taddq\t(%rdi), %rsi (esc)
  \tmovl\t$5, %eax (esc)
  \tcmovneq\t%rsi, %rax (esc)
  _bt_shl32:
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tbtl\t%esi, %edi (esc)
  \tcmovbl\t%ecx, %eax (esc)
  _bt_lshr64:
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tbtq\t%rsi, %rdi (esc)
  \tcmovael\t%ecx, %eax (esc)
  _bt_const64:
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tbtq\t$40, %rdi (esc)
  \tcmovbl\t%ecx, %eax (esc)
  _bt_load:
  \tmovl\t$0, %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \tmovl\t(%rdi), %edi (esc)
  \tbtl\t%esi, %edi (esc)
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
  \tmovl\t$0, %eax (esc)
  \t.p2align\t4, 0x90 (esc)
  .LBB15_1:
  \taddl\t$3, %eax (esc)
  \tdecl\t%edi (esc)
  \ttestl\t%edi, %edi (esc)
  --
  _flags_sub_equal:
  \tmovq\t%rdi, %rax (esc)
  \tsubl\t%esi, %eax (esc)
  \tmovl\t$100, %ecx (esc)
  \ttestl\t%eax, %eax (esc)
  \tcmovel\t%ecx, %eax (esc)
  \tretq (esc)
