Code placement moves operations to the block that suits them: down to the one
side that wants them, together where two sides computed the same, and out of
loops. What orders against the state stays where it is.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --early-tail-duplication 0 --stop-after=x86.passes.x86_place_operations ${TESTDIR}/placement.ll
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  g = import generic
  x = import x86
  func @sink {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rsp, %4:x.rbx, %5:x.rbp, %6:x.r12, %7:x.r13, %8:x.r14, %9:x.r15):
      %10:state = g.any_state
      %11:x.eflags = x.TEST32rr %2:x.gr64<sub_32bit>, %2:x.gr64<sub_32bit>
      x.JCC_1 [$x.equal] %11:x.eflags
      > ^then %0
      > ^else %0
    ^then(%12:state):
      %13:x.gr64<sub_32bit> = x.LEA64_32r [(#0,#1,2)] %1:x.gr64, %1:x.gr64
      x.RET64
      > ^exit %12, %13, %3, %4, %5, %6, %7, %8, %9
    ^else(%14:state):
      x.RET64
      > ^exit %14, %2, %3, %4, %5, %6, %7, %8, %9
    ^exit(%15:state, %16:x.rax, %17:x.rsp, %18:x.rbx, %19:x.rbp, %20:x.r12, %21:x.r13, %22:x.r14, %23:x.r15):
  }
  func @common {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rdx, %4:x.rsp, %5:x.rbx, %6:x.rbp, %7:x.r12, %8:x.r13, %9:x.r14, %10:x.r15):
      %11:state = g.any_state
      %12:x.eflags = x.TEST8ri [1] %3:x.gr64<sub_8bit>
      %13:x.gr64<sub_32bit> = x.LEA64_32r [(#0,#1)] %1:x.gr64, %2:x.gr64
      x.JCC_1 [$x.not_equal] %12:x.eflags
      > ^then %0
      > ^else %0
    ^join(%14:state, %15:x.gr64):
      x.RET64
      > ^exit %14, %15, %4, %5, %6, %7, %8, %9, %10
    ^then(%16:state):
      %17:x.gr64<sub_32bit>, %18:x.eflags = x.XOR32ri [5] %13:x.gr64<sub_32bit>
      x.JMP_1
      > ^join %16, %17
    ^else(%19:state):
      %20:x.gr64<sub_32bit>, %21:x.eflags = x.XOR32ri [9] %13:x.gr64<sub_32bit>
      x.JMP_1
      > ^join %19, %20
    ^exit(%22:state, %23:x.rax, %24:x.rsp, %25:x.rbx, %26:x.rbp, %27:x.r12, %28:x.r13, %29:x.r14, %30:x.r15):
  }
  func @loop {
    ^entry(%0:state, %1:x.rdi, %2:x.rsp, %3:x.rbx, %4:x.rbp, %5:x.r12, %6:x.r13, %7:x.r14, %8:x.r15):
      %9:state = g.any_state
      %10:x.eflags = x.TEST32rr %1:x.gr64<sub_32bit>, %1:x.gr64<sub_32bit>
      %11:x.gr64<sub_32bit> = x.MOV32ri [0]
      x.JCC_1 [$x.less_equal] %10:x.eflags
      > ^entry_exit.0
      > ^preheader %0
    ^entry_exit.0:
      x.JMP_1
      > ^exit.0 %0, %11
    ^exit.0(%12:state, %13:x.gr64):
      x.RET64
      > ^exit %12, %13, %2, %3, %4, %5, %6, %7, %8
    ^preheader(%14:state):
      %15:x.gr64 = x.LEA64r [@table@RIPREL]
      x.JMP_1
      > ^body %14, %11, %11
    ^body.loopexit(%16:state):
      x.JMP_1
      > ^exit.0 %16, %22
    ^body(%17:state, %18:x.gr64, %19:x.gr64):
      %20:x.eflags = x.CMP32rr %1:x.gr64<sub_32bit>, %24:x.gr64<sub_32bit>
      %21:state, %22:x.gr64<sub_32bit>, %23:x.eflags = x.ADD32rm [(#2,#3,4)] %17:state, %19:x.gr64<sub_32bit>, %15:x.gr64, %25:x.gr64
      %24:x.gr64<sub_32bit> = x.LEA64_32r [1(#0)] %18:x.gr64
      %25:x.gr64<sub_32bit>, %26:x.eflags = x.AND32ri [15] %18:x.gr64<sub_32bit>
      x.JCC_1 [$x.equal] %20:x.eflags
      > ^body.loopexit %21
      > ^body_body
    ^body_body:
      x.JMP_1
      > ^body %21, %24, %22
    ^exit(%27:state, %28:x.rax, %29:x.rsp, %30:x.rbx, %31:x.rbp, %32:x.r12, %33:x.r13, %34:x.r14, %35:x.r15):
  }
  func @guarded {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rsp, %4:x.rbx, %5:x.rbp, %6:x.r12, %7:x.r13, %8:x.r14, %9:x.r15):
      %10:state = g.any_state
      %11:x.eflags = x.TEST32rr %2:x.gr64<sub_32bit>, %2:x.gr64<sub_32bit>
      x.JCC_1 [$x.equal] %11:x.eflags
      > ^skip %0
      > ^divide %0
    ^divide(%12:state):
      %13:x.rax<sub_32bit>, %14:x.rdx<sub_32bit> = x.CDQ %1:x.rax<sub_32bit>
      %15:state, %16:x.rax<sub_32bit>, %17:x.rdx<sub_32bit>, %18:x.eflags = x.IDIV32r %12:state, %13:x.rax<sub_32bit>, %14:x.rdx<sub_32bit>, %2:x.gr64<sub_32bit>
      x.RET64
      > ^exit %15, %17, %3, %4, %5, %6, %7, %8, %9
    ^skip(%19:state):
      %20:x.gr64<sub_32bit> = x.MOV32ri [0]
      x.RET64
      > ^exit %19, %20, %3, %4, %5, %6, %7, %8, %9
    ^exit(%21:state, %22:x.rax, %23:x.rsp, %24:x.rbx, %25:x.rbp, %26:x.r12, %27:x.r13, %28:x.r14, %29:x.r15):
  }
