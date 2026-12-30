target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Overflow intrinsics of i128 and i100 whose pair is returned or passed
; whole, as Rust and optimized wrappers write it, not only extracted.
declare { i128, i1 } @llvm.uadd.with.overflow.i128(i128, i128)
declare { i128, i1 } @llvm.smul.with.overflow.i128(i128, i128)
declare { i100, i1 } @llvm.ssub.with.overflow.i100(i100, i100)
declare void @take({ i128, i1 })
define { i128, i1 } @ret_pair(i128 %a, i128 %b) {
  %p = call { i128, i1 } @llvm.uadd.with.overflow.i128(i128 %a, i128 %b)
  ret { i128, i1 } %p
}
define { i128, i1 } @ret_smul(i128 %a, i128 %b) {
  %p = call { i128, i1 } @llvm.smul.with.overflow.i128(i128 %a, i128 %b)
  %o = extractvalue { i128, i1 } %p, 1
  br i1 %o, label %t, label %e
t:
  ret { i128, i1 } zeroinitializer
e:
  ret { i128, i1 } %p
}
define void @pass_pair(i128 %a, i128 %b) {
  %p = call { i128, i1 } @llvm.uadd.with.overflow.i128(i128 %a, i128 %b)
  call void @take({ i128, i1 } %p)
  ret void
}
define { i100, i1 } @ret_i100(i100 %a, i100 %b) {
  %p = call { i100, i1 } @llvm.ssub.with.overflow.i100(i100 %a, i100 %b)
  ret { i100, i1 } %p
}
