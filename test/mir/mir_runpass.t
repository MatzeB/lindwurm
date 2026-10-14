A hand-written MIR file, run through passes on its own.

  $ PATH=${TESTDIR}/../..:$PATH

Read and check it, without running anything:

  $ cg_test.py ${TESTDIR}/schedule.mi
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  x = import x86
  func @example {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rsp, %4:x.rbx, %5:x.rbp, %6:x.r12, %7:x.r13, %8:x.r14, %9:x.r15):
      %10:state, %11:x.gr64<sub_32bit> = x.MOV32rm [(#1,#2,4)] %0:state, %1:x.gr64, %2:x.gr64
      %12:x.gr64<sub_32bit>, %13:x.eflags = x.ADD32ri [7] %11:x.gr64<sub_32bit>
      x.RET64
      > ^exit %10, %12, %3, %4, %5, %6, %7, %8, %9
    ^exit(%14:state, %15:x.rax, %16:x.rsp, %17:x.rbx, %18:x.rbp, %19:x.r12, %20:x.r13, %21:x.r14, %22:x.r15):
  }

Scheduling sinks the AnyState past the load that has a real state to hang off,
and allocation then honours the tie between ADD32ri's operand and its result:

  $ cg_test.py --run-pass=schedule,regalloc ${TESTDIR}/schedule.mi
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  x = import x86
  func @example scheduled registers_assigned {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rsp, %4:x.rbx, %5:x.rbp, %6:x.r12, %7:x.r13, %8:x.r14, %9:x.r15):
      %10:state, %11:x.gr64<sub_32bit>[x.rax] = x.MOV32rm [(#1,#2,4)] %0:state, %1:x.gr64, %2:x.gr64
      %12:x.gr64<sub_32bit>[x.rax], %13:x.eflags = x.ADD32ri [7] %11:x.gr64<sub_32bit>
      x.RET64
      > ^exit %10, %12, %3, %4, %5, %6, %7, %8, %9
    ^exit(%14:state, %15:x.rax, %16:x.rsp, %17:x.rbx, %18:x.rbp, %19:x.r12, %20:x.r13, %21:x.r14, %22:x.r15):
  }

An unknown pass is refused rather than ignored:

  $ cg_test.py --run-pass=nonesuch ${TESTDIR}/schedule.mi 2>&1 | tail -1
  cg_test.py: error: argument --run-pass: unknown pass 'nonesuch' (use --list-passes)
