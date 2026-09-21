Code placement moves operations to the block that suits them: down to the one
side that wants them, together where two sides computed the same, and out of
loops. What orders against the state stays where it is.

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py --stop-after=placement ${TESTDIR}/placement.ll
  mi_function sink {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:state = AnyState
      v.10:%EFLAGS = TEST32rr v.1:GR64@sub_32bit, v.1:GR64@sub_32bit
      JCC_1 EQUAL | v.10:%EFLAGS
    then: v
    else: v
    }
    then(v.11:state) {
      v.12:GR64@sub_32bit = LEA64_32r (#0,#1,2) | v.0:GR64, v.0:GR64
      RET64
    exit: v.11, v.12, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    else(v.13:state) {
      RET64
    exit: v.13, v.1, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    exit(v.14:state, v.15:%RAX, v.16:%RSP, v.17:%RBX, v.18:%RBP, v.19:%R12, v.20:%R13, v.21:%R14, v.22:%R15) {
    }
  }
  mi_function common {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RDX, v.3:%RSP, v.4:%RBX, v.5:%RBP, v.6:%R12, v.7:%R13, v.8:%R14, v.9:%R15) {
      v.10:%EFLAGS = TEST8rr v.2:GR64@sub_8bit, v.2:GR64@sub_8bit
      v.11:state = AnyState
      v.12:GR64@sub_32bit = LEA64_32r (#0,#1) | v.0:GR64, v.1:GR64
      JCC_1 NOT_EQUAL | v.10:%EFLAGS
    then: v
    else: v
    }
    join(v.13:state, v.14:GR64) {
      RET64
    exit: v.13, v.14, v.3, v.4, v.5, v.6, v.7, v.8, v.9
    }
    then(v.15:state) {
      v.16:GR64@sub_32bit, v.17:%EFLAGS = XOR32ri 5 | v.12:GR64@sub_32bit
      JMP_1
    join: v.15, v.16
    }
    else(v.18:state) {
      v.19:GR64@sub_32bit, v.20:%EFLAGS = XOR32ri 9 | v.12:GR64@sub_32bit
      JMP_1
    join: v.18, v.19
    }
    exit(v.21:state, v.22:%RAX, v.23:%RSP, v.24:%RBX, v.25:%RBP, v.26:%R12, v.27:%R13, v.28:%R14, v.29:%R15) {
    }
  }
  mi_function loop {
    entry(v:state, v.0:%RDI, v.1:%RSP, v.2:%RBX, v.3:%RBP, v.4:%R12, v.5:%R13, v.6:%R14, v.7:%R15) {
      v.8:state = AnyState
      v.9:GR64@sub_32bit = MOV32ri 0
      v.10:%EFLAGS = TEST32rr v.0:GR64@sub_32bit, v.0:GR64@sub_32bit
      JCC_1 LESS_EQUAL | v.10:%EFLAGS
    exit.0: v, v.9
    preheader: v
    }
    exit.0(v.11:state, v.12:GR64) {
      RET64
    exit: v.11, v.12, v.1, v.2, v.3, v.4, v.5, v.6, v.7
    }
    preheader(v.13:state) {
      v.14:GR64 = LEA64r table@RIPREL
      JMP_1
    body: v.13, v.9, v.9
    }
    body(v.15:state, v.16:GR64, v.17:GR64) {
      v.18:GR64@sub_32bit = LEA64_32r 1(#0) | v.16:GR64
      v.19:state, v.20:GR64@sub_32bit, v.21:%EFLAGS = ADD32rm (#2,#3,4) | v.15:state, v.17:GR64@sub_32bit, v.14:GR64, v.22:GR64
      v.22:GR64@sub_32bit = MOV32rr v.23:GR64@sub_32bit
      v.23:GR64@sub_32bit, v.24:%EFLAGS = AND32ri 15 | v.16:GR64@sub_32bit
      v.25:%EFLAGS = CMP32rr v.18:GR64@sub_32bit, v.0:GR64@sub_32bit
      JCC_1 EQUAL | v.25:%EFLAGS
    exit.0: v.19, v.20
    body: v.19, v.18, v.20
    }
    exit(v.26:state, v.27:%RAX, v.28:%RSP, v.29:%RBX, v.30:%RBP, v.31:%R12, v.32:%R13, v.33:%R14, v.34:%R15) {
    }
  }
  mi_function guarded {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:state = AnyState
      v.10:%EFLAGS = TEST32rr v.1:GR64@sub_32bit, v.1:GR64@sub_32bit
      JCC_1 EQUAL | v.10:%EFLAGS
    skip: v
    divide: v
    }
    divide(v.11:state) {
      v.12:%RAX@sub_32bit, v.13:%RDX@sub_32bit = CDQ v.0:%RAX@sub_32bit
      v.14:state, v.15:%RAX@sub_32bit, v.16:%RDX@sub_32bit = IDIV32r v.11:state, v.12:%RAX@sub_32bit, v.13:%RDX@sub_32bit, v.1:GR64@sub_32bit
      RET64
    exit: v.14, v.16, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    skip(v.17:state) {
      v.18:GR64@sub_32bit = MOV32ri 0
      RET64
    exit: v.17, v.18, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    exit(v.19:state, v.20:%RAX, v.21:%RSP, v.22:%RBX, v.23:%RBP, v.24:%R12, v.25:%R13, v.26:%R14, v.27:%R15) {
    }
  }
