Record function names, branch labels and immediate values as well as the
condition codes. The chosen base and scaled 0/1 must yield the two original
constants; float_less includes unordered inputs in its false arm.

Selects between two integer constants become arithmetic on the condition
in the generic rewrite (isel/constant_selects.py): `setcc` for a zero or
one, a shift or LEA for a power of two or a cheap factor, `adc`/`sbb` where
the comparison leaves its result in the carry. Only `big`, whose difference
is no cheap multiple, `no_form` and `loaded_kept` keep a cmov.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o selects.s ${TESTDIR}/constant_selects.ll
  $ sed -n '/^[a-z].*:/,/^\.Lfunc_end/p' selects.s
  one_zero:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetl\t%al (esc)
  \tretq (esc)
  .Lfunc_end0:
  one_zero_eq:
  \txorl\t%eax, %eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tsete\t%al (esc)
  \tretq (esc)
  .Lfunc_end1:
  zero_one:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetge\t%al (esc)
  \tretq (esc)
  .Lfunc_end2:
  zero_one_eq:
  \txorl\t%eax, %eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tsetne\t%al (esc)
  \tretq (esc)
  .Lfunc_end3:
  minus_one_zero:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetge\t%al (esc)
  \tdecq\t%rax (esc)
  \tretq (esc)
  .Lfunc_end4:
  minus_one_zero_eq:
  \tcmpl\t$1, %edi (esc)
  \tmovq\t$-1, %rax (esc)
  \tsbbl\t$-1, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  zero_minus_one:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetl\t%al (esc)
  \tdecq\t%rax (esc)
  \tretq (esc)
  .Lfunc_end6:
  zero_minus_one_eq:
  \tcmpl\t$1, %edi (esc)
  \tmovq\t$-1, %rax (esc)
  \tadcl\t$0, %eax (esc)
  \tretq (esc)
  .Lfunc_end7:
  plus_one:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetl\t%al (esc)
  \taddq\t$42, %rax (esc)
  \tretq (esc)
  .Lfunc_end8:
  plus_one_eq:
  \tcmpl\t$1, %edi (esc)
  \tmovl\t$42, %eax (esc)
  \tadcl\t$0, %eax (esc)
  \tretq (esc)
  .Lfunc_end9:
  minus_one:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetge\t%al (esc)
  \taddq\t$41, %rax (esc)
  \tretq (esc)
  .Lfunc_end10:
  minus_one_eq:
  \tcmpl\t$1, %edi (esc)
  \tmovl\t$41, %eax (esc)
  \tsbbl\t$-1, %eax (esc)
  \tretq (esc)
  .Lfunc_end11:
  pow2_zero:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetl\t%al (esc)
  \tshlq\t$4, %rax (esc)
  \tretq (esc)
  .Lfunc_end12:
  pow2_zero_eq:
  \txorl\t%eax, %eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tsete\t%al (esc)
  \tshll\t$4, %eax (esc)
  \tretq (esc)
  .Lfunc_end13:
  zero_pow2:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetge\t%al (esc)
  \tshlq\t$4, %rax (esc)
  \tretq (esc)
  .Lfunc_end14:
  zero_pow2_eq:
  \txorl\t%eax, %eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tsetne\t%al (esc)
  \tshll\t$4, %eax (esc)
  \tretq (esc)
  .Lfunc_end15:
  diff_pow2:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetge\t%al (esc)
  \tshlq\t$20, %rax (esc)
  \taddq\t$8388608, %rax (esc)
  \tretq (esc)
  .Lfunc_end16:
  diff_pow2_eq:
  \txorl\t%eax, %eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tsetne\t%al (esc)
  \tshll\t$20, %eax (esc)
  \taddl\t$8388608, %eax (esc)
  \tretq (esc)
  .Lfunc_end17:
  diff_8:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetl\t%al (esc)
  \tleaq\t42(,%rax,8), %rax (esc)
  \tretq (esc)
  .Lfunc_end18:
  diff_8_eq:
  \txorl\t%eax, %eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tsete\t%al (esc)
  \tleal\t42(,%rax,8), %eax (esc)
  \tretq (esc)
  .Lfunc_end19:
  diff_3:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetl\t%al (esc)
  \tleaq\t42(%rax,%rax,2), %rax (esc)
  \tretq (esc)
  .Lfunc_end20:
  diff_3_eq:
  \txorl\t%eax, %eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tsete\t%al (esc)
  \tleal\t42(%rax,%rax,2), %eax (esc)
  \tretq (esc)
  .Lfunc_end21:
  diff_5_neg:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetge\t%al (esc)
  \tleaq\t37(%rax,%rax,4), %rax (esc)
  \tretq (esc)
  .Lfunc_end22:
  diff_5_neg_eq:
  \txorl\t%eax, %eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tsetne\t%al (esc)
  \tleal\t37(%rax,%rax,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end23:
  diff_45:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetl\t%al (esc)
  \tleaq\t(%rax,%rax,8), %rax (esc)
  \tleaq\t42(%rax,%rax,4), %rax (esc)
  \tretq (esc)
  .Lfunc_end24:
  diff_45_eq:
  \txorl\t%eax, %eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tsete\t%al (esc)
  \tleal\t(%rax,%rax,8), %eax (esc)
  \tleal\t42(%rax,%rax,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end25:
  other:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetl\t%al (esc)
  \tshlq\t$7, %rax (esc)
  \taddq\t$3, %rax (esc)
  \tretq (esc)
  .Lfunc_end26:
  other_eq:
  \txorl\t%eax, %eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tsete\t%al (esc)
  \tshll\t$7, %eax (esc)
  \taddl\t$3, %eax (esc)
  \tretq (esc)
  .Lfunc_end27:
  big:
  \tcmpq\t%rsi, %rdi (esc)
  \tmovabsq\t$9223372036854775808, %rax (esc)
  \tmovl\t$4, %ecx (esc)
  \tcmovlq\t%rcx, %rax (esc)
  \tretq (esc)
  .Lfunc_end28:
  big_eq:
  \txorl\t%eax, %eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tsetne\t%al (esc)
  \tleal\t4(%rax,%rax,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end29:
  no_form:
  \tcmpq\t%rsi, %rdi (esc)
  \tmovl\t$100, %eax (esc)
  \tmovl\t$7, %ecx (esc)
  \tcmovlq\t%rcx, %rax (esc)
  \tretq (esc)
  .Lfunc_end30:
  no_form_eq:
  \ttestl\t%edi, %edi (esc)
  \tmovl\t$100, %eax (esc)
  \tmovl\t$7, %ecx (esc)
  \tcmovel\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end31:
  below:
  \tcmpq\t%rsi, %rdi (esc)
  \tmovq\t$-1, %rax (esc)
  \tsbbq\t$-1, %rax (esc)
  \tretq (esc)
  .Lfunc_end32:
  above_plus:
  \tcmpq\t%rdi, %rsi (esc)
  \tmovl\t$9, %eax (esc)
  \tsbbq\t$-1, %rax (esc)
  \tretq (esc)
  .Lfunc_end33:
  nonzero:
  \tcmpq\t$1, %rdi (esc)
  \tmovq\t$-1, %rax (esc)
  \tadcq\t$0, %rax (esc)
  \tretq (esc)
  .Lfunc_end34:
  float_less:
  \txorl\t%eax, %eax (esc)
  \tucomisd\t%xmm0, %xmm1 (esc)
  \tsetbe\t%al (esc)
  \tleaq\t2(,%rax,8), %rax (esc)
  \tretq (esc)
  .Lfunc_end35:
  loaded:
  \tmovzbl\t(%rdi), %eax (esc)
  \tandl\t$1, %eax (esc)
  \tnegq\t%rax (esc)
  \tretq (esc)
  .Lfunc_end36:
  loaded_kept:
  \tmovzbl\t(%rdi), %edi (esc)
  \ttestb\t%dil, %dil (esc)
  \tmovl\t$48, %eax (esc)
  \tmovl\t$32, %ecx (esc)
  \tcmovneq\t%rcx, %rax (esc)
  \tretq (esc)
  .Lfunc_end37:
  shared:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetl\t(%rdx) (esc)
  \tsetge\t%al (esc)
  \tshlq\t$4, %rax (esc)
  \taddq\t$32, %rax (esc)
  \tretq (esc)
  .Lfunc_end38:
  narrow:
  \txorl\t%eax, %eax (esc)
  \tcmpb\t$3, %dil (esc)
  \tsetg\t%al (esc)
  \taddl\t$127, %eax (esc)
  \tretq (esc)
  .Lfunc_end39:
  at_least_one:
  \tcmpq\t$1, %rdi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tadcq\t$0, %rax (esc)
  \taddq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end40:
  not_negative:
  \tmovq\t%rdi, %rax (esc)
  \tsarl\t$31, %eax (esc)
  \tnotl\t%eax (esc)
  \tandl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end41:
  not_positive:
  \tmovq\t%rdi, %rax (esc)
  \tsarl\t$31, %eax (esc)
  \tandl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end42:
