A hand-written MIR file, run through passes on its own.

  $ PATH=${TESTDIR}/../..:$PATH

Read and check it, without running anything:

  $ cg_test.py ${TESTDIR}/schedule.mir
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  func @example {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:state = AnyState
      v.10:state, v.11:GR64@sub_32bit = MOV32rm (#1,#2,4) | v:state, v.0:GR64, v.1:GR64
      v.12:GR64@sub_32bit, v.13:%EFLAGS = ADD32ri 7 | v.11:GR64@sub_32bit
      RET64
      > exit v.10, v.12, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    exit(v.14:state, v.15:%RAX, v.16:%RSP, v.17:%RBX, v.18:%RBP, v.19:%R12, v.20:%R13, v.21:%R14, v.22:%R15) {
    }
  }

Scheduling sinks the AnyState past the load that has a real state to hang off,
and allocation then honours the tie between ADD32ri's operand and its result:

  $ cg_test.py --run-pass=schedule,regalloc ${TESTDIR}/schedule.mir
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  func @example scheduled registers_assigned {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:state = AnyState
      v.10:state, v.11:RAX@sub_32bit = MOV32rm (#1,#2,4) | v:state, v.0:GR64, v.1:GR64
      v.12:RAX@sub_32bit, v.13:%EFLAGS = ADD32ri 7 | v.11:GR64@sub_32bit
      RET64
      > exit v.10, v.12, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    exit(v.14:state, v.15:%RAX, v.16:%RSP, v.17:%RBX, v.18:%RBP, v.19:%R12, v.20:%R13, v.21:%R14, v.22:%R15) {
    }
  }

An unknown pass is refused rather than ignored:

  $ cg_test.py --run-pass=nonesuch ${TESTDIR}/schedule.mir 2>&1 | tail -1
  cg_test.py: error: argument --run-pass: unknown pass 'nonesuch' (use --list-passes)
