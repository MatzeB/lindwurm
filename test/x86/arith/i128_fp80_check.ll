target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare x86_fp80 @from_signed(i128)
declare x86_fp80 @from_unsigned(i128)
declare i128 @to_signed(x86_fp80)
declare i128 @to_unsigned(x86_fp80)
declare void @lanes(ptr, ptr)
declare i32 @puts(ptr)
@failures = internal global i32 0

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}

; The bits, which tell zeros and roundings apart.
define internal void @check_float(x86_fp80 %value, x86_fp80 %expected, ptr %name) {
  %a = bitcast x86_fp80 %value to i80
  %b = bitcast x86_fp80 %expected to i80
  %ok = icmp eq i80 %a, %b
  call void @check(i1 %ok, ptr %name)
  ret void
}

@n0 = private constant [14 x i8] c"from_signed.0\00"
@n1 = private constant [16 x i8] c"from_unsigned.0\00"
@n2 = private constant [14 x i8] c"from_signed.1\00"
@n3 = private constant [16 x i8] c"from_unsigned.1\00"
@n4 = private constant [14 x i8] c"from_signed.2\00"
@n5 = private constant [16 x i8] c"from_unsigned.2\00"
@n6 = private constant [14 x i8] c"from_signed.3\00"
@n7 = private constant [16 x i8] c"from_unsigned.3\00"
@n8 = private constant [14 x i8] c"from_signed.4\00"
@n9 = private constant [16 x i8] c"from_unsigned.4\00"
@n10 = private constant [14 x i8] c"from_signed.5\00"
@n11 = private constant [16 x i8] c"from_unsigned.5\00"
@n12 = private constant [14 x i8] c"from_signed.6\00"
@n13 = private constant [16 x i8] c"from_unsigned.6\00"
@n14 = private constant [14 x i8] c"from_signed.7\00"
@n15 = private constant [16 x i8] c"from_unsigned.7\00"
@n16 = private constant [12 x i8] c"to_signed.0\00"
@n17 = private constant [12 x i8] c"to_signed.1\00"
@n18 = private constant [12 x i8] c"to_signed.2\00"
@n19 = private constant [12 x i8] c"to_signed.3\00"
@n20 = private constant [12 x i8] c"to_signed.4\00"
@n21 = private constant [12 x i8] c"to_signed.5\00"
@n22 = private constant [14 x i8] c"to_unsigned.0\00"
@n23 = private constant [14 x i8] c"to_unsigned.1\00"
@n24 = private constant [14 x i8] c"to_unsigned.2\00"
@n25 = private constant [14 x i8] c"to_unsigned.3\00"
@n26 = private constant [14 x i8] c"to_unsigned.4\00"
@n27 = private constant [6 x i8] c"lanes\00"

