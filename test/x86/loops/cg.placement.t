Code placement moves operations to the block that suits them: down to the one
side that wants them, together where two sides computed the same, and out of
loops. What orders against the state stays where it is.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --early-tail-duplication 0 --stop-after=x86.passes.x86_place_operations ${TESTDIR}/placement.ll
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  func @sink {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:%EFLAGS = TEST32rr v.1:GR64@sub_32bit, v.1:GR64@sub_32bit
      v.10:state = AnyState
      JCC_1 %CC.EQUAL | v.9:%EFLAGS
      > then v
      > else v
    }
    then(v.11:state) {
      v.12:GR64@sub_32bit = LEA64_32r (#0,#1,2) | v.0:GR64, v.0:GR64
      RET64
      > exit v.11, v.12, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    else(v.13:state) {
      RET64
      > exit v.13, v.1, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    exit(v.14:state, v.15:%RAX, v.16:%RSP, v.17:%RBX, v.18:%RBP, v.19:%R12, v.20:%R13, v.21:%R14, v.22:%R15) {
    }
  }
  func @common {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RDX, v.3:%RSP, v.4:%RBX, v.5:%RBP, v.6:%R12, v.7:%R13, v.8:%R14, v.9:%R15) {
      v.10:%EFLAGS = TEST8ri 1 | v.2:GR64@sub_8bit
      v.11:state = AnyState
      v.12:GR64@sub_32bit = LEA64_32r (#0,#1) | v.0:GR64, v.1:GR64
      JCC_1 %CC.NOT_EQUAL | v.10:%EFLAGS
      > then v
      > else v
    }
    join(v.13:state, v.14:GR64) {
      RET64
      > exit v.13, v.14, v.3, v.4, v.5, v.6, v.7, v.8, v.9
    }
    then(v.15:state) {
      v.16:GR64@sub_32bit, v.17:%EFLAGS = XOR32ri 5 | v.12:GR64@sub_32bit
      JMP_1
      > join v.15, v.16
    }
    else(v.18:state) {
      v.19:GR64@sub_32bit, v.20:%EFLAGS = XOR32ri 9 | v.12:GR64@sub_32bit
      JMP_1
      > join v.18, v.19
    }
    exit(v.21:state, v.22:%RAX, v.23:%RSP, v.24:%RBX, v.25:%RBP, v.26:%R12, v.27:%R13, v.28:%R14, v.29:%R15) {
    }
  }
  func @loop {
    entry(v:state, v.0:%RDI, v.1:%RSP, v.2:%RBX, v.3:%RBP, v.4:%R12, v.5:%R13, v.6:%R14, v.7:%R15) {
      v.8:%EFLAGS = TEST32rr v.0:GR64@sub_32bit, v.0:GR64@sub_32bit
      v.9:state = AnyState
      v.10:GR64@sub_32bit = MOV32ri 0
      JCC_1 %CC.LESS_EQUAL | v.8:%EFLAGS
      > entry_exit.0
      > preheader v
    }
    entry_exit.0 {
      JMP_1
      > exit.0 v, v.10
    }
    exit.0(v.11:state, v.12:GR64) {
      RET64
      > exit v.11, v.12, v.1, v.2, v.3, v.4, v.5, v.6, v.7
    }
    preheader(v.13:state) {
      v.14:GR64 = LEA64r @table@RIPREL
      JMP_1
      > body v.13, v.10, v.10
    }
    body.loopexit(v.15:state) {
      JMP_1
      > exit.0 v.15, v.16
    }
    body(v.17:state, v.18:GR64, v.19:GR64) {
      v.20:%EFLAGS = CMP32rr v.0:GR64@sub_32bit, v.21:GR64@sub_32bit
      v.22:state, v.16:GR64@sub_32bit, v.23:%EFLAGS = ADD32rm (#2,#3,4) | v.17:state, v.19:GR64@sub_32bit, v.14:GR64, v.24:GR64
      v.21:GR64@sub_32bit = LEA64_32r 1(#0) | v.18:GR64
      v.24:GR64@sub_32bit, v.25:%EFLAGS = AND32ri 15 | v.18:GR64@sub_32bit
      JCC_1 %CC.EQUAL | v.20:%EFLAGS
      > body.loopexit v.22
      > body_body
    }
    body_body {
      JMP_1
      > body v.22, v.21, v.16
    }
    exit(v.26:state, v.27:%RAX, v.28:%RSP, v.29:%RBX, v.30:%RBP, v.31:%R12, v.32:%R13, v.33:%R14, v.34:%R15) {
    }
  }
  func @guarded {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:%EFLAGS = TEST32rr v.1:GR64@sub_32bit, v.1:GR64@sub_32bit
      v.10:state = AnyState
      JCC_1 %CC.EQUAL | v.9:%EFLAGS
      > skip v
      > divide v
    }
    divide(v.11:state) {
      v.12:%RAX@sub_32bit, v.13:%RDX@sub_32bit = CDQ v.0:%RAX@sub_32bit
      v.14:state, v.15:%RAX@sub_32bit, v.16:%RDX@sub_32bit, v.17:%EFLAGS = IDIV32r v.11:state, v.12:%RAX@sub_32bit, v.13:%RDX@sub_32bit, v.1:GR64@sub_32bit
      RET64
      > exit v.14, v.16, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    skip(v.18:state) {
      v.19:GR64@sub_32bit = MOV32ri 0
      RET64
      > exit v.18, v.19, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    exit(v.20:state, v.21:%RAX, v.22:%RSP, v.23:%RBX, v.24:%RBP, v.25:%R12, v.26:%R13, v.27:%R14, v.28:%R15) {
    }
  }
