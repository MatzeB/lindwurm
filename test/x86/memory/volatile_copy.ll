target triple = "x86_64-unknown-linux-gnu"

@failure0 = private unnamed_addr constant [20 x i8] c"volatile copy bytes\00"

@source = private constant [8 x i8] c"12345678"
@destination = private global [8 x i8] c"abcdefgh"

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare void @llvm.memcpy.p0.p0.i32(ptr, ptr, i32, i1 immarg)

define void @copy_var(ptr %dst, ptr %src, i32 %n) {
  call void @llvm.memcpy.p0.p0.i32(ptr %dst, ptr %src, i32 %n, i1 true)
  ret void
}

define void @copy_fixed(ptr %dst, ptr %src) {
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 3, i1 true)
  ret void
}

declare i32 @puts(ptr)

define internal i32 @check(i1 %bad, ptr %message) {
  br i1 %bad, label %fail, label %pass
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  call void @copy_var(ptr null, ptr null, i32 0)
  call void @copy_fixed(ptr @destination, ptr @source)
  %d = getelementptr i8, ptr @destination, i64 3
  %s = getelementptr i8, ptr @source, i64 3
  call void @copy_var(ptr %d, ptr %s, i32 3)
  %bytes = load volatile i64, ptr @destination, align 1
  %bad = icmp ne i64 %bytes, 7523041304682639921
  %status = call i32 @check(i1 %bad, ptr @failure0)
  ret i32 %status
}
