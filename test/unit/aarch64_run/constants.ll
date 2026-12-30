target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

declare void @take32(i32)
declare void @take64(i64)

; Constants of several instructions, W and X, each built at its call after
; allocation (MOVi32imm, MOVi64imm), with a logical immediate and MOVK too.
define void @constants() {
  call void @take32(i32 305419896)
  call void @take32(i32 -1412567295)
  call void @take64(i64 1311768467463790320)
  call void @take64(i64 -81985529216486896)
  call void @take64(i64 4294967297)
  call void @take64(i64 4294967298)
  ret void
}
