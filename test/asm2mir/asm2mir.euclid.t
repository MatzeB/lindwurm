Import the captured llc output for euclid.ll into verified SSA MIR.

  $ PYTHONPATH=${TESTDIR}/../.. python -m asm2mir ${TESTDIR}/asm2mir.euclid.s
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  x = import x86
  func @gcd scheduled registers_assigned {
    ^bb0(%0:state, %rdi:x.rdi, %rsi:x.rsi, %rsp:x.rsp, %rbx:x.rbx, %rbp:x.rbp, %r12:x.r12, %r13:x.r13, %r14:x.r14, %r15:x.r15):
      %eax:x.gr64<sub_32bit>[x.rax] = x.MOV32rr %rdi:x.gr64<sub_32bit>
      %flags:x.eflags = x.TEST32rr %rsi:x.gr64<sub_32bit>, %rsi:x.gr64<sub_32bit>
      x.JCC_1 $x.equal | %flags:x.eflags
      > ^bb2 %0, %eax
      > ^bb1 %0, %eax, %rsi
    ^bb1(%1:state, %rax:x.rax, %rsi.0:x.rsi):
      %eax.0:x.rax<sub_32bit>, %edx:x.rdx<sub_32bit> = x.CDQ %rax:x.rax<sub_32bit>
      %2:state, %eax.1:x.rax<sub_32bit>, %edx.0:x.rdx<sub_32bit>, %flags.0:x.eflags = x.IDIV32r %1:state, %eax.0:x.rax<sub_32bit>, %edx:x.rdx<sub_32bit>, %rsi.0:x.gr64<sub_32bit>
      %eax.2:x.gr64<sub_32bit>[x.rax] = x.MOV32rr %rsi.0:x.gr64<sub_32bit>
      %esi:x.gr64<sub_32bit>[x.rsi] = x.MOV32rr %edx.0:x.gr64<sub_32bit>
      %flags.1:x.eflags = x.TEST32rr %esi:x.gr64<sub_32bit>, %esi:x.gr64<sub_32bit>
      x.JCC_1 $x.not_equal | %flags.1:x.eflags
      > ^bb1 %2, %eax.2, %esi
      > ^bb2 %2, %eax.2
    ^bb2(%3:state, %rax.0:x.rax):
      x.RET64
      > ^exit %3, %rax.0, %rsp, %rbx, %rbp, %r12, %r13, %r14, %r15
    ^exit(%4:state, %rax.1:x.rax, %rsp.0:x.rsp, %rbx.0:x.rbx, %rbp.0:x.rbp, %r12.0:x.r12, %r13.0:x.r13, %r14.0:x.r14, %r15.0:x.r15):
  }
