Code placement moves operations to the block that suits them: down to the one
side that wants them, together where two sides computed the same, and out of
loops. What orders against the state stays where it is.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --early-tail-duplication 0 --stop-after=x86.passes.x86_place_operations ${TESTDIR}/placement.ll
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  func @sink {
    entry(%0:state, %1:$RDI, %2:$RSI, %3:$RSP, %4:$RBX, %5:$RBP, %6:$R12, %7:$R13, %8:$R14, %9:$R15) {
      %10:$EFLAGS = TEST32rr %2:GR64:sub_32bit, %2:GR64:sub_32bit
      %11:state = AnyState
      JCC_1 $CC.EQUAL | %10:$EFLAGS
      > then %0
      > else %0
    }
    then(%12:state) {
      %13:GR64:sub_32bit = LEA64_32r (#0,#1,2) | %1:GR64, %1:GR64
      RET64
      > exit %12, %13, %3, %4, %5, %6, %7, %8, %9
    }
    else(%14:state) {
      RET64
      > exit %14, %2, %3, %4, %5, %6, %7, %8, %9
    }
    exit(%15:state, %16:$RAX, %17:$RSP, %18:$RBX, %19:$RBP, %20:$R12, %21:$R13, %22:$R14, %23:$R15) {
    }
  }
  func @common {
    entry(%0:state, %1:$RDI, %2:$RSI, %3:$RDX, %4:$RSP, %5:$RBX, %6:$RBP, %7:$R12, %8:$R13, %9:$R14, %10:$R15) {
      %11:$EFLAGS = TEST8ri 1 | %3:GR64:sub_8bit
      %12:state = AnyState
      %13:GR64:sub_32bit = LEA64_32r (#0,#1) | %1:GR64, %2:GR64
      JCC_1 $CC.NOT_EQUAL | %11:$EFLAGS
      > then %0
      > else %0
    }
    join(%14:state, %15:GR64) {
      RET64
      > exit %14, %15, %4, %5, %6, %7, %8, %9, %10
    }
    then(%16:state) {
      %17:GR64:sub_32bit, %18:$EFLAGS = XOR32ri 5 | %13:GR64:sub_32bit
      JMP_1
      > join %16, %17
    }
    else(%19:state) {
      %20:GR64:sub_32bit, %21:$EFLAGS = XOR32ri 9 | %13:GR64:sub_32bit
      JMP_1
      > join %19, %20
    }
    exit(%22:state, %23:$RAX, %24:$RSP, %25:$RBX, %26:$RBP, %27:$R12, %28:$R13, %29:$R14, %30:$R15) {
    }
  }
  func @loop {
    entry(%0:state, %1:$RDI, %2:$RSP, %3:$RBX, %4:$RBP, %5:$R12, %6:$R13, %7:$R14, %8:$R15) {
      %9:$EFLAGS = TEST32rr %1:GR64:sub_32bit, %1:GR64:sub_32bit
      %10:state = AnyState
      %11:GR64:sub_32bit = MOV32ri 0
      JCC_1 $CC.LESS_EQUAL | %9:$EFLAGS
      > entry_exit.0
      > preheader %0
    }
    entry_exit.0 {
      JMP_1
      > exit.0 %0, %11
    }
    exit.0(%12:state, %13:GR64) {
      RET64
      > exit %12, %13, %2, %3, %4, %5, %6, %7, %8
    }
    preheader(%14:state) {
      %15:GR64 = LEA64r @table@RIPREL
      JMP_1
      > body %14, %11, %11
    }
    body.loopexit(%16:state) {
      JMP_1
      > exit.0 %16, %22
    }
    body(%17:state, %18:GR64, %19:GR64) {
      %20:$EFLAGS = CMP32rr %1:GR64:sub_32bit, %24:GR64:sub_32bit
      %21:state, %22:GR64:sub_32bit, %23:$EFLAGS = ADD32rm (#2,#3,4) | %17:state, %19:GR64:sub_32bit, %15:GR64, %25:GR64
      %24:GR64:sub_32bit = LEA64_32r 1(#0) | %18:GR64
      %25:GR64:sub_32bit, %26:$EFLAGS = AND32ri 15 | %18:GR64:sub_32bit
      JCC_1 $CC.EQUAL | %20:$EFLAGS
      > body.loopexit %21
      > body_body
    }
    body_body {
      JMP_1
      > body %21, %24, %22
    }
    exit(%27:state, %28:$RAX, %29:$RSP, %30:$RBX, %31:$RBP, %32:$R12, %33:$R13, %34:$R14, %35:$R15) {
    }
  }
  func @guarded {
    entry(%0:state, %1:$RDI, %2:$RSI, %3:$RSP, %4:$RBX, %5:$RBP, %6:$R12, %7:$R13, %8:$R14, %9:$R15) {
      %10:$EFLAGS = TEST32rr %2:GR64:sub_32bit, %2:GR64:sub_32bit
      %11:state = AnyState
      JCC_1 $CC.EQUAL | %10:$EFLAGS
      > skip %0
      > divide %0
    }
    divide(%12:state) {
      %13:$RAX:sub_32bit, %14:$RDX:sub_32bit = CDQ %1:$RAX:sub_32bit
      %15:state, %16:$RAX:sub_32bit, %17:$RDX:sub_32bit, %18:$EFLAGS = IDIV32r %12:state, %13:$RAX:sub_32bit, %14:$RDX:sub_32bit, %2:GR64:sub_32bit
      RET64
      > exit %15, %17, %3, %4, %5, %6, %7, %8, %9
    }
    skip(%19:state) {
      %20:GR64:sub_32bit = MOV32ri 0
      RET64
      > exit %19, %20, %3, %4, %5, %6, %7, %8, %9
    }
    exit(%21:state, %22:$RAX, %23:$RSP, %24:$RBX, %25:$RBP, %26:$R12, %27:$R13, %28:$R14, %29:$R15) {
    }
  }
