  $ PATH=${TESTDIR}/../..:$PATH

  $ cg_test.py --stop-after=x86.isel.x86_select_instructions ${TESTDIR}/miprint.ll
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  func @miprint {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:state = AnyState
      v.10:state = FrameSetup v:state
      v.11:%EFLAGS = CMP32rr v.12:GR64@sub_32bit, v.13:GR64@sub_32bit
      v.14:GR64@sub_32bit = CMOV32rr %CC.LESS | v.11:%EFLAGS, v.13:GR64@sub_32bit, v.12:GR64@sub_32bit
      v.12:GR64@sub_32bit = LEA64_32r 7(#0) | v.15:GR64
      v.16:state, v.13:%RAX = CALL64pcrel32 @bar@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v.17:state, v.18:%RDI, v.10:state
      v.17:state, v.15:GR64@sub_32bit = MOV32rm (#1,#2,4) | v:state, v.0:GR64, v.1:GR64
      v.18:GR64@sub_32bit = MOV32ri 42
      RET64
      > exit v.16, v.14, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    exit(v.19:state, v.20:%RAX, v.21:%RSP, v.22:%RBX, v.23:%RBP, v.24:%R12, v.25:%R13, v.26:%R14, v.27:%R15) {
    }
  }

Generic MIR preserves types, operation attributes and block exits as well.

  $ cg_test.py --stop-after=isel.llvm2mir.llvm2mir ${TESTDIR}/miprint.ll > generic.mir
  $ cat generic.mir
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  func @miprint {
    entry(state:state, base:ptr, i:i64) {
      v:i64 = I_Constant [constant="i64 42"]
      bar:ptr = I_Global [global="ptr @bar"]
      v.0:i32 = I_Constant [constant="i32 7"]
      addr:ptr = I_GetElementPtr [inbounds=false, nusw=false, nuw=false, source_element_type=type("i32")] base, i
      val:i32, v.1:state = I_Load [align=0, elementwise=false, sync_scope=none] addr, state
      sum:i32 = I_Add val, v.0
      res:i32, v.2:state = I_Call [argument_attributes=(()), bundles=(), calling_convention=0, forwards_variadic_arguments=false, function_type=type("i32 (i64)"), num_arguments=1, return_attributes=(), tail_kind=%TailCall.NONE] bar, v, v.1
      cmp:i1 = I_ICmp [pred=%P.SLT] sum, res
      sel:i32 = I_Select cmp, sum, res
      I_Return
      > exit v.2, sel
    }
    exit(v.3:state, v.4:i32) {
    }
  }
  $ cg_test.py generic.mir -o generic2.mir
  $ diff -u generic.mir generic2.mir
