target triple = "aarch64-unknown-linux-gnu"
declare void @llvm.experimental.memset.pattern.p0.i16.i64(ptr, i16, i64, i1 immarg)
declare void @llvm.experimental.memset.pattern.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare void @llvm.experimental.memset.pattern.p0.i64.i64(ptr, i64, i64, i1 immarg)
define void @fill(ptr %p, i16 %x, i64 %n) !prof !0 {
 call void @llvm.experimental.memset.pattern.p0.i16.i64(ptr align 16 %p, i16 %x, i64 %n, i1 true)
 ret void
}
define void @fill_ptr(ptr %p, ptr %x, i64 %n) {
 call void @llvm.experimental.memset.pattern.p0.p0.i64(ptr align 8 %p, ptr %x, i64 %n, i1 false)
 ret void
}
define void @empty(ptr %p) {
 call void @llvm.experimental.memset.pattern.p0.i64.i64(ptr %p, i64 17, i64 0, i1 false)
 ret void
}
!0 = !{!"function_entry_count", i64 123}

@msg = private constant [23 x i8] c"wrong repeated pattern\00"
declare i32 @puts(ptr)

define internal i32 @check(i1 %ok) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr @msg)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  %storage = alloca [4 x ptr], align 16
  %p1 = getelementptr ptr, ptr %storage, i64 1
  %p2 = getelementptr ptr, ptr %storage, i64 2
  %p3 = getelementptr ptr, ptr %storage, i64 3
  store ptr null, ptr %p3
  call void @fill_ptr(ptr %storage, ptr %p1, i64 3)
  call void @fill_ptr(ptr %p1, ptr null, i64 0)
  call void @empty(ptr null)
  store i64 -1, ptr %storage
  call void @fill(ptr %storage, i16 4660, i64 3)
  %word = load i64, ptr %storage
  %right = icmp eq i64 %word, -261460123708876
  %a = load ptr, ptr %p1
  %b = load ptr, ptr %p2
  %c = load ptr, ptr %p3
  %ok1 = icmp eq ptr %a, %p1
  %ok2 = icmp eq ptr %b, %p1
  %ok3 = icmp eq ptr %c, null
  %both = and i1 %ok1, %ok2
  %bounds = and i1 %right, %ok3
  %ok = and i1 %both, %bounds
  %failures = call i32 @check(i1 %ok)
  ret i32 %failures
}
