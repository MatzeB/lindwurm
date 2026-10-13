  $ PATH=${TESTDIR}/../..:$PATH

  $ cg_test.py --stop-after=x86.isel.x86_select_instructions ${TESTDIR}/miprint.ll
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  g = import generic
  x = import x86
  func @miprint {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rsp, %4:x.rbx, %5:x.rbp, %6:x.r12, %7:x.r13, %8:x.r14, %9:x.r15):
      %10:state = g.any_state
      %11:state = g.frame_setup %0:state
      %12:x.eflags = x.CMP32rr %14:x.gr64<sub_32bit>, %16:x.gr64<sub_32bit>
      %13:x.gr64<sub_32bit> = x.CMOV32rr $x.less | %12:x.eflags, %16:x.gr64<sub_32bit>, %14:x.gr64<sub_32bit>
      %14:x.gr64<sub_32bit> = x.LEA64_32r 7(#0) | %18:x.gr64
      %15:state, %16:x.rax = x.CALL64pcrel32 @bar@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | %17:state, %19:x.rdi, %11:state
      %17:state, %18:x.gr64<sub_32bit> = x.MOV32rm (#1,#2,4) | %0:state, %1:x.gr64, %2:x.gr64
      %19:x.gr64<sub_32bit> = x.MOV32ri 42
      x.RET64
      > ^exit %15, %13, %3, %4, %5, %6, %7, %8, %9
    ^exit(%20:state, %21:x.rax, %22:x.rsp, %23:x.rbx, %24:x.rbp, %25:x.r12, %26:x.r13, %27:x.r14, %28:x.r15):
  }

Generic MIR preserves types, operation attributes and block exits as well.

  $ cg_test.py --stop-after=isel.llvm2mir.llvm2mir ${TESTDIR}/miprint.ll > generic.mi
  $ cat generic.mi
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  g = import generic
  func @miprint {
    ^entry(%0:state, %base:ptr, %i:i64):
      %1:i64 = g.constant [constant="i64 42"]
      %bar:ptr = g.global [global="ptr @bar"]
      %2:i32 = g.constant [constant="i32 7"]
      %addr:ptr = g.gep [inbounds=false, nusw=false, nuw=false, source_element_type=type("i32")] %base, %i
      %val:i32, %3:state = g.load [align=0, elementwise=false, sync_scope=null] %addr, %0
      %sum:i32 = g.add %val, %2
      %res:i32, %4:state = g.call [argument_attributes=(()), bundles=(), calling_convention=0, forwards_variadic_arguments=false, function_type=type("i32 (i64)"), num_arguments=1, return_attributes=(), tail_kind=$g.tail_call.none] %bar, %1, %3
      %cmp:i1 = g.icmp [pred=$g.slt] %sum, %res
      %sel:i32 = g.select %cmp, %sum, %res
      g.return
      > ^exit %4, %sel
    ^exit(%5:state, %6:i32):
  }
  $ cg_test.py generic.mi -o generic2.mi
  $ diff -u generic.mi generic2.mi
