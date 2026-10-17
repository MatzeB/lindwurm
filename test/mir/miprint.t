  $ PATH=${TESTDIR}/../..:$PATH

  $ cg_test.py --stop-after=x86.isel.x86_select_instructions ${TESTDIR}/miprint.ll
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  data {
  declare i32 @bar(i64)
  declare i32 @miprint(ptr, i64)
  }
  g = import generic
  x = import x86
  func @miprint {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rsp, %4:x.rbx, %5:x.rbp, %6:x.r12, %7:x.r13, %8:x.r14, %9:x.r15):
      %10:state = g.frame_setup %0:state
      %11:x.eflags = x.CMP32rr %13:x.gr64<sub_32bit>, %15:x.gr64<sub_32bit>
      %12:x.gr64<sub_32bit> = x.CMOV32rr [$x.less] %11:x.eflags, %15:x.gr64<sub_32bit>, %13:x.gr64<sub_32bit>
      %13:x.gr64<sub_32bit> = x.LEA64_32r [7(#0)] %17:x.gr64
      %14:state, %15:x.rax = x.CALL64pcrel32 [@bar@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3] %16:state, %18:x.rdi, %10:state
      %16:state, %17:x.gr64<sub_32bit> = x.MOV32rm [(#1,#2,4)] %0:state, %1:x.gr64, %2:x.gr64
      %18:x.gr64<sub_32bit> = x.MOV32ri [42]
      x.RET64
      > ^exit %14, %12, %3, %4, %5, %6, %7, %8, %9
    ^exit(%19:state, %20:x.rax, %21:x.rsp, %22:x.rbx, %23:x.rbp, %24:x.r12, %25:x.r13, %26:x.r14, %27:x.r15):
  }

Generic MIR preserves types, operation attributes and block exits as well.

  $ cg_test.py --stop-after=isel.llvm2mir.llvm2mir ${TESTDIR}/miprint.ll > generic.mi
  $ cat generic.mi
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  data {
  declare i32 @bar(i64)
  declare i32 @miprint(ptr, i64)
  }
  g = import generic
  func @miprint {
    ^entry(%0:state, %base:llvm<ptr>, %i:llvm<i64>):
      %1:llvm<i64> = g.constant [constant="i64 42"]
      %bar:llvm<ptr> = g.global [@bar]
      %2:llvm<i32> = g.constant [constant="i32 7"]
      %addr:llvm<ptr> = g.gep [source_element_type=llvm<i32>] %base, %i
      %val:llvm<i32>, %3:state = g.load %addr, %0
      %sum:llvm<i32> = g.add %val, %2
      %res:llvm<i32>, %4:state = g.call [function_type=llvm<"i32 (i64)">] %bar, %1, %3
      %cmp:llvm<i1> = g.icmp [pred=$g.slt] %sum, %res
      %sel:llvm<i32> = g.select %cmp, %sum, %res
      g.return
      > ^exit %4, %sel
    ^exit(%5:state, %6:llvm<i32>):
  }
  $ cg_test.py generic.mi -o generic2.mi
  $ diff -u generic.mi generic2.mi
