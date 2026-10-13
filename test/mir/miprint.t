  $ PATH=${TESTDIR}/../..:$PATH

  $ cg_test.py --stop-after=x86.isel.x86_select_instructions ${TESTDIR}/miprint.ll
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  func @miprint {
    entry(%0:state, %1:$RDI, %2:$RSI, %3:$RSP, %4:$RBX, %5:$RBP, %6:$R12, %7:$R13, %8:$R14, %9:$R15) {
      %10:state = AnyState
      %11:state = FrameSetup %0:state
      %12:$EFLAGS = CMP32rr %14:GR64:sub_32bit, %16:GR64:sub_32bit
      %13:GR64:sub_32bit = CMOV32rr $CC.LESS | %12:$EFLAGS, %16:GR64:sub_32bit, %14:GR64:sub_32bit
      %14:GR64:sub_32bit = LEA64_32r 7(#0) | %18:GR64
      %15:state, %16:$RAX = CALL64pcrel32 @bar@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | %17:state, %19:$RDI, %11:state
      %17:state, %18:GR64:sub_32bit = MOV32rm (#1,#2,4) | %0:state, %1:GR64, %2:GR64
      %19:GR64:sub_32bit = MOV32ri 42
      RET64
      > exit %15, %13, %3, %4, %5, %6, %7, %8, %9
    }
    exit(%20:state, %21:$RAX, %22:$RSP, %23:$RBX, %24:$RBP, %25:$R12, %26:$R13, %27:$R14, %28:$R15) {
    }
  }

Generic MIR preserves types, operation attributes and block exits as well.

  $ cg_test.py --stop-after=isel.llvm2mir.llvm2mir ${TESTDIR}/miprint.ll > generic.mir
  $ cat generic.mir
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  func @miprint {
    entry(%0:state, %base:ptr, %i:i64) {
      %1:i64 = I_Constant [constant="i64 42"]
      %bar:ptr = I_Global [global="ptr @bar"]
      %2:i32 = I_Constant [constant="i32 7"]
      %addr:ptr = I_GetElementPtr [inbounds=false, nusw=false, nuw=false, source_element_type=type("i32")] %base, %i
      %val:i32, %3:state = I_Load [align=0, elementwise=false, sync_scope=none] %addr, %0
      %sum:i32 = I_Add %val, %2
      %res:i32, %4:state = I_Call [argument_attributes=(()), bundles=(), calling_convention=0, forwards_variadic_arguments=false, function_type=type("i32 (i64)"), num_arguments=1, return_attributes=(), tail_kind=$TailCall.NONE] %bar, %1, %3
      %cmp:i1 = I_ICmp [pred=$P.SLT] %sum, %res
      %sel:i32 = I_Select %cmp, %sum, %res
      I_Return
      > exit %4, %sel
    }
    exit(%5:state, %6:i32) {
    }
  }
  $ cg_test.py generic.mir -o generic2.mir
  $ diff -u generic.mir generic2.mir
