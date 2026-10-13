A hand-written MIR file, run through passes on its own.

  $ PATH=${TESTDIR}/../..:$PATH

Read and check it, without running anything:

  $ cg_test.py ${TESTDIR}/schedule.mir
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  func @example {
    entry(%0:state, %1:$RDI, %2:$RSI, %3:$RSP, %4:$RBX, %5:$RBP, %6:$R12, %7:$R13, %8:$R14, %9:$R15) {
      %10:state = AnyState
      %11:state, %12:GR64:sub_32bit = MOV32rm (#1,#2,4) | %0:state, %1:GR64, %2:GR64
      %13:GR64:sub_32bit, %14:$EFLAGS = ADD32ri 7 | %12:GR64:sub_32bit
      RET64
      > exit %11, %13, %3, %4, %5, %6, %7, %8, %9
    }
    exit(%15:state, %16:$RAX, %17:$RSP, %18:$RBX, %19:$RBP, %20:$R12, %21:$R13, %22:$R14, %23:$R15) {
    }
  }

Scheduling sinks the AnyState past the load that has a real state to hang off,
and allocation then honours the tie between ADD32ri's operand and its result:

  $ cg_test.py --run-pass=schedule,regalloc ${TESTDIR}/schedule.mir
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  func @example scheduled registers_assigned {
    entry(%0:state, %1:$RDI, %2:$RSI, %3:$RSP, %4:$RBX, %5:$RBP, %6:$R12, %7:$R13, %8:$R14, %9:$R15) {
      %10:state = AnyState
      %11:state, %12:GR64[$RAX]:sub_32bit = MOV32rm (#1,#2,4) | %0:state, %1:GR64, %2:GR64
      %13:GR64[$RAX]:sub_32bit, %14:$EFLAGS = ADD32ri 7 | %12:GR64:sub_32bit
      RET64
      > exit %11, %13, %3, %4, %5, %6, %7, %8, %9
    }
    exit(%15:state, %16:$RAX, %17:$RSP, %18:$RBX, %19:$RBP, %20:$R12, %21:$R13, %22:$R14, %23:$R15) {
    }
  }

An unknown pass is refused rather than ignored:

  $ cg_test.py --run-pass=nonesuch ${TESTDIR}/schedule.mir 2>&1 | tail -1
  cg_test.py: error: argument --run-pass: unknown pass 'nonesuch' (use --list-passes)
