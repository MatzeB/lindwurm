A comparison result read wider than a byte goes into a register zeroed in
front of the comparison, as LLVM's X86FixupSetCC does before allocation,
rather than `setcc` and `movzbl` (x86/setcc.py). A narrow load whose users
sign-extend it loads sign-extended (x86/isel).

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o widening.s ${TESTDIR}/condition_widening.ll
  $ grep -P '^\t|^[a-z_]+:' widening.s | grep -vP '^\t\.'
  shifted:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsete\t%al (esc)
  \tshlq\t$6, %rax (esc)
  \tretq (esc)
  negated:
  \txorl\t%eax, %eax (esc)
  \tcmpl\t$1, %edi (esc)
  \tadcl\t$-1, %eax (esc)
  \tretq (esc)
  two:
  \txorl\t%eax, %eax (esc)
  \tcmpl\t%esi, %edi (esc)
  \tsetl\t%al (esc)
  \txorl\t%ecx, %ecx (esc)
  \tcmpl\t%edx, %esi (esc)
  \tsetg\t%cl (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  in_loop:
  \txorl\t%eax, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tmovslq\t%eax, %rdx (esc)
  \txorl\t%r8d, %r8d (esc)
  \tcmpl\t$5, (%rdi,%rdx,4) (esc)
  \tsetg\t%r8b (esc)
  \taddl\t%r8d, %ecx (esc)
  \tincl\t%eax (esc)
  \tcmpl\t%eax, %esi (esc)
  \tjne\t.LBB3_1 (esc)
  \tmovq\t%rcx, %rax (esc)
  \tretq (esc)
  count_below_wide:
  \tmovswl\t(%rsi), %esi (esc)
  \txorl\t%eax, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tmovslq\t%eax, %r8 (esc)
  \txorl\t%r9d, %r9d (esc)
  \tcmpl\t%esi, (%rdi,%r8,4) (esc)
  \tsetl\t%r9b (esc)
  \taddl\t%r9d, %ecx (esc)
  \tincl\t%eax (esc)
  \tcmpl\t%edx, %eax (esc)
  \tjb\t.LBB4_1 (esc)
  \tmovw\t%si, (%rdi) (esc)
  \tmovq\t%rcx, %rax (esc)
  \tretq (esc)

The results agree with llc's build of the same functions:

  $ cg_test.py -o check.s ${TESTDIR}/condition_widening_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o widening widening.s check.s && ./widening
  > fi
  64
  0
  0
  -1
  2
  3
  2
  65534
