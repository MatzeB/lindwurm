target triple = "x86_64-unknown-linux-gnu"

declare x86_fp80 @llvm.log.f80(x86_fp80)

define double @two_logs() {
  %a = call x86_fp80 @llvm.log.f80(x86_fp80 0xK401F8000000000000000)
  %b = call x86_fp80 @llvm.log.f80(x86_fp80 0xK40008000000000000000)
  %c = fdiv x86_fp80 %a, %b
  %d = fptrunc x86_fp80 %c to double
  ret double %d
}

declare i64 @last(i64, i64, i64, i64, i64, i64, i64) speculatable nounwind willreturn memory(none)

define i64 @two_integers(i64 %p, i64 %q) {
  %a = call i64 @last(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 %p)
  %b = call i64 @last(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 %q)
  %c = sub i64 %a, %b
  ret i64 %c
}

declare i64 @read_last(i64, i64, i64, i64, i64, i64, i64, ptr) speculatable nounwind nosync willreturn memory(argmem: read)

define i64 @read_then_call(i64 %p, i64 %q, ptr %bias) {
  %a = call i64 @read_last(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 %p, ptr %bias)
  %b = call i64 @last(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 %q)
  %c = call i64 @last(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 %a)
  %result = sub i64 %c, %b
  ret i64 %result
}
