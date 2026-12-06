target triple = "x86_64-unknown-linux-gnu"

declare i64 @scale_skylake(i64, i64)
declare i32 @scale_haswell(i32, i32)
declare i64 @scale_v3(i64, i64)
declare i64 @scale_zen4(i64, i64)
declare i64 @scale_zen5(i64, i64)
declare i32 @puts(ptr)

@wide = private constant [12 x i8] c"64-bit wrap\00"
@narrow = private constant [12 x i8] c"32-bit wrap\00"

define internal i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %intel = call i64 @scale_skylake(i64 -5, i64 -1)
  %narrow_intel = call i32 @scale_haswell(i32 -1, i32 2)
  %v3 = call i64 @scale_v3(i64 -5, i64 -1)
  %zen4 = call i64 @scale_zen4(i64 -5, i64 -1)
  %zen5 = call i64 @scale_zen5(i64 -5, i64 -1)
  %a = icmp eq i64 %intel, 33
  %b = icmp eq i64 %v3, -2
  %c = icmp eq i64 %zen4, 33
  %d = icmp eq i64 %zen5, 33
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %abcd = and i1 %ab, %cd
  %wide_errors = call i32 @check(i1 %abcd, ptr @wide)
  %e = icmp eq i32 %narrow_intel, -10
  %narrow_errors = call i32 @check(i1 %e, ptr @narrow)
  %result = add i32 %wide_errors, %narrow_errors
  ret i32 %result
}
