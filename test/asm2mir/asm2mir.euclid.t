Import the captured llc output for euclid.ll into verified SSA MIR.

  $ PYTHONPATH=${TESTDIR}/../.. python -m asm2mir ${TESTDIR}/asm2mir.euclid.s
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  func @gcd scheduled registers_assigned {
    bb0(%0:state, %rdi:$RDI, %rsi:$RSI, %rsp:$RSP, %rbx:$RBX, %rbp:$RBP, %r12:$R12, %r13:$R13, %r14:$R14, %r15:$R15) {
      %eax:GR64[$RAX]:sub_32bit = MOV32rr %rdi:GR64:sub_32bit
      %flags:$EFLAGS = TEST32rr %rsi:GR64:sub_32bit, %rsi:GR64:sub_32bit
      JCC_1 $CC.EQUAL | %flags:$EFLAGS
      > bb2 %0, %eax
      > bb1 %0, %eax, %rsi
    }
    bb1(%1:state, %rax:$RAX, %rsi.0:$RSI) {
      %eax.0:$RAX:sub_32bit, %edx:$RDX:sub_32bit = CDQ %rax:$RAX:sub_32bit
      %2:state, %eax.1:$RAX:sub_32bit, %edx.0:$RDX:sub_32bit, %flags.0:$EFLAGS = IDIV32r %1:state, %eax.0:$RAX:sub_32bit, %edx:$RDX:sub_32bit, %rsi.0:GR64:sub_32bit
      %eax.2:GR64[$RAX]:sub_32bit = MOV32rr %rsi.0:GR64:sub_32bit
      %esi:GR64[$RSI]:sub_32bit = MOV32rr %edx.0:GR64:sub_32bit
      %flags.1:$EFLAGS = TEST32rr %esi:GR64:sub_32bit, %esi:GR64:sub_32bit
      JCC_1 $CC.NOT_EQUAL | %flags.1:$EFLAGS
      > bb1 %2, %eax.2, %esi
      > bb2 %2, %eax.2
    }
    bb2(%3:state, %rax.0:$RAX) {
      RET64
      > exit %3, %rax.0, %rsp, %rbx, %rbp, %r12, %r13, %r14, %r15
    }
    exit(%4:state, %rax.1:$RAX, %rsp.0:$RSP, %rbx.0:$RBX, %rbp.0:$RBP, %r12.0:$R12, %r13.0:$R13, %r14.0:$R14, %r15.0:$R15) {
    }
  }
