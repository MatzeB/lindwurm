A hand-written MIR file, run through passes on its own.

  $ PATH=${TESTDIR}/..:$PATH

Read and check it, without running anything:

  $ mir_test.py ${TESTDIR}/schedule.mir
  mi_function example {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:state = AnyState
      v.10:state, v.11:GR64@sub_32bit = MOV32rm (#1,#2,4) | v:state, v.0:GR64, v.1:GR64
      v.12:GR64@sub_32bit, v.13:%EFLAGS = ADD32ri 7 | v.11:GR64@sub_32bit
      RET64 exit(v.10:state, v.12:%RAX, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15)
    }
    exit(v.14:state, v.15:%RAX, v.16:%RSP, v.17:%RBX, v.18:%RBP, v.19:%R12, v.20:%R13, v.21:%R14, v.22:%R15) {
    }
  }

Scheduling sinks the AnyState past the load that has a real state to hang off,
and allocation then honours the tie between ADD32ri's operand and its result:

  $ mir_test.py --run-pass=schedule,regalloc ${TESTDIR}/schedule.mir
  mi_function example scheduled registers_assigned {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.10:state, v.11:RDI@sub_32bit = MOV32rm (#1,#2,4) | v:state, v.0:GR64, v.1:GR64
      v.23:RAX = MOV64rr v.11:GR64
      v.12:RAX@sub_32bit, v.13:%EFLAGS = ADD32ri 7 | v.23:GR64@sub_32bit
      v.9:state = AnyState
      RET64 exit(v.10:state, v.12:%RAX, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15)
    }
    exit(v.14:state, v.15:%RAX, v.16:%RSP, v.17:%RBX, v.18:%RBP, v.19:%R12, v.20:%R13, v.21:%R14, v.22:%R15) {
    }
  }

An unknown pass is refused rather than ignored:

  $ mir_test.py --run-pass=nonesuch ${TESTDIR}/schedule.mir
  Unknown pass 'nonesuch'; known passes: cse, combine, schedule, lea, critical-edges, regalloc, frame
  [1]
