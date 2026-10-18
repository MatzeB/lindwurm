; Last-active extraction preserves the selected lane bits, or fallback.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@data32 = private constant [4 x i32] [i32 0, i32 -2147483648, i32 2147483647, i32 -1]
@data64 = private constant [8 x i64] [i64 0, i64 -9223372036854775808, i64 4607182418800017408, i64 9218868437227405312, i64 -4503599627370496, i64 9221140253039434428, i64 -2231783815341379, i64 -4616189618054758400]
@failures = internal global i32 0
@name32 = private constant [16 x i8] c"last active i32\00"
@name64 = private constant [16 x i8] c"last active f64\00"
declare i32 @puts(ptr)
declare i32 @last_i32(ptr, i32, i32)
declare i64 @last_f64(ptr, i32, i64)
define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}
define i32 @main() {
entry:
  br label %masks
masks:
  %mask = phi i32 [0, %entry], [%next_mask, %tested]
  br label %reference
reference:
  %i = phi i64 [0, %masks], [%next_i, %reference]
  %want32 = phi i32 [-37, %masks], [%next32, %reference]
  %want64 = phi i64 [9221140253039434428, %masks], [%next64, %reference]
  %small = trunc i64 %i to i32
  %bit = shl i32 1, %small
  %selected = and i32 %mask, %bit
  %active = icmp ne i32 %selected, 0
  %p64 = getelementptr i64, ptr @data64, i64 %i
  %v64 = load i64, ptr %p64
  %next64 = select i1 %active, i64 %v64, i64 %want64
  %j = and i64 %i, 3
  %p32 = getelementptr i32, ptr @data32, i64 %j
  %v32 = load i32, ptr %p32
  %low = icmp ult i64 %i, 4
  %active32 = and i1 %low, %active
  %next32 = select i1 %active32, i32 %v32, i32 %want32
  %next_i = add i64 %i, 1
  %done = icmp eq i64 %next_i, 8
  br i1 %done, label %tested, label %reference
tested:
  %actual32 = call i32 @last_i32(ptr @data32, i32 %mask, i32 -37)
  %actual64 = call i64 @last_f64(ptr @data64, i32 %mask, i64 9221140253039434428)
  %ok32 = icmp eq i32 %actual32, %next32
  %ok64 = icmp eq i64 %actual64, %next64
  call void @check(i1 %ok32, ptr @name32)
  call void @check(i1 %ok64, ptr @name64)
  %next_mask = add i32 %mask, 1
  %all = icmp eq i32 %next_mask, 256
  br i1 %all, label %exit, label %masks
exit:
  %nfail = load i32, ptr @failures
  ret i32 %nfail
}
