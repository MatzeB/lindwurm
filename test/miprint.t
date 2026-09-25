  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o /dev/null -v ${TESTDIR}/miprint.ll 2>&1 | sed -n '1,/^}$/p'
  # 0 After x86.isel.x86_select_instructions
  mi_function miprint {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:state = AnyState
      v.10:state = FrameSetup v:state
      v.11:%EFLAGS = CMP32rr v.12:GR64@sub_32bit, v.13:GR64@sub_32bit
      v.14:GR64@sub_32bit = CMOV32rr LESS | v.11:%EFLAGS, v.13:GR64@sub_32bit, v.12:GR64@sub_32bit
      v.12:GR64@sub_32bit = LEA64_32r 7(#0) | v.15:GR64
      v.16:state, v.13:%RAX = CALL64pcrel32 bar@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v.17:state, v.18:%RDI, v.10:state
      v.17:state, v.15:GR64@sub_32bit = MOV32rm (#1,#2,4) | v:state, v.0:GR64, v.1:GR64
      v.18:GR64@sub_32bit = MOV32ri 42
      RET64
    exit: v.16, v.14, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    exit(v.19:state, v.20:%RAX, v.21:%RSP, v.22:%RBX, v.23:%RBP, v.24:%R12, v.25:%R13, v.26:%R14, v.27:%R15) {
    }
  }
