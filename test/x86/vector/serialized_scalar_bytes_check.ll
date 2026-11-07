target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"

declare i32 @puts(ptr)
declare void @serialize16_le_0(i16, ptr)
declare void @serialize16_be_0(i16, ptr)
declare void @serialize32_le_0(i32, ptr)
declare void @serialize32_be_0(i32, ptr)
declare void @serialize64_le_0(i64, ptr)
declare void @serialize64_be_0(i64, ptr)
declare void @serialize64_le_1(i64, ptr)
declare void @serialize64_be_1(i64, ptr)
declare void @serialize64_le_2(i64, ptr)
declare void @serialize64_be_2(i64, ptr)
declare void @serialize_repeated(i32, ptr)
declare void @serialize_shared(i64, ptr, ptr)
@name_serialize16_le_0 = private constant [17 x i8] c"serialize16_le_0\00"
@name_serialize16_be_0 = private constant [17 x i8] c"serialize16_be_0\00"
@name_serialize32_le_0 = private constant [17 x i8] c"serialize32_le_0\00"
@name_serialize32_be_0 = private constant [17 x i8] c"serialize32_be_0\00"
@name_serialize64_le_0 = private constant [17 x i8] c"serialize64_le_0\00"
@name_serialize64_be_0 = private constant [17 x i8] c"serialize64_be_0\00"
@name_serialize64_le_1 = private constant [17 x i8] c"serialize64_le_1\00"
@name_serialize64_be_1 = private constant [17 x i8] c"serialize64_be_1\00"
@name_serialize64_le_2 = private constant [17 x i8] c"serialize64_le_2\00"
@name_serialize64_be_2 = private constant [17 x i8] c"serialize64_be_2\00"
@repeated = private constant [9 x i8] c"repeated\00"
@shared = private constant [7 x i8] c"shared\00"

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  %buffer = alloca [16 x i8], align 16
  %out = getelementptr i8, ptr %buffer, i64 1
  %full = alloca [64 x i8], align 16
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize16_le_0(i16 0, ptr %out)
  %v0 = load i16, ptr %out, align 1
  %ok0 = icmp eq i16 %v0, 0
  %before0 = load i8, ptr %buffer, align 1
  %a0 = icmp eq i8 %before0, 90
  %end0 = getelementptr i8, ptr %out, i64 2
  %after0 = load i8, ptr %end0, align 1
  %b0 = icmp eq i8 %after0, 90
  %c0 = and i1 %a0, %b0
  %d0 = and i1 %ok0, %c0
  %error0 = call i32 @check(i1 %d0, ptr @name_serialize16_le_0)
  %sum0 = add i32 0, %error0
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize16_le_0(i16 65535, ptr %out)
  %v1 = load i16, ptr %out, align 1
  %ok1 = icmp eq i16 %v1, 65535
  %before1 = load i8, ptr %buffer, align 1
  %a1 = icmp eq i8 %before1, 90
  %end1 = getelementptr i8, ptr %out, i64 2
  %after1 = load i8, ptr %end1, align 1
  %b1 = icmp eq i8 %after1, 90
  %c1 = and i1 %a1, %b1
  %d1 = and i1 %ok1, %c1
  %error1 = call i32 @check(i1 %d1, ptr @name_serialize16_le_0)
  %sum1 = add i32 %sum0, %error1
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize16_le_0(i16 52719, ptr %out)
  %v2 = load i16, ptr %out, align 1
  %ok2 = icmp eq i16 %v2, 52719
  %before2 = load i8, ptr %buffer, align 1
  %a2 = icmp eq i8 %before2, 90
  %end2 = getelementptr i8, ptr %out, i64 2
  %after2 = load i8, ptr %end2, align 1
  %b2 = icmp eq i8 %after2, 90
  %c2 = and i1 %a2, %b2
  %d2 = and i1 %ok2, %c2
  %error2 = call i32 @check(i1 %d2, ptr @name_serialize16_le_0)
  %sum2 = add i32 %sum1, %error2
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize16_le_0(i16 32768, ptr %out)
  %v3 = load i16, ptr %out, align 1
  %ok3 = icmp eq i16 %v3, 32768
  %before3 = load i8, ptr %buffer, align 1
  %a3 = icmp eq i8 %before3, 90
  %end3 = getelementptr i8, ptr %out, i64 2
  %after3 = load i8, ptr %end3, align 1
  %b3 = icmp eq i8 %after3, 90
  %c3 = and i1 %a3, %b3
  %d3 = and i1 %ok3, %c3
  %error3 = call i32 @check(i1 %d3, ptr @name_serialize16_le_0)
  %sum3 = add i32 %sum2, %error3
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize16_be_0(i16 0, ptr %out)
  %v4 = load i16, ptr %out, align 1
  %ok4 = icmp eq i16 %v4, 0
  %before4 = load i8, ptr %buffer, align 1
  %a4 = icmp eq i8 %before4, 90
  %end4 = getelementptr i8, ptr %out, i64 2
  %after4 = load i8, ptr %end4, align 1
  %b4 = icmp eq i8 %after4, 90
  %c4 = and i1 %a4, %b4
  %d4 = and i1 %ok4, %c4
  %error4 = call i32 @check(i1 %d4, ptr @name_serialize16_be_0)
  %sum4 = add i32 %sum3, %error4
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize16_be_0(i16 65535, ptr %out)
  %v5 = load i16, ptr %out, align 1
  %ok5 = icmp eq i16 %v5, 65535
  %before5 = load i8, ptr %buffer, align 1
  %a5 = icmp eq i8 %before5, 90
  %end5 = getelementptr i8, ptr %out, i64 2
  %after5 = load i8, ptr %end5, align 1
  %b5 = icmp eq i8 %after5, 90
  %c5 = and i1 %a5, %b5
  %d5 = and i1 %ok5, %c5
  %error5 = call i32 @check(i1 %d5, ptr @name_serialize16_be_0)
  %sum5 = add i32 %sum4, %error5
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize16_be_0(i16 52719, ptr %out)
  %v6 = load i16, ptr %out, align 1
  %ok6 = icmp eq i16 %v6, 61389
  %before6 = load i8, ptr %buffer, align 1
  %a6 = icmp eq i8 %before6, 90
  %end6 = getelementptr i8, ptr %out, i64 2
  %after6 = load i8, ptr %end6, align 1
  %b6 = icmp eq i8 %after6, 90
  %c6 = and i1 %a6, %b6
  %d6 = and i1 %ok6, %c6
  %error6 = call i32 @check(i1 %d6, ptr @name_serialize16_be_0)
  %sum6 = add i32 %sum5, %error6
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize16_be_0(i16 32768, ptr %out)
  %v7 = load i16, ptr %out, align 1
  %ok7 = icmp eq i16 %v7, 128
  %before7 = load i8, ptr %buffer, align 1
  %a7 = icmp eq i8 %before7, 90
  %end7 = getelementptr i8, ptr %out, i64 2
  %after7 = load i8, ptr %end7, align 1
  %b7 = icmp eq i8 %after7, 90
  %c7 = and i1 %a7, %b7
  %d7 = and i1 %ok7, %c7
  %error7 = call i32 @check(i1 %d7, ptr @name_serialize16_be_0)
  %sum7 = add i32 %sum6, %error7
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize32_le_0(i32 0, ptr %out)
  %v8 = load i32, ptr %out, align 1
  %ok8 = icmp eq i32 %v8, 0
  %before8 = load i8, ptr %buffer, align 1
  %a8 = icmp eq i8 %before8, 90
  %end8 = getelementptr i8, ptr %out, i64 4
  %after8 = load i8, ptr %end8, align 1
  %b8 = icmp eq i8 %after8, 90
  %c8 = and i1 %a8, %b8
  %d8 = and i1 %ok8, %c8
  %error8 = call i32 @check(i1 %d8, ptr @name_serialize32_le_0)
  %sum8 = add i32 %sum7, %error8
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize32_le_0(i32 4294967295, ptr %out)
  %v9 = load i32, ptr %out, align 1
  %ok9 = icmp eq i32 %v9, 4294967295
  %before9 = load i8, ptr %buffer, align 1
  %a9 = icmp eq i8 %before9, 90
  %end9 = getelementptr i8, ptr %out, i64 4
  %after9 = load i8, ptr %end9, align 1
  %b9 = icmp eq i8 %after9, 90
  %c9 = and i1 %a9, %b9
  %d9 = and i1 %ok9, %c9
  %error9 = call i32 @check(i1 %d9, ptr @name_serialize32_le_0)
  %sum9 = add i32 %sum8, %error9
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize32_le_0(i32 2309737967, ptr %out)
  %v10 = load i32, ptr %out, align 1
  %ok10 = icmp eq i32 %v10, 2309737967
  %before10 = load i8, ptr %buffer, align 1
  %a10 = icmp eq i8 %before10, 90
  %end10 = getelementptr i8, ptr %out, i64 4
  %after10 = load i8, ptr %end10, align 1
  %b10 = icmp eq i8 %after10, 90
  %c10 = and i1 %a10, %b10
  %d10 = and i1 %ok10, %c10
  %error10 = call i32 @check(i1 %d10, ptr @name_serialize32_le_0)
  %sum10 = add i32 %sum9, %error10
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize32_le_0(i32 2147483648, ptr %out)
  %v11 = load i32, ptr %out, align 1
  %ok11 = icmp eq i32 %v11, 2147483648
  %before11 = load i8, ptr %buffer, align 1
  %a11 = icmp eq i8 %before11, 90
  %end11 = getelementptr i8, ptr %out, i64 4
  %after11 = load i8, ptr %end11, align 1
  %b11 = icmp eq i8 %after11, 90
  %c11 = and i1 %a11, %b11
  %d11 = and i1 %ok11, %c11
  %error11 = call i32 @check(i1 %d11, ptr @name_serialize32_le_0)
  %sum11 = add i32 %sum10, %error11
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize32_be_0(i32 0, ptr %out)
  %v12 = load i32, ptr %out, align 1
  %ok12 = icmp eq i32 %v12, 0
  %before12 = load i8, ptr %buffer, align 1
  %a12 = icmp eq i8 %before12, 90
  %end12 = getelementptr i8, ptr %out, i64 4
  %after12 = load i8, ptr %end12, align 1
  %b12 = icmp eq i8 %after12, 90
  %c12 = and i1 %a12, %b12
  %d12 = and i1 %ok12, %c12
  %error12 = call i32 @check(i1 %d12, ptr @name_serialize32_be_0)
  %sum12 = add i32 %sum11, %error12
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize32_be_0(i32 4294967295, ptr %out)
  %v13 = load i32, ptr %out, align 1
  %ok13 = icmp eq i32 %v13, 4294967295
  %before13 = load i8, ptr %buffer, align 1
  %a13 = icmp eq i8 %before13, 90
  %end13 = getelementptr i8, ptr %out, i64 4
  %after13 = load i8, ptr %end13, align 1
  %b13 = icmp eq i8 %after13, 90
  %c13 = and i1 %a13, %b13
  %d13 = and i1 %ok13, %c13
  %error13 = call i32 @check(i1 %d13, ptr @name_serialize32_be_0)
  %sum13 = add i32 %sum12, %error13
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize32_be_0(i32 2309737967, ptr %out)
  %v14 = load i32, ptr %out, align 1
  %ok14 = icmp eq i32 %v14, 4023233417
  %before14 = load i8, ptr %buffer, align 1
  %a14 = icmp eq i8 %before14, 90
  %end14 = getelementptr i8, ptr %out, i64 4
  %after14 = load i8, ptr %end14, align 1
  %b14 = icmp eq i8 %after14, 90
  %c14 = and i1 %a14, %b14
  %d14 = and i1 %ok14, %c14
  %error14 = call i32 @check(i1 %d14, ptr @name_serialize32_be_0)
  %sum14 = add i32 %sum13, %error14
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize32_be_0(i32 2147483648, ptr %out)
  %v15 = load i32, ptr %out, align 1
  %ok15 = icmp eq i32 %v15, 128
  %before15 = load i8, ptr %buffer, align 1
  %a15 = icmp eq i8 %before15, 90
  %end15 = getelementptr i8, ptr %out, i64 4
  %after15 = load i8, ptr %end15, align 1
  %b15 = icmp eq i8 %after15, 90
  %c15 = and i1 %a15, %b15
  %d15 = and i1 %ok15, %c15
  %error15 = call i32 @check(i1 %d15, ptr @name_serialize32_be_0)
  %sum15 = add i32 %sum14, %error15
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_le_0(i64 0, ptr %out)
  %v16 = load i64, ptr %out, align 1
  %ok16 = icmp eq i64 %v16, 0
  %before16 = load i8, ptr %buffer, align 1
  %a16 = icmp eq i8 %before16, 90
  %end16 = getelementptr i8, ptr %out, i64 8
  %after16 = load i8, ptr %end16, align 1
  %b16 = icmp eq i8 %after16, 90
  %c16 = and i1 %a16, %b16
  %d16 = and i1 %ok16, %c16
  %error16 = call i32 @check(i1 %d16, ptr @name_serialize64_le_0)
  %sum16 = add i32 %sum15, %error16
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_le_0(i64 18446744073709551615, ptr %out)
  %v17 = load i64, ptr %out, align 1
  %ok17 = icmp eq i64 %v17, 18446744073709551615
  %before17 = load i8, ptr %buffer, align 1
  %a17 = icmp eq i8 %before17, 90
  %end17 = getelementptr i8, ptr %out, i64 8
  %after17 = load i8, ptr %end17, align 1
  %b17 = icmp eq i8 %after17, 90
  %c17 = and i1 %a17, %b17
  %d17 = and i1 %ok17, %c17
  %error17 = call i32 @check(i1 %d17, ptr @name_serialize64_le_0)
  %sum17 = add i32 %sum16, %error17
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_le_0(i64 81985529216486895, ptr %out)
  %v18 = load i64, ptr %out, align 1
  %ok18 = icmp eq i64 %v18, 81985529216486895
  %before18 = load i8, ptr %buffer, align 1
  %a18 = icmp eq i8 %before18, 90
  %end18 = getelementptr i8, ptr %out, i64 8
  %after18 = load i8, ptr %end18, align 1
  %b18 = icmp eq i8 %after18, 90
  %c18 = and i1 %a18, %b18
  %d18 = and i1 %ok18, %c18
  %error18 = call i32 @check(i1 %d18, ptr @name_serialize64_le_0)
  %sum18 = add i32 %sum17, %error18
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_le_0(i64 9223372036854775808, ptr %out)
  %v19 = load i64, ptr %out, align 1
  %ok19 = icmp eq i64 %v19, 9223372036854775808
  %before19 = load i8, ptr %buffer, align 1
  %a19 = icmp eq i8 %before19, 90
  %end19 = getelementptr i8, ptr %out, i64 8
  %after19 = load i8, ptr %end19, align 1
  %b19 = icmp eq i8 %after19, 90
  %c19 = and i1 %a19, %b19
  %d19 = and i1 %ok19, %c19
  %error19 = call i32 @check(i1 %d19, ptr @name_serialize64_le_0)
  %sum19 = add i32 %sum18, %error19
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_be_0(i64 0, ptr %out)
  %v20 = load i64, ptr %out, align 1
  %ok20 = icmp eq i64 %v20, 0
  %before20 = load i8, ptr %buffer, align 1
  %a20 = icmp eq i8 %before20, 90
  %end20 = getelementptr i8, ptr %out, i64 8
  %after20 = load i8, ptr %end20, align 1
  %b20 = icmp eq i8 %after20, 90
  %c20 = and i1 %a20, %b20
  %d20 = and i1 %ok20, %c20
  %error20 = call i32 @check(i1 %d20, ptr @name_serialize64_be_0)
  %sum20 = add i32 %sum19, %error20
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_be_0(i64 18446744073709551615, ptr %out)
  %v21 = load i64, ptr %out, align 1
  %ok21 = icmp eq i64 %v21, 18446744073709551615
  %before21 = load i8, ptr %buffer, align 1
  %a21 = icmp eq i8 %before21, 90
  %end21 = getelementptr i8, ptr %out, i64 8
  %after21 = load i8, ptr %end21, align 1
  %b21 = icmp eq i8 %after21, 90
  %c21 = and i1 %a21, %b21
  %d21 = and i1 %ok21, %c21
  %error21 = call i32 @check(i1 %d21, ptr @name_serialize64_be_0)
  %sum21 = add i32 %sum20, %error21
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_be_0(i64 81985529216486895, ptr %out)
  %v22 = load i64, ptr %out, align 1
  %ok22 = icmp eq i64 %v22, 17279655951921914625
  %before22 = load i8, ptr %buffer, align 1
  %a22 = icmp eq i8 %before22, 90
  %end22 = getelementptr i8, ptr %out, i64 8
  %after22 = load i8, ptr %end22, align 1
  %b22 = icmp eq i8 %after22, 90
  %c22 = and i1 %a22, %b22
  %d22 = and i1 %ok22, %c22
  %error22 = call i32 @check(i1 %d22, ptr @name_serialize64_be_0)
  %sum22 = add i32 %sum21, %error22
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_be_0(i64 9223372036854775808, ptr %out)
  %v23 = load i64, ptr %out, align 1
  %ok23 = icmp eq i64 %v23, 128
  %before23 = load i8, ptr %buffer, align 1
  %a23 = icmp eq i8 %before23, 90
  %end23 = getelementptr i8, ptr %out, i64 8
  %after23 = load i8, ptr %end23, align 1
  %b23 = icmp eq i8 %after23, 90
  %c23 = and i1 %a23, %b23
  %d23 = and i1 %ok23, %c23
  %error23 = call i32 @check(i1 %d23, ptr @name_serialize64_be_0)
  %sum23 = add i32 %sum22, %error23
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_le_1(i64 0, ptr %out)
  %v24 = load i64, ptr %out, align 1
  %ok24 = icmp eq i64 %v24, 0
  %before24 = load i8, ptr %buffer, align 1
  %a24 = icmp eq i8 %before24, 90
  %end24 = getelementptr i8, ptr %out, i64 8
  %after24 = load i8, ptr %end24, align 1
  %b24 = icmp eq i8 %after24, 90
  %c24 = and i1 %a24, %b24
  %d24 = and i1 %ok24, %c24
  %error24 = call i32 @check(i1 %d24, ptr @name_serialize64_le_1)
  %sum24 = add i32 %sum23, %error24
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_le_1(i64 18446744073709551615, ptr %out)
  %v25 = load i64, ptr %out, align 1
  %ok25 = icmp eq i64 %v25, 18446744073709551615
  %before25 = load i8, ptr %buffer, align 1
  %a25 = icmp eq i8 %before25, 90
  %end25 = getelementptr i8, ptr %out, i64 8
  %after25 = load i8, ptr %end25, align 1
  %b25 = icmp eq i8 %after25, 90
  %c25 = and i1 %a25, %b25
  %d25 = and i1 %ok25, %c25
  %error25 = call i32 @check(i1 %d25, ptr @name_serialize64_le_1)
  %sum25 = add i32 %sum24, %error25
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_le_1(i64 81985529216486895, ptr %out)
  %v26 = load i64, ptr %out, align 1
  %ok26 = icmp eq i64 %v26, 81985529216486895
  %before26 = load i8, ptr %buffer, align 1
  %a26 = icmp eq i8 %before26, 90
  %end26 = getelementptr i8, ptr %out, i64 8
  %after26 = load i8, ptr %end26, align 1
  %b26 = icmp eq i8 %after26, 90
  %c26 = and i1 %a26, %b26
  %d26 = and i1 %ok26, %c26
  %error26 = call i32 @check(i1 %d26, ptr @name_serialize64_le_1)
  %sum26 = add i32 %sum25, %error26
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_le_1(i64 9223372036854775808, ptr %out)
  %v27 = load i64, ptr %out, align 1
  %ok27 = icmp eq i64 %v27, 9223372036854775808
  %before27 = load i8, ptr %buffer, align 1
  %a27 = icmp eq i8 %before27, 90
  %end27 = getelementptr i8, ptr %out, i64 8
  %after27 = load i8, ptr %end27, align 1
  %b27 = icmp eq i8 %after27, 90
  %c27 = and i1 %a27, %b27
  %d27 = and i1 %ok27, %c27
  %error27 = call i32 @check(i1 %d27, ptr @name_serialize64_le_1)
  %sum27 = add i32 %sum26, %error27
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_be_1(i64 0, ptr %out)
  %v28 = load i64, ptr %out, align 1
  %ok28 = icmp eq i64 %v28, 0
  %before28 = load i8, ptr %buffer, align 1
  %a28 = icmp eq i8 %before28, 90
  %end28 = getelementptr i8, ptr %out, i64 8
  %after28 = load i8, ptr %end28, align 1
  %b28 = icmp eq i8 %after28, 90
  %c28 = and i1 %a28, %b28
  %d28 = and i1 %ok28, %c28
  %error28 = call i32 @check(i1 %d28, ptr @name_serialize64_be_1)
  %sum28 = add i32 %sum27, %error28
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_be_1(i64 18446744073709551615, ptr %out)
  %v29 = load i64, ptr %out, align 1
  %ok29 = icmp eq i64 %v29, 18446744073709551615
  %before29 = load i8, ptr %buffer, align 1
  %a29 = icmp eq i8 %before29, 90
  %end29 = getelementptr i8, ptr %out, i64 8
  %after29 = load i8, ptr %end29, align 1
  %b29 = icmp eq i8 %after29, 90
  %c29 = and i1 %a29, %b29
  %d29 = and i1 %ok29, %c29
  %error29 = call i32 @check(i1 %d29, ptr @name_serialize64_be_1)
  %sum29 = add i32 %sum28, %error29
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_be_1(i64 81985529216486895, ptr %out)
  %v30 = load i64, ptr %out, align 1
  %ok30 = icmp eq i64 %v30, 17279655951921914625
  %before30 = load i8, ptr %buffer, align 1
  %a30 = icmp eq i8 %before30, 90
  %end30 = getelementptr i8, ptr %out, i64 8
  %after30 = load i8, ptr %end30, align 1
  %b30 = icmp eq i8 %after30, 90
  %c30 = and i1 %a30, %b30
  %d30 = and i1 %ok30, %c30
  %error30 = call i32 @check(i1 %d30, ptr @name_serialize64_be_1)
  %sum30 = add i32 %sum29, %error30
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_be_1(i64 9223372036854775808, ptr %out)
  %v31 = load i64, ptr %out, align 1
  %ok31 = icmp eq i64 %v31, 128
  %before31 = load i8, ptr %buffer, align 1
  %a31 = icmp eq i8 %before31, 90
  %end31 = getelementptr i8, ptr %out, i64 8
  %after31 = load i8, ptr %end31, align 1
  %b31 = icmp eq i8 %after31, 90
  %c31 = and i1 %a31, %b31
  %d31 = and i1 %ok31, %c31
  %error31 = call i32 @check(i1 %d31, ptr @name_serialize64_be_1)
  %sum31 = add i32 %sum30, %error31
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_le_2(i64 0, ptr %out)
  %v32 = load i64, ptr %out, align 1
  %ok32 = icmp eq i64 %v32, 0
  %before32 = load i8, ptr %buffer, align 1
  %a32 = icmp eq i8 %before32, 90
  %end32 = getelementptr i8, ptr %out, i64 8
  %after32 = load i8, ptr %end32, align 1
  %b32 = icmp eq i8 %after32, 90
  %c32 = and i1 %a32, %b32
  %d32 = and i1 %ok32, %c32
  %error32 = call i32 @check(i1 %d32, ptr @name_serialize64_le_2)
  %sum32 = add i32 %sum31, %error32
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_le_2(i64 18446744073709551615, ptr %out)
  %v33 = load i64, ptr %out, align 1
  %ok33 = icmp eq i64 %v33, 18446744073709551615
  %before33 = load i8, ptr %buffer, align 1
  %a33 = icmp eq i8 %before33, 90
  %end33 = getelementptr i8, ptr %out, i64 8
  %after33 = load i8, ptr %end33, align 1
  %b33 = icmp eq i8 %after33, 90
  %c33 = and i1 %a33, %b33
  %d33 = and i1 %ok33, %c33
  %error33 = call i32 @check(i1 %d33, ptr @name_serialize64_le_2)
  %sum33 = add i32 %sum32, %error33
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_le_2(i64 81985529216486895, ptr %out)
  %v34 = load i64, ptr %out, align 1
  %ok34 = icmp eq i64 %v34, 81985529216486895
  %before34 = load i8, ptr %buffer, align 1
  %a34 = icmp eq i8 %before34, 90
  %end34 = getelementptr i8, ptr %out, i64 8
  %after34 = load i8, ptr %end34, align 1
  %b34 = icmp eq i8 %after34, 90
  %c34 = and i1 %a34, %b34
  %d34 = and i1 %ok34, %c34
  %error34 = call i32 @check(i1 %d34, ptr @name_serialize64_le_2)
  %sum34 = add i32 %sum33, %error34
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_le_2(i64 9223372036854775808, ptr %out)
  %v35 = load i64, ptr %out, align 1
  %ok35 = icmp eq i64 %v35, 9223372036854775808
  %before35 = load i8, ptr %buffer, align 1
  %a35 = icmp eq i8 %before35, 90
  %end35 = getelementptr i8, ptr %out, i64 8
  %after35 = load i8, ptr %end35, align 1
  %b35 = icmp eq i8 %after35, 90
  %c35 = and i1 %a35, %b35
  %d35 = and i1 %ok35, %c35
  %error35 = call i32 @check(i1 %d35, ptr @name_serialize64_le_2)
  %sum35 = add i32 %sum34, %error35
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_be_2(i64 0, ptr %out)
  %v36 = load i64, ptr %out, align 1
  %ok36 = icmp eq i64 %v36, 0
  %before36 = load i8, ptr %buffer, align 1
  %a36 = icmp eq i8 %before36, 90
  %end36 = getelementptr i8, ptr %out, i64 8
  %after36 = load i8, ptr %end36, align 1
  %b36 = icmp eq i8 %after36, 90
  %c36 = and i1 %a36, %b36
  %d36 = and i1 %ok36, %c36
  %error36 = call i32 @check(i1 %d36, ptr @name_serialize64_be_2)
  %sum36 = add i32 %sum35, %error36
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_be_2(i64 18446744073709551615, ptr %out)
  %v37 = load i64, ptr %out, align 1
  %ok37 = icmp eq i64 %v37, 18446744073709551615
  %before37 = load i8, ptr %buffer, align 1
  %a37 = icmp eq i8 %before37, 90
  %end37 = getelementptr i8, ptr %out, i64 8
  %after37 = load i8, ptr %end37, align 1
  %b37 = icmp eq i8 %after37, 90
  %c37 = and i1 %a37, %b37
  %d37 = and i1 %ok37, %c37
  %error37 = call i32 @check(i1 %d37, ptr @name_serialize64_be_2)
  %sum37 = add i32 %sum36, %error37
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_be_2(i64 81985529216486895, ptr %out)
  %v38 = load i64, ptr %out, align 1
  %ok38 = icmp eq i64 %v38, 17279655951921914625
  %before38 = load i8, ptr %buffer, align 1
  %a38 = icmp eq i8 %before38, 90
  %end38 = getelementptr i8, ptr %out, i64 8
  %after38 = load i8, ptr %end38, align 1
  %b38 = icmp eq i8 %after38, 90
  %c38 = and i1 %a38, %b38
  %d38 = and i1 %ok38, %c38
  %error38 = call i32 @check(i1 %d38, ptr @name_serialize64_be_2)
  %sum38 = add i32 %sum37, %error38
  store i128 120099658913272398869426332034741721690, ptr %buffer, align 16
  call void @serialize64_be_2(i64 9223372036854775808, ptr %out)
  %v39 = load i64, ptr %out, align 1
  %ok39 = icmp eq i64 %v39, 128
  %before39 = load i8, ptr %buffer, align 1
  %a39 = icmp eq i8 %before39, 90
  %end39 = getelementptr i8, ptr %out, i64 8
  %after39 = load i8, ptr %end39, align 1
  %b39 = icmp eq i8 %after39, 90
  %c39 = and i1 %a39, %b39
  %d39 = and i1 %ok39, %c39
  %error39 = call i32 @check(i1 %d39, ptr @name_serialize64_be_2)
  %sum39 = add i32 %sum38, %error39
  call void @serialize_repeated(i32 19088743, ptr %out)
  %repeated_value = load i32, ptr %out, align 1
  %repeated_ok = icmp eq i32 %repeated_value, 1162158849
  %repeated_error = call i32 @check(i1 %repeated_ok, ptr @repeated)
  %repeated_sum = add i32 %sum39, %repeated_error
  call void @serialize_shared(i64 81985529216486895, ptr %out, ptr %full)
  %shared_value = load i64, ptr %out, align 1
  %shared_ok = icmp eq i64 %shared_value, 17279655951921914625
  %p0 = getelementptr i64, ptr %full, i64 0
  %q0 = load i64, ptr %p0, align 1
  %r0 = icmp eq i64 %q0, 1
  %s0 = and i1 %shared_ok, %r0
  %p1 = getelementptr i64, ptr %full, i64 1
  %q1 = load i64, ptr %p1, align 1
  %r1 = icmp eq i64 %q1, 291
  %s1 = and i1 %s0, %r1
  %p2 = getelementptr i64, ptr %full, i64 2
  %q2 = load i64, ptr %p2, align 1
  %r2 = icmp eq i64 %q2, 74565
  %s2 = and i1 %s1, %r2
  %p3 = getelementptr i64, ptr %full, i64 3
  %q3 = load i64, ptr %p3, align 1
  %r3 = icmp eq i64 %q3, 19088743
  %s3 = and i1 %s2, %r3
  %p4 = getelementptr i64, ptr %full, i64 4
  %q4 = load i64, ptr %p4, align 1
  %r4 = icmp eq i64 %q4, 4886718345
  %s4 = and i1 %s3, %r4
  %p5 = getelementptr i64, ptr %full, i64 5
  %q5 = load i64, ptr %p5, align 1
  %r5 = icmp eq i64 %q5, 1250999896491
  %s5 = and i1 %s4, %r5
  %p6 = getelementptr i64, ptr %full, i64 6
  %q6 = load i64, ptr %p6, align 1
  %r6 = icmp eq i64 %q6, 320255973501901
  %s6 = and i1 %s5, %r6
  %p7 = getelementptr i64, ptr %full, i64 7
  %q7 = load i64, ptr %p7, align 1
  %r7 = icmp eq i64 %q7, 81985529216486895
  %s7 = and i1 %s6, %r7
  %shared_error = call i32 @check(i1 %s7, ptr @shared)
  %total = add i32 %repeated_sum, %shared_error
  ret i32 %total
}
