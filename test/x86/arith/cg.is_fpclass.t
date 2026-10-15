`llvm.is.fpclass` tests the bits of its operand (isel/expand.py, as LLVM's
expandIS_FPCLASS()): the magnitude against the patterns that bound zero, the
subnormals, the normals, infinity and the NaNs, a quiet NaN from the quiet
bit on, and the sign bit where a class is asked for one sign only. Checked
against llc's results for twenty masks on zeros, subnormals, normals,
infinities and both kinds of NaN, in both precisions.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o fpclass.s ${TESTDIR}/is_fpclass.ll
  $ grep -vE '^\s*\.(text|globl|p2align|type|size|section)|^\.Lfunc_end' fpclass.s
  inf_or_zero:
  \tmovq\t%xmm0, %rax (esc)
  \tmovabsq\t$9223372036854775807, %rcx (esc)
  \txorl\t%edx, %edx (esc)
  \tandq\t%rcx, %rax (esc)
  \tsete\t%dl (esc)
  \tmovabsq\t$9218868437227405312, %rcx (esc)
  \tcmpq\t%rcx, %rax (esc)
  \tmovl\t$0, %eax (esc)
  \tsete\t%al (esc)
  \torl\t%edx, %eax (esc)
  \tretq (esc)
  not_positive:
  \tmovq\t%xmm0, %rax (esc)
  \tmovabsq\t$9223372036854775807, %rcx (esc)
  \txorl\t%edx, %edx (esc)
  \tandq\t%rax, %rcx (esc)
  \tsete\t%dl (esc)
  \tmovabsq\t$9218868437227405312, %rsi (esc)
  \txorl\t%edi, %edi (esc)
  \txorl\t%r8d, %r8d (esc)
  \tcmpq\t%rsi, %rcx (esc)
  \tseta\t%dil (esc)
  \tsete\t%r8b (esc)
  \torl\t%r8d, %edi (esc)
  \tmovabsq\t$4503599627370496, %rsi (esc)
  \tmovq\t%rcx, %r8 (esc)
  \tsubq\t%rsi, %r8 (esc)
  \tmovabsq\t$9214364837600034816, %rsi (esc)
  \txorl\t%r9d, %r9d (esc)
  \tcmpq\t%rsi, %r8 (esc)
  \tsetb\t%r9b (esc)
  \txorl\t%esi, %esi (esc)
  \ttestq\t%rax, %rax (esc)
  \tsets\t%sil (esc)
  \tandl\t%esi, %r9d (esc)
  \tmovq\t%rdi, %rax (esc)
  \torl\t%r9d, %eax (esc)
  \tdecq\t%rcx (esc)
  \tmovabsq\t$4503599627370495, %rdi (esc)
  \txorl\t%r8d, %r8d (esc)
  \tcmpq\t%rdi, %rcx (esc)
  \tsetb\t%r8b (esc)
  \tandl\t%esi, %r8d (esc)
  \torl\t%r8d, %eax (esc)
  \torl\t%edx, %eax (esc)
  \tretq (esc)
  positive_zero:
  \tmovd\t%xmm0, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \ttestl\t$2147483647, %eax (esc)
  \tsete\t%cl (esc)
  \txorl\t%edx, %edx (esc)
  \ttestl\t%eax, %eax (esc)
  \tsetns\t%dl (esc)
  \tmovq\t%rcx, %rax (esc)
  \tandl\t%edx, %eax (esc)
  \tretq (esc)
  signaling_nan:
  \tmovd\t%xmm0, %eax (esc)
  \tandl\t$2147483647, %eax (esc)
  \tsubl\t$2139095041, %eax (esc)
  \tcmpl\t$4194303, %eax (esc)
  \tsetb\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  \tretq (esc)
