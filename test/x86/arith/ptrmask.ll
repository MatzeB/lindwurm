target triple = "x86_64-unknown-linux-gnu"

@failure = private unnamed_addr constant [8 x i8] c"ptrmask\00"

declare i32 @puts(ptr)

define internal i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

declare ptr @llvm.ptrmask.p0.i64(ptr, i64)

define ptr @constant_mask(ptr %p) {
  %r = call ptr @llvm.ptrmask.p0.i64(ptr %p, i64 -64)
  ret ptr %r
}

define ptr @variable_mask(ptr %p, i64 %m) {
  %r = call ptr @llvm.ptrmask.p0.i64(ptr %p, i64 %m)
  ret ptr %r
}

define i32 @main() {
  %a = call ptr @constant_mask(ptr inttoptr (i64 4660 to ptr))
  %b = call ptr @variable_mask(ptr inttoptr (i64 4660 to ptr), i64 4080)
  %ca = icmp eq ptr %a, inttoptr (i64 4608 to ptr)
  %cb = icmp eq ptr %b, inttoptr (i64 560 to ptr)
  %ok = and i1 %ca, %cb
  %status = call i32 @check(i1 %ok, ptr @failure)
  ret i32 %status
}
