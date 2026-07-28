  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o /dev/null -v ${TESTDIR}/miprint.ll 2>&1 | sed -n '1,/^}$/p'
  # After instruction selection:
  mi_function miprint {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:state = AnyState
      v.10:GR64@sub_32bit, v.11:%EFLAGS = SUB32rr v.12:GR64@sub_32bit, v.13:GR64@sub_32bit
      v.14:GR64@sub_32bit = CMOV32rr LESS | v.11:%EFLAGS, v.13:GR64@sub_32bit, v.12:GR64@sub_32bit
      v.12:GR64@sub_32bit, v.15:%EFLAGS = ADD32ri 7 | v.16:GR64@sub_32bit
      v.17:state, v.13:%RAX = CALL64pcrel32 bar@PLT, 0x1e7ffff0c0000000200000000000000000000067ffffffffffffe001f80002f9000080003c0000c3 | v.18:state, v.19:%RDI
      v.18:state, v.16:GR64@sub_32bit = MOV32rm (#1,#2,4) | v:state, v.0:GR64, v.1:GR64
      v.19:GR64@sub_32bit = MOV32ri 42
      RET64 exit(v.17:state, v.14:%RAX, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15)
    }
    exit(v.20:state, v.21:%RAX, v.22:%RSP, v.23:%RBX, v.24:%RBP, v.25:%R12, v.26:%R13, v.27:%R14, v.28:%R15) {
    }
  }
