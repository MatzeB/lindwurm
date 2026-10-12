Signed i8 and i16 division and remainder by constants multiply by the
magic number of their own width in a 32-bit `imul` (x86/isel), and the
dividend's sign extension loads it.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o division.s ${TESTDIR}/narrow_division.ll
  $ sed -n '/^sdiv8_5:/,/retq/p;/^srem16_m7:/,/retq/p' division.s
  sdiv8_5:
  \tmovsbl\t(%rdi), %edi (esc)
  \timull\t$103, %edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$9, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  srem16_m7:
  \tmovswl\t(%rdi), %eax (esc)
  \timull\t$4294948571, %eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$17, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$4294967289, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  $ grep -cE '^[[:space:]](imulq|movslq)' division.s
  0
  [1]

For each divisor, keep the sign extension, magic multiplier, arithmetic shift,
and sign correction that makes division round toward zero. Remainders must
subtract quotient*divisor from the original dividend, including negative
constants and the near-limit 127/32767 cases.

  $ sed -n '/^sdiv.*:/,/^\.Lfunc_end/p; /^srem.*:/,/^\.Lfunc_end/p' division.s
  sdiv8_3:
  \tmovsbl\t(%rdi), %edi (esc)
  \timull\t$86, %edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$8, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  srem8_3:
  \tmovsbl\t(%rdi), %eax (esc)
  \timull\t$86, %eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$8, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$3, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  sdiv8_5:
  \tmovsbl\t(%rdi), %edi (esc)
  \timull\t$103, %edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$9, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  srem8_5:
  \tmovsbl\t(%rdi), %eax (esc)
  \timull\t$103, %eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$9, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$5, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  sdiv8_7:
  \tmovsbl\t(%rdi), %edi (esc)
  \timull\t$4294967187, %edi, %eax (esc)
  \tsarl\t$8, %eax (esc)
  \taddl\t%edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$2, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  srem8_7:
  \tmovsbl\t(%rdi), %eax (esc)
  \timull\t$4294967187, %eax, %ecx (esc)
  \tsarl\t$8, %ecx (esc)
  \taddl\t%eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$2, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$7, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  sdiv8_10:
  \tmovsbl\t(%rdi), %edi (esc)
  \timull\t$103, %edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$10, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end6:
  srem8_10:
  \tmovsbl\t(%rdi), %eax (esc)
  \timull\t$103, %eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$10, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$10, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end7:
  sdiv8_100:
  \tmovsbl\t(%rdi), %edi (esc)
  \timull\t$41, %edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$12, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end8:
  srem8_100:
  \tmovsbl\t(%rdi), %eax (esc)
  \timull\t$41, %eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$12, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$100, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end9:
  sdiv8_m3:
  \tmovsbl\t(%rdi), %edi (esc)
  \timull\t$85, %edi, %eax (esc)
  \tsarl\t$8, %eax (esc)
  \tsubl\t%edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$1, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end10:
  srem8_m3:
  \tmovsbl\t(%rdi), %eax (esc)
  \timull\t$85, %eax, %ecx (esc)
  \tsarl\t$8, %ecx (esc)
  \tsubl\t%eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$1, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$4294967293, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end11:
  sdiv8_m7:
  \tmovsbl\t(%rdi), %edi (esc)
  \timull\t$109, %edi, %eax (esc)
  \tsarl\t$8, %eax (esc)
  \tsubl\t%edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$2, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end12:
  srem8_m7:
  \tmovsbl\t(%rdi), %eax (esc)
  \timull\t$109, %eax, %ecx (esc)
  \tsarl\t$8, %ecx (esc)
  \tsubl\t%eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$2, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$4294967289, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end13:
  sdiv8_127:
  \tmovsbl\t(%rdi), %edi (esc)
  \timull\t$65, %edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$13, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end14:
  srem8_127:
  \tmovsbl\t(%rdi), %eax (esc)
  \timull\t$65, %eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$13, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$127, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end15:
  sdiv8_m127:
  \tmovsbl\t(%rdi), %edi (esc)
  \timull\t$4294967231, %edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$13, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end16:
  srem8_m127:
  \tmovsbl\t(%rdi), %eax (esc)
  \timull\t$4294967231, %eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$13, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$4294967169, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end17:
  sdiv16_3:
  \tmovswl\t(%rdi), %edi (esc)
  \timull\t$21846, %edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$16, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end18:
  srem16_3:
  \tmovswl\t(%rdi), %eax (esc)
  \timull\t$21846, %eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$16, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$3, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end19:
  sdiv16_7:
  \tmovswl\t(%rdi), %edi (esc)
  \timull\t$18725, %edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$17, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end20:
  srem16_7:
  \tmovswl\t(%rdi), %eax (esc)
  \timull\t$18725, %eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$17, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$7, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end21:
  sdiv16_10:
  \tmovswl\t(%rdi), %edi (esc)
  \timull\t$26215, %edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$18, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end22:
  srem16_10:
  \tmovswl\t(%rdi), %eax (esc)
  \timull\t$26215, %eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$18, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$10, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end23:
  sdiv16_255:
  \tmovswl\t(%rdi), %edi (esc)
  \timull\t$4294934657, %edi, %eax (esc)
  \tsarl\t$16, %eax (esc)
  \taddl\t%edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$7, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end24:
  srem16_255:
  \tmovswl\t(%rdi), %eax (esc)
  \timull\t$4294934657, %eax, %ecx (esc)
  \tsarl\t$16, %ecx (esc)
  \taddl\t%eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$7, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$255, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end25:
  sdiv16_1000:
  \tmovswl\t(%rdi), %edi (esc)
  \timull\t$4294935315, %edi, %eax (esc)
  \tsarl\t$16, %eax (esc)
  \taddl\t%edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$9, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end26:
  srem16_1000:
  \tmovswl\t(%rdi), %eax (esc)
  \timull\t$4294935315, %eax, %ecx (esc)
  \tsarl\t$16, %ecx (esc)
  \taddl\t%eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$9, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$1000, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end27:
  sdiv16_m5:
  \tmovswl\t(%rdi), %edi (esc)
  \timull\t$4294941081, %edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$17, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end28:
  srem16_m5:
  \tmovswl\t(%rdi), %eax (esc)
  \timull\t$4294941081, %eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$17, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$4294967291, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end29:
  sdiv16_m7:
  \tmovswl\t(%rdi), %edi (esc)
  \timull\t$4294948571, %edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$17, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end30:
  srem16_m7:
  \tmovswl\t(%rdi), %eax (esc)
  \timull\t$4294948571, %eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$17, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$4294967289, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end31:
  sdiv16_32767:
  \tmovswl\t(%rdi), %edi (esc)
  \timull\t$16385, %edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$29, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end32:
  srem16_32767:
  \tmovswl\t(%rdi), %eax (esc)
  \timull\t$16385, %eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$29, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$32767, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end33:
