Import the captured llc output for euclid.ll into verified SSA MIR.

  $ PYTHONPATH=${TESTDIR}/.. python -m asm2mir ${TESTDIR}/asm2mir.euclid.s
  mi_function gcd scheduled registers_assigned {
    bb0(state:state, r12:%R12, r13:%R13, r14:%R14, r15:%R15, rbp:%RBP, rbx:%RBX, rdi:%RDI, rsi:%RSI, rsp:%RSP) {
      eax:RAX@sub_32bit = MOV32rr rdi:GR64@sub_32bit
      flags:%EFLAGS = TEST32rr rsi:GR64@sub_32bit, rsi:GR64@sub_32bit
      JCC_1 EQUAL | flags:%EFLAGS, bb2(state:state, eax:%RAX), bb1(state:state, eax:%RAX, rsi:%RSI)
    }
    bb1(state.0:state, rax:%RAX, rsi.0:%RSI) {
      eax.0:%RAX@sub_32bit, edx:%RDX@sub_32bit = CDQ rax:%RAX@sub_32bit
      v:state, eax.1:%RAX@sub_32bit, edx.0:%RDX@sub_32bit, flags.0:%EFLAGS = IDIV32r state.0:state, eax.0:%RAX@sub_32bit, edx:%RDX@sub_32bit, rsi.0:GR64@sub_32bit
      eax.2:RAX@sub_32bit = MOV32rr rsi.0:GR64@sub_32bit
      esi:RSI@sub_32bit = MOV32rr edx.0:GR64@sub_32bit
      flags.1:%EFLAGS = TEST32rr esi:GR64@sub_32bit, esi:GR64@sub_32bit
      JCC_1 NOT_EQUAL | flags.1:%EFLAGS, bb1(v:state, eax.2:%RAX, esi:%RSI), bb2(v:state, eax.2:%RAX)
    }
    bb2(state.1:state, rax.0:%RAX) {
      RET64 exit(state.1:state, rax.0:%RAX, rsp:%RSP, rbx:%RBX, rbp:%RBP, r12:%R12, r13:%R13, r14:%R14, r15:%R15)
    }
    exit(state.2:state, rax.1:%RAX, rsp.2:%RSP, rbx.2:%RBX, rbp.2:%RBP, r12.2:%R12, r13.2:%R13, r14.2:%R14, r15.2:%R15) {
    }
  }
