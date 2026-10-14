Code placement moves operations to the block that suits them: down to the one
side that wants them, together where two sides computed the same, and out of
loops. What orders against the state stays where it is.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --early-tail-duplication 0 --stop-after=x86.passes.x86_place_operations ${TESTDIR}/placement.ll
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  x = import x86
  func @sink {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rsp, %4:x.rbx, %5:x.rbp, %6:x.r12, %7:x.r13, %8:x.r14, %9:x.r15):
      %10:x.eflags = x.TEST32rr %2:x.gr64<sub_32bit>, %2:x.gr64<sub_32bit>
      x.JCC_1 [$x.equal] %10:x.eflags
      > ^then %0
      > ^else %0
    ^then(%11:state):
      %12:x.gr64<sub_32bit> = x.LEA64_32r [(#0,#1,2)] %1:x.gr64, %1:x.gr64
      x.RET64
      > ^exit %11, %12, %3, %4, %5, %6, %7, %8, %9
    ^else(%13:state):
      x.RET64
      > ^exit %13, %2, %3, %4, %5, %6, %7, %8, %9
    ^exit(%14:state, %15:x.rax, %16:x.rsp, %17:x.rbx, %18:x.rbp, %19:x.r12, %20:x.r13, %21:x.r14, %22:x.r15):
  }
  func @common {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rdx, %4:x.rsp, %5:x.rbx, %6:x.rbp, %7:x.r12, %8:x.r13, %9:x.r14, %10:x.r15):
      %11:x.eflags = x.TEST8ri [1] %3:x.gr64<sub_8bit>
      %12:x.gr64<sub_32bit> = x.LEA64_32r [(#0,#1)] %1:x.gr64, %2:x.gr64
      x.JCC_1 [$x.not_equal] %11:x.eflags
      > ^then %0
      > ^else %0
    ^join(%13:state, %14:x.gr64):
      x.RET64
      > ^exit %13, %14, %4, %5, %6, %7, %8, %9, %10
    ^then(%15:state):
      %16:x.gr64<sub_32bit>, %17:x.eflags = x.XOR32ri [5] %12:x.gr64<sub_32bit>
      x.JMP_1
      > ^join %15, %16
    ^else(%18:state):
      %19:x.gr64<sub_32bit>, %20:x.eflags = x.XOR32ri [9] %12:x.gr64<sub_32bit>
      x.JMP_1
      > ^join %18, %19
    ^exit(%21:state, %22:x.rax, %23:x.rsp, %24:x.rbx, %25:x.rbp, %26:x.r12, %27:x.r13, %28:x.r14, %29:x.r15):
  }
  func @loop {
    ^entry(%0:state, %1:x.rdi, %2:x.rsp, %3:x.rbx, %4:x.rbp, %5:x.r12, %6:x.r13, %7:x.r14, %8:x.r15):
      %9:x.eflags = x.TEST32rr %1:x.gr64<sub_32bit>, %1:x.gr64<sub_32bit>
      %10:x.gr64<sub_32bit> = x.MOV32ri [0]
      x.JCC_1 [$x.less_equal] %9:x.eflags
      > ^entry_exit.0
      > ^preheader %0
    ^entry_exit.0:
      x.JMP_1
      > ^exit.0 %0, %10
    ^exit.0(%11:state, %12:x.gr64):
      x.RET64
      > ^exit %11, %12, %2, %3, %4, %5, %6, %7, %8
    ^preheader(%13:state):
      %14:x.gr64 = x.LEA64r [@table@RIPREL]
      x.JMP_1
      > ^body %13, %10, %10
    ^body.loopexit(%15:state):
      x.JMP_1
      > ^exit.0 %15, %21
    ^body(%16:state, %17:x.gr64, %18:x.gr64):
      %19:x.eflags = x.CMP32rr %1:x.gr64<sub_32bit>, %23:x.gr64<sub_32bit>
      %20:state, %21:x.gr64<sub_32bit>, %22:x.eflags = x.ADD32rm [(#2,#3,4)] %16:state, %18:x.gr64<sub_32bit>, %14:x.gr64, %24:x.gr64
      %23:x.gr64<sub_32bit> = x.LEA64_32r [1(#0)] %17:x.gr64
      %24:x.gr64<sub_32bit>, %25:x.eflags = x.AND32ri [15] %17:x.gr64<sub_32bit>
      x.JCC_1 [$x.equal] %19:x.eflags
      > ^body.loopexit %20
      > ^body_body
    ^body_body:
      x.JMP_1
      > ^body %20, %23, %21
    ^exit(%26:state, %27:x.rax, %28:x.rsp, %29:x.rbx, %30:x.rbp, %31:x.r12, %32:x.r13, %33:x.r14, %34:x.r15):
  }
  func @guarded {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rsp, %4:x.rbx, %5:x.rbp, %6:x.r12, %7:x.r13, %8:x.r14, %9:x.r15):
      %10:x.eflags = x.TEST32rr %2:x.gr64<sub_32bit>, %2:x.gr64<sub_32bit>
      x.JCC_1 [$x.equal] %10:x.eflags
      > ^skip %0
      > ^divide %0
    ^divide(%11:state):
      %12:x.rax<sub_32bit>, %13:x.rdx<sub_32bit> = x.CDQ %1:x.rax<sub_32bit>
      %14:state, %15:x.rax<sub_32bit>, %16:x.rdx<sub_32bit>, %17:x.eflags = x.IDIV32r %11:state, %12:x.rax<sub_32bit>, %13:x.rdx<sub_32bit>, %2:x.gr64<sub_32bit>
      x.RET64
      > ^exit %14, %16, %3, %4, %5, %6, %7, %8, %9
    ^skip(%18:state):
      %19:x.gr64<sub_32bit> = x.MOV32ri [0]
      x.RET64
      > ^exit %18, %19, %3, %4, %5, %6, %7, %8, %9
    ^exit(%20:state, %21:x.rax, %22:x.rsp, %23:x.rbx, %24:x.rbp, %25:x.r12, %26:x.r13, %27:x.r14, %28:x.r15):
  }
