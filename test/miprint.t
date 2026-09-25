  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o /dev/null -v ${TESTDIR}/miprint.ll 2>&1 | sed -n '1,/^}$/p'
  # 0 After x86.isel.x86_select_instructions
  mi_function miprint {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:state = AnyState
      v.10:%EFLAGS = CMP32rr v.11:GR64@sub_32bit, v.12:GR64@sub_32bit
      v.13:GR64@sub_32bit = CMOV32rr LESS | v.10:%EFLAGS, v.12:GR64@sub_32bit, v.11:GR64@sub_32bit
      v.11:GR64@sub_32bit = LEA64_32r 7(#0) | v.14:GR64
      v.15:state, v.12:%RAX = CALL64pcrel32 bar@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v.16:state, v.17:%RDI
      v.16:state, v.14:GR64@sub_32bit = MOV32rm (#1,#2,4) | v:state, v.0:GR64, v.1:GR64
      v.17:GR64@sub_32bit = MOV32ri 42
      RET64
    exit: v.15, v.13, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    exit(v.18:state, v.19:%RAX, v.20:%RSP, v.21:%RBX, v.22:%RBP, v.23:%R12, v.24:%R13, v.25:%R14, v.26:%R15) {
    }
  }
