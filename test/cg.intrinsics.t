  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/intrinsics.ll
  .text
  .globl\tclz64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tclz64,@function (esc)
  clz64:
  \tmovl\t$127, %eax (esc)
  \tbsrq\t%rdi, %rax (esc)
  \txorq\t$63, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tclz64, .Lfunc_end0-clz64 (esc)
  .text
  .globl\tclz64p (esc)
  .p2align\t4, 0x90 (esc)
  .type\tclz64p,@function (esc)
  clz64p:
  \tbsrq\t%rdi, %rax (esc)
  \txorq\t$63, %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tclz64p, .Lfunc_end1-clz64p (esc)
  .text
  .globl\tclz32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tclz32,@function (esc)
  clz32:
  \tmovl\t$63, %eax (esc)
  \tbsrl\t%edi, %eax (esc)
  \txorl\t$31, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tclz32, .Lfunc_end2-clz32 (esc)
  .text
  .globl\tclz16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tclz16,@function (esc)
  clz16:
  \tmovl\t$31, %eax (esc)
  \tbsrw\t%di, %ax (esc)
  \txorl\t$15, %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tclz16, .Lfunc_end3-clz16 (esc)
  .text
  .globl\tclz8 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tclz8,@function (esc)
  clz8:
  \tmovzbl\t%dil, %edi (esc)
  \tmovl\t$15, %eax (esc)
  \tbsrl\t%edi, %eax (esc)
  \txorl\t$7, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tclz8, .Lfunc_end4-clz8 (esc)
  .text
  .globl\tclz8p (esc)
  .p2align\t4, 0x90 (esc)
  .type\tclz8p,@function (esc)
  clz8p:
  \tmovzbl\t%dil, %edi (esc)
  \tbsrl\t%edi, %eax (esc)
  \txorl\t$7, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tclz8p, .Lfunc_end5-clz8p (esc)
  .text
  .globl\tctz64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tctz64,@function (esc)
  ctz64:
  \tmovl\t$64, %eax (esc)
  \tbsfq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\tctz64, .Lfunc_end6-ctz64 (esc)
  .text
  .globl\tctz64p (esc)
  .p2align\t4, 0x90 (esc)
  .type\tctz64p,@function (esc)
  ctz64p:
  \tbsfq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end7:
  .size\tctz64p, .Lfunc_end7-ctz64p (esc)
  .text
  .globl\tctz16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tctz16,@function (esc)
  ctz16:
  \torl\t$65536, %edi (esc)
  \tbsfl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end8:
  .size\tctz16, .Lfunc_end8-ctz16 (esc)
  .text
  .globl\tctz8 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tctz8,@function (esc)
  ctz8:
  \torl\t$256, %edi (esc)
  \tbsfl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end9:
  .size\tctz8, .Lfunc_end9-ctz8 (esc)
  .text
  .globl\tbswap16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbswap16,@function (esc)
  bswap16:
  \tmovq\t%rdi, %rax (esc)
  \trolw\t$8, %ax (esc)
  \tretq (esc)
  .Lfunc_end10:
  .size\tbswap16, .Lfunc_end10-bswap16 (esc)
  .text
  .globl\tbswap64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbswap64,@function (esc)
  bswap64:
  \tmovq\t%rdi, %rax (esc)
  \tbswapq\t%rax (esc)
  \tretq (esc)
  .Lfunc_end11:
  .size\tbswap64, .Lfunc_end11-bswap64 (esc)
  .text
  .globl\tumulo2 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tumulo2,@function (esc)
  umulo2:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rdi, %rax (esc)
  \tmovq\t%rdx, (%rsp) (esc)
  \tmulq\t%rsi (esc)
  \tmovq\t(%rsp), %rcx (esc)
  \tmovq\t%rax, (%rcx) (esc)
  \tseto\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end12:
  .size\tumulo2, .Lfunc_end12-umulo2 (esc)
  .text
  .globl\tsmulo32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsmulo32,@function (esc)
  smulo32:
  \timull\t%esi, %edi (esc)
  \tmovl\t%edi, (%rdx) (esc)
  \tseto\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  \tretq (esc)
  .Lfunc_end13:
  .size\tsmulo32, .Lfunc_end13-smulo32 (esc)
  .text
  .globl\tuaddo8 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tuaddo8,@function (esc)
  uaddo8:
  \taddb\t%sil, %dil (esc)
  \tmovb\t%dil, (%rdx) (esc)
  \tsetb\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  \tretq (esc)
  .Lfunc_end14:
  .size\tuaddo8, .Lfunc_end14-uaddo8 (esc)
  .text
  .globl\tcall_floor (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcall_floor,@function (esc)
  call_floor:
  \tsubq\t$8, %rsp (esc)
  \tcallq\tfloor@PLT (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end15:
  .size\tcall_floor, .Lfunc_end15-call_floor (esc)
  .text
  .globl\ttrap (esc)
  .p2align\t4, 0x90 (esc)
  .type\ttrap,@function (esc)
  trap:
  \tud2 (esc)
  .Lfunc_end16:
  .size\ttrap, .Lfunc_end16-trap (esc)
  .text
  .globl\tcall_floorf (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcall_floorf,@function (esc)
  call_floorf:
  \tsubq\t$8, %rsp (esc)
  \tcallq\tfloorf@PLT (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end17:
  .size\tcall_floorf, .Lfunc_end17-call_floorf (esc)
  .text
  .globl\tcall_pow (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcall_pow,@function (esc)
  call_pow:
  \tsubq\t$8, %rsp (esc)
  \tcallq\tpow@PLT (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end18:
  .size\tcall_pow, .Lfunc_end18-call_pow (esc)
  .text
  .globl\tinv (esc)
  .p2align\t4, 0x90 (esc)
  .type\tinv,@function (esc)
  inv:
  \tmovl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end19:
  .size\tinv, .Lfunc_end19-inv (esc)
  .text
  .globl\tbitreverse8 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbitreverse8,@function (esc)
  bitreverse8:
  \tmovq\t%rdi, %rax (esc)
  \tandl\t$15, %eax (esc)
  \tshll\t$4, %eax (esc)
  \tshrl\t$4, %edi (esc)
  \tandl\t$15, %edi (esc)
  \torl\t%edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tandl\t$51, %ecx (esc)
  \tshll\t$2, %ecx (esc)
  \tshrl\t$2, %eax (esc)
  \tandl\t$51, %eax (esc)
  \torl\t%ecx, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tandl\t$85, %ecx (esc)
  \tshll\t$1, %ecx (esc)
  \tshrl\t$1, %eax (esc)
  \tandl\t$85, %eax (esc)
  \torl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end20:
  .size\tbitreverse8, .Lfunc_end20-bitreverse8 (esc)
  .text
  .globl\tbitreverse16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbitreverse16,@function (esc)
  bitreverse16:
  \tmovq\t%rdi, %rax (esc)
  \trolw\t$8, %ax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tandl\t$3855, %ecx (esc)
  \tshll\t$4, %ecx (esc)
  \tshrl\t$4, %eax (esc)
  \tandl\t$3855, %eax (esc)
  \torl\t%ecx, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tandl\t$13107, %ecx (esc)
  \tshll\t$2, %ecx (esc)
  \tshrl\t$2, %eax (esc)
  \tandl\t$13107, %eax (esc)
  \torl\t%ecx, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tandl\t$21845, %ecx (esc)
  \tshll\t$1, %ecx (esc)
  \tshrl\t$1, %eax (esc)
  \tandl\t$21845, %eax (esc)
  \torl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end21:
  .size\tbitreverse16, .Lfunc_end21-bitreverse16 (esc)
  .text
  .globl\tbitreverse32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbitreverse32,@function (esc)
  bitreverse32:
  \tmovq\t%rdi, %rax (esc)
  \tbswapl\t%eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tandl\t$252645135, %ecx (esc)
  \tshll\t$4, %ecx (esc)
  \tshrl\t$4, %eax (esc)
  \tandl\t$252645135, %eax (esc)
  \torl\t%ecx, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tandl\t$858993459, %ecx (esc)
  \tshll\t$2, %ecx (esc)
  \tshrl\t$2, %eax (esc)
  \tandl\t$858993459, %eax (esc)
  \torl\t%ecx, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tandl\t$1431655765, %ecx (esc)
  \tshll\t$1, %ecx (esc)
  \tshrl\t$1, %eax (esc)
  \tandl\t$1431655765, %eax (esc)
  \torl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end22:
  .size\tbitreverse32, .Lfunc_end22-bitreverse32 (esc)
  .text
  .globl\tbitreverse64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbitreverse64,@function (esc)
  bitreverse64:
  \tmovq\t%rdi, %rax (esc)
  \tbswapq\t%rax (esc)
  \tmovabsq\t$1085102592571150095, %rcx (esc)
  \tmovq\t%rax, %rdx (esc)
  \tandq\t%rcx, %rdx (esc)
  \tshlq\t$4, %rdx (esc)
  \tshrq\t$4, %rax (esc)
  \tandq\t%rcx, %rax (esc)
  \torq\t%rax, %rdx (esc)
  \tmovabsq\t$3689348814741910323, %rax (esc)
  \tmovq\t%rdx, %rcx (esc)
  \tandq\t%rax, %rcx (esc)
  \tshlq\t$2, %rcx (esc)
  \tshrq\t$2, %rdx (esc)
  \tandq\t%rax, %rdx (esc)
  \tmovq\t%rcx, %rax (esc)
  \torq\t%rdx, %rax (esc)
  \tmovabsq\t$6148914691236517205, %rcx (esc)
  \tmovq\t%rax, %rdx (esc)
  \tandq\t%rcx, %rdx (esc)
  \tshlq\t$1, %rdx (esc)
  \tshrq\t$1, %rax (esc)
  \tandq\t%rcx, %rax (esc)
  \torq\t%rax, %rdx (esc)
  \tmovq\t%rdx, %rax (esc)
  \tretq (esc)
  .Lfunc_end23:
  .size\tbitreverse64, .Lfunc_end23-bitreverse64 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
