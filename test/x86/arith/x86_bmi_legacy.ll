target triple = "x86_64-unknown-linux-gnu"

declare i32 @llvm.x86.bmi.pdep.32(i32, i32)
declare i64 @llvm.x86.bmi.pdep.64(i64, i64)
declare i32 @llvm.x86.bmi.pext.32(i32, i32)
declare i64 @llvm.x86.bmi.pext.64(i64, i64)
declare i64 @llvm.pdep.i64(i64, i64)

define i32 @old_dep32(i32 %bits, i32 %mask) #0 {
  %r = call i32 @llvm.x86.bmi.pdep.32(i32 %bits, i32 %mask)
  ret i32 %r
}
define i64 @old_dep64(i64 %bits, i64 %mask) #0 {
  %r = call i64 @llvm.x86.bmi.pdep.64(i64 %bits, i64 %mask)
  ret i64 %r
}
define i32 @old_ext32(i32 %bits, i32 %mask) #0 {
  %r = call i32 @llvm.x86.bmi.pext.32(i32 %bits, i32 %mask)
  ret i32 %r
}
define i64 @old_ext64(i64 %bits, i64 %mask) #0 {
  %r = call i64 @llvm.x86.bmi.pext.64(i64 %bits, i64 %mask)
  ret i64 %r
}
define i64 @new_dep64(i64 %bits, i64 %mask) #0 {
  %r = call i64 @llvm.pdep.i64(i64 %bits, i64 %mask)
  ret i64 %r
}
attributes #0 = { "target-features"="+bmi2" }
