; An intrinsic called without a declaration under a name that already has
; its type suffix, with two signatures: each overload is named after its own
; type in place of that suffix, not with a second one appended.
define i64 @suffixed(i32 %a, i64 %b) {
  %small = call i32 @llvm.umax.i32(i32 %a, i32 1)
  %large = call i64 @llvm.umax.i32(i64 %b, i64 2)
  ret i64 %large
}