define i32 @main() {
  %r0 = call x86_fp80 @from_signed(i128 0)
  call void @check_float(x86_fp80 %r0, x86_fp80 0xK00000000000000000000, ptr @n0)
  %r1 = call x86_fp80 @from_unsigned(i128 0)
  call void @check_float(x86_fp80 %r1, x86_fp80 0xK00000000000000000000, ptr @n1)
  %r2 = call x86_fp80 @from_signed(i128 1)
  call void @check_float(x86_fp80 %r2, x86_fp80 0xK3FFF8000000000000000, ptr @n2)
  %r3 = call x86_fp80 @from_unsigned(i128 1)
  call void @check_float(x86_fp80 %r3, x86_fp80 0xK3FFF8000000000000000, ptr @n3)
  %r4 = call x86_fp80 @from_signed(i128 -1)
  call void @check_float(x86_fp80 %r4, x86_fp80 0xKBFFF8000000000000000, ptr @n4)
  %r5 = call x86_fp80 @from_unsigned(i128 -1)
  call void @check_float(x86_fp80 %r5, x86_fp80 0xK407F8000000000000000, ptr @n5)
  %r6 = call x86_fp80 @from_signed(i128 18446744073709551617)
  call void @check_float(x86_fp80 %r6, x86_fp80 0xK403F8000000000000000, ptr @n6)
  %r7 = call x86_fp80 @from_unsigned(i128 18446744073709551617)
  call void @check_float(x86_fp80 %r7, x86_fp80 0xK403F8000000000000000, ptr @n7)
  %r8 = call x86_fp80 @from_signed(i128 1267650600228229401565422682112)
  call void @check_float(x86_fp80 %r8, x86_fp80 0xK40638000000000000000, ptr @n8)
  %r9 = call x86_fp80 @from_unsigned(i128 1267650600228229401565422682112)
  call void @check_float(x86_fp80 %r9, x86_fp80 0xK40638000000000000000, ptr @n9)
  %r10 = call x86_fp80 @from_signed(i128 1267650600228229401565422682113)
  call void @check_float(x86_fp80 %r10, x86_fp80 0xK40638000000000000001, ptr @n10)
  %r11 = call x86_fp80 @from_unsigned(i128 1267650600228229401565422682113)
  call void @check_float(x86_fp80 %r11, x86_fp80 0xK40638000000000000001, ptr @n11)
  %r12 = call x86_fp80 @from_signed(i128 -170141183460469231731687303715884105728)
  call void @check_float(x86_fp80 %r12, x86_fp80 0xKC07E8000000000000000, ptr @n12)
  %r13 = call x86_fp80 @from_unsigned(i128 -170141183460469231731687303715884105728)
  call void @check_float(x86_fp80 %r13, x86_fp80 0xK407E8000000000000000, ptr @n13)
  %r14 = call x86_fp80 @from_signed(i128 170141183460469231731687303715884105727)
  call void @check_float(x86_fp80 %r14, x86_fp80 0xK407E8000000000000000, ptr @n14)
  %r15 = call x86_fp80 @from_unsigned(i128 170141183460469231731687303715884105727)
  call void @check_float(x86_fp80 %r15, x86_fp80 0xK407E8000000000000000, ptr @n15)
  %r16 = call i128 @to_signed(x86_fp80 0xK00000000000000000000)
  %c16 = icmp eq i128 %r16, 0
  call void @check(i1 %c16, ptr @n16)
  %r17 = call i128 @to_signed(x86_fp80 0xK3FFF8000000000000000)
  %c17 = icmp eq i128 %r17, 1
  call void @check(i1 %c17, ptr @n17)
  %r18 = call i128 @to_signed(x86_fp80 0xKBFFF8000000000000000)
  %c18 = icmp eq i128 %r18, -1
  call void @check(i1 %c18, ptr @n18)
  %r19 = call i128 @to_signed(x86_fp80 0xK403F8000000000000001)
  %c19 = icmp eq i128 %r19, 18446744073709551618
  call void @check(i1 %c19, ptr @n19)
  %r20 = call i128 @to_signed(x86_fp80 0xKC07E8000000000000000)
  %c20 = icmp eq i128 %r20, -170141183460469231731687303715884105728
  call void @check(i1 %c20, ptr @n20)
  %r21 = call i128 @to_signed(x86_fp80 0xK407D8000000000000080)
  %c21 = icmp eq i128 %r21, 85070591730234617046435272575353356288
  call void @check(i1 %c21, ptr @n21)
  %r22 = call i128 @to_unsigned(x86_fp80 0xK00000000000000000000)
  %c22 = icmp eq i128 %r22, 0
  call void @check(i1 %c22, ptr @n22)
  %r23 = call i128 @to_unsigned(x86_fp80 0xK3FFF8000000000000000)
  %c23 = icmp eq i128 %r23, 1
  call void @check(i1 %c23, ptr @n23)
  %r24 = call i128 @to_unsigned(x86_fp80 0xK403F8000000000000001)
  %c24 = icmp eq i128 %r24, 18446744073709551618
  call void @check(i1 %c24, ptr @n24)
  %r25 = call i128 @to_unsigned(x86_fp80 0xK407E8000000000000000)
  %c25 = icmp eq i128 %r25, -170141183460469231731687303715884105728
  call void @check(i1 %c25, ptr @n25)
  %r26 = call i128 @to_unsigned(x86_fp80 0xK407EFFFFFFFFFFFFFFFF)
  %c26 = icmp eq i128 %r26, -18446744073709551616
  call void @check(i1 %c26, ptr @n26)
  %in = alloca <2 x i128>, align 32
  %out = alloca x86_fp80, align 16
  store <2 x i128> <i128 1180591620717411303424, i128 -3>, ptr %in, align 32
  call void @lanes(ptr %in, ptr %out)
  %sum = load x86_fp80, ptr %out, align 16
  call void @check_float(x86_fp80 %sum, x86_fp80 0xK40458000000000000000, ptr @n27)
  %count = load i32, ptr @failures
  ret i32 %count
}
