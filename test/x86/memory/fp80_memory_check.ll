target triple = "x86_64-unknown-linux-gnu"
@failures = internal global i32 0
@source = internal global [16 x i8] zeroinitializer, align 1
@destination = internal global [16 x i8] c"\AA\AA\AA\AA\AA\AA\AA\AA\AA\AA\AA\AA\AA\AA\AA\AA", align 1
@name = private constant [12 x i8] c"fp80.memory\00"
declare void @copy80(ptr, ptr)
declare void @volatile80(ptr, ptr)
declare void @add80(ptr, ptr)
declare void @absolute80(ptr, ptr)
declare void @sign80(ptr, ptr, ptr)
declare void @sqrt80(ptr, ptr)
declare i32 @puts(ptr)
declare i32 @getpagesize()
declare ptr @mmap(ptr, i64, i32, i32, i32, i64)
declare i32 @mprotect(ptr, i64, i32)
declare i32 @munmap(ptr, i64)
define internal void @check(i1 %ok) {
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr @name)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}
define internal void @pattern(i64 %mantissa, i16 %exponent) {
  %inhi = getelementptr i8, ptr @source, i64 8
  %outhi = getelementptr i8, ptr @destination, i64 8
  %padding = getelementptr i8, ptr @destination, i64 10
  store i64 %mantissa, ptr @source, align 1
  store i16 %exponent, ptr %inhi, align 1
  call void @copy80(ptr @source, ptr @destination)
  %m0 = load i64, ptr @destination, align 1
  %e0 = load i16, ptr %outhi, align 1
  %mok = icmp eq i64 %m0, %mantissa
  %eok = icmp eq i16 %e0, %exponent
  %ok = and i1 %mok, %eok
  call void @check(i1 %ok)
  call void @volatile80(ptr @source, ptr @destination)
  %m1 = load i64, ptr @destination, align 1
  %e1 = load i16, ptr %outhi, align 1
  %mok1 = icmp eq i64 %m1, %mantissa
  %eok1 = icmp eq i16 %e1, %exponent
  %ok1 = and i1 %mok1, %eok1
  call void @check(i1 %ok1)
  %pad = load i16, ptr %padding, align 1
  %padok = icmp eq i16 %pad, -21846
  call void @check(i1 %padok)
  ret void
}
define internal void @guarded() {
  %ps = call i32 @getpagesize()
  %page = zext i32 %ps to i64
  %total = shl i64 %page, 1
  %memory = call ptr @mmap(ptr null, i64 %total, i32 3, i32 34, i32 -1, i64 0)
  %bad = icmp eq ptr %memory, inttoptr (i64 -1 to ptr)
  br i1 %bad, label %failed, label %mapped
failed:
  call void @check(i1 false)
  ret void
mapped:
  %guard = getelementptr i8, ptr %memory, i64 %page
  %status = call i32 @mprotect(ptr %guard, i64 %page, i32 0)
  %protected = icmp eq i32 %status, 0
  call void @check(i1 %protected)
  %edge = getelementptr i8, ptr %guard, i64 -10
  %hi = getelementptr i8, ptr %edge, i64 8
  store i64 -9223372036854775808, ptr %edge, align 1
  store i16 16383, ptr %hi, align 1
  call void @copy80(ptr %edge, ptr @destination)
  call void @volatile80(ptr @destination, ptr %edge)
  %m = load i64, ptr %edge, align 1
  %e = load i16, ptr %hi, align 1
  %m_ok = icmp eq i64 %m, -9223372036854775808
  %e_ok = icmp eq i16 %e, 16383
  %both = and i1 %m_ok, %e_ok
  call void @check(i1 %both)
  %unmap = call i32 @munmap(ptr %memory, i64 %total)
  ret void
}
define internal void @intrinsics() {
  %inhi = getelementptr i8, ptr @source, i64 8
  %outhi = getelementptr i8, ptr @destination, i64 8
  store i64 -4611686018427387781, ptr @source, align 1
  store i16 -1, ptr %inhi, align 1
  call void @absolute80(ptr @source, ptr @destination)
  %m = load i64, ptr @destination, align 1
  %e = load i16, ptr %outhi, align 1
  %m_ok = icmp eq i64 %m, -4611686018427387781
  %e_ok = icmp eq i16 %e, 32767
  %both = and i1 %m_ok, %e_ok
  call void @check(i1 %both)
  call void @sign80(ptr @destination, ptr @source, ptr @destination)
  %signed = load i16, ptr %outhi, align 1
  %signok = icmp eq i16 %signed, -1
  call void @check(i1 %signok)
  store i64 -9223372036854775808, ptr @source, align 1
  store i16 28383, ptr %inhi, align 1
  call void @sqrt80(ptr @source, ptr @destination)
  %root_m = load i64, ptr @destination, align 1
  %root_e = load i16, ptr %outhi, align 1
  %root_mok = icmp eq i64 %root_m, -9223372036854775808
  %root_eok = icmp eq i16 %root_e, 22383
  %root_ok = and i1 %root_mok, %root_eok
  call void @check(i1 %root_ok)
  store i64 0, ptr @source, align 1
  store i16 -32768, ptr %inhi, align 1
  call void @sqrt80(ptr @source, ptr @destination)
  %zero_m = load i64, ptr @destination, align 1
  %zero_e = load i16, ptr %outhi, align 1
  %zero_mok = icmp eq i64 %zero_m, 0
  %zero_eok = icmp eq i16 %zero_e, -32768
  %zero_ok = and i1 %zero_mok, %zero_eok
  call void @check(i1 %zero_ok)
  ret void
}
define i32 @main() {
  call void @pattern(i64 0, i16 0)
  call void @pattern(i64 0, i16 32768)
  call void @pattern(i64 9223372036854775808, i16 16383)
  call void @pattern(i64 9223372036854775809, i16 16446)
  call void @pattern(i64 18446744073709551615, i16 32766)
  call void @pattern(i64 1, i16 0)
  call void @pattern(i64 9223372036854775808, i16 32767)
  call void @pattern(i64 13835058055282163835, i16 32767)
  call void @pattern(i64 9223372036854775931, i16 65535)
  %hi = getelementptr i8, ptr @source, i64 8
  store i64 -9223372036854775808, ptr @source, align 1
  store i16 16446, ptr %hi, align 1
  call void @add80(ptr @source, ptr @destination)
  %m = load i64, ptr @destination, align 1
  %ok = icmp eq i64 %m, -9223372036854775807
  call void @check(i1 %ok)
  call void @intrinsics()
  call void @guarded()
  %result = load i32, ptr @failures
  ret i32 %result
}
