; The first data block holds what the functions after the first refer to before their
; stages run: @second's stack protector and @third's setjmp lowering come later.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i128 @first(i128 %a, i128 %b) {
  %q = udiv i128 %a, %b
  ret i128 %q
}

define i32 @second(i32 %n) sspreq {
  %buf = alloca [64 x i8]
  call void @use(ptr %buf)
  ret i32 %n
}

define i32 @third(ptr %env) {
  %r = call i32 @llvm.eh.sjlj.setjmp(ptr %env)
  ret i32 %r
}

declare void @use(ptr)
declare i32 @llvm.eh.sjlj.setjmp(ptr)
