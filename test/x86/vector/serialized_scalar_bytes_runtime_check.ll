target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"

declare i32 @puts(ptr)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
@bytes_name = private constant [22 x i8] c"serialized byte value\00"
@tail_name = private constant [22 x i8] c"serialization overrun\00"
declare void @partial_store(i32, ptr)
declare void @serialize_observed32(i32, ptr, ptr, ptr, ptr)
declare void @serialize16_increasing(i16, ptr)
declare void @serialize16_decreasing(i16, ptr)
declare void @serialize32_increasing(i32, ptr)
declare void @serialize32_decreasing(i32, ptr)
declare void @serialize64_increasing(i64, ptr)
declare void @serialize64_decreasing(i64, ptr)
define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}
define i32 @main() {
  %buffer = alloca [9 x i8], align 16

  call void @llvm.memset.p0.i64(ptr %buffer, i8 90, i64 9, i1 false)
  call void @serialize16_increasing(i16 8207, ptr %buffer)
  %p0 = getelementptr i8, ptr %buffer, i64 0
  %byte0 = load i8, ptr %p0
  %ok0 = icmp eq i8 %byte0, 15
  %e0 = call i32 @check(i1 %ok0, ptr @bytes_name)
  %sum0 = add i32 0, %e0
  %p1 = getelementptr i8, ptr %buffer, i64 1
  %byte1 = load i8, ptr %p1
  %ok1 = icmp eq i8 %byte1, 32
  %e1 = call i32 @check(i1 %ok1, ptr @bytes_name)
  %sum1 = add i32 %sum0, %e1
  %p2 = getelementptr i8, ptr %buffer, i64 2
  %byte2 = load i8, ptr %p2
  %ok2 = icmp eq i8 %byte2, 90
  %e2 = call i32 @check(i1 %ok2, ptr @tail_name)
  %sum2 = add i32 %sum1, %e2
  call void @llvm.memset.p0.i64(ptr %buffer, i8 90, i64 9, i1 false)
  call void @serialize16_decreasing(i16 8207, ptr %buffer)
  %p3 = getelementptr i8, ptr %buffer, i64 0
  %byte3 = load i8, ptr %p3
  %ok3 = icmp eq i8 %byte3, 32
  %e3 = call i32 @check(i1 %ok3, ptr @bytes_name)
  %sum3 = add i32 %sum2, %e3
  %p4 = getelementptr i8, ptr %buffer, i64 1
  %byte4 = load i8, ptr %p4
  %ok4 = icmp eq i8 %byte4, 15
  %e4 = call i32 @check(i1 %ok4, ptr @bytes_name)
  %sum4 = add i32 %sum3, %e4
  %p5 = getelementptr i8, ptr %buffer, i64 2
  %byte5 = load i8, ptr %p5
  %ok5 = icmp eq i8 %byte5, 90
  %e5 = call i32 @check(i1 %ok5, ptr @tail_name)
  %sum5 = add i32 %sum4, %e5
  call void @llvm.memset.p0.i64(ptr %buffer, i8 90, i64 9, i1 false)
  call void @serialize32_increasing(i32 1648435215, ptr %buffer)
  %p6 = getelementptr i8, ptr %buffer, i64 0
  %byte6 = load i8, ptr %p6
  %ok6 = icmp eq i8 %byte6, 15
  %e6 = call i32 @check(i1 %ok6, ptr @bytes_name)
  %sum6 = add i32 %sum5, %e6
  %p7 = getelementptr i8, ptr %buffer, i64 1
  %byte7 = load i8, ptr %p7
  %ok7 = icmp eq i8 %byte7, 32
  %e7 = call i32 @check(i1 %ok7, ptr @bytes_name)
  %sum7 = add i32 %sum6, %e7
  %p8 = getelementptr i8, ptr %buffer, i64 2
  %byte8 = load i8, ptr %p8
  %ok8 = icmp eq i8 %byte8, 65
  %e8 = call i32 @check(i1 %ok8, ptr @bytes_name)
  %sum8 = add i32 %sum7, %e8
  %p9 = getelementptr i8, ptr %buffer, i64 3
  %byte9 = load i8, ptr %p9
  %ok9 = icmp eq i8 %byte9, 98
  %e9 = call i32 @check(i1 %ok9, ptr @bytes_name)
  %sum9 = add i32 %sum8, %e9
  %p10 = getelementptr i8, ptr %buffer, i64 4
  %byte10 = load i8, ptr %p10
  %ok10 = icmp eq i8 %byte10, 90
  %e10 = call i32 @check(i1 %ok10, ptr @tail_name)
  %sum10 = add i32 %sum9, %e10
  call void @llvm.memset.p0.i64(ptr %buffer, i8 90, i64 9, i1 false)
  call void @serialize32_decreasing(i32 1648435215, ptr %buffer)
  %p11 = getelementptr i8, ptr %buffer, i64 0
  %byte11 = load i8, ptr %p11
  %ok11 = icmp eq i8 %byte11, 98
  %e11 = call i32 @check(i1 %ok11, ptr @bytes_name)
  %sum11 = add i32 %sum10, %e11
  %p12 = getelementptr i8, ptr %buffer, i64 1
  %byte12 = load i8, ptr %p12
  %ok12 = icmp eq i8 %byte12, 65
  %e12 = call i32 @check(i1 %ok12, ptr @bytes_name)
  %sum12 = add i32 %sum11, %e12
  %p13 = getelementptr i8, ptr %buffer, i64 2
  %byte13 = load i8, ptr %p13
  %ok13 = icmp eq i8 %byte13, 32
  %e13 = call i32 @check(i1 %ok13, ptr @bytes_name)
  %sum13 = add i32 %sum12, %e13
  %p14 = getelementptr i8, ptr %buffer, i64 3
  %byte14 = load i8, ptr %p14
  %ok14 = icmp eq i8 %byte14, 15
  %e14 = call i32 @check(i1 %ok14, ptr @bytes_name)
  %sum14 = add i32 %sum13, %e14
  %p15 = getelementptr i8, ptr %buffer, i64 4
  %byte15 = load i8, ptr %p15
  %ok15 = icmp eq i8 %byte15, 90
  %e15 = call i32 @check(i1 %ok15, ptr @tail_name)
  %sum15 = add i32 %sum14, %e15
  call void @llvm.memset.p0.i64(ptr %buffer, i8 90, i64 9, i1 false)
  call void @serialize64_increasing(i64 16628878083331530767, ptr %buffer)
  %p16 = getelementptr i8, ptr %buffer, i64 0
  %byte16 = load i8, ptr %p16
  %ok16 = icmp eq i8 %byte16, 15
  %e16 = call i32 @check(i1 %ok16, ptr @bytes_name)
  %sum16 = add i32 %sum15, %e16
  %p17 = getelementptr i8, ptr %buffer, i64 1
  %byte17 = load i8, ptr %p17
  %ok17 = icmp eq i8 %byte17, 32
  %e17 = call i32 @check(i1 %ok17, ptr @bytes_name)
  %sum17 = add i32 %sum16, %e17
  %p18 = getelementptr i8, ptr %buffer, i64 2
  %byte18 = load i8, ptr %p18
  %ok18 = icmp eq i8 %byte18, 65
  %e18 = call i32 @check(i1 %ok18, ptr @bytes_name)
  %sum18 = add i32 %sum17, %e18
  %p19 = getelementptr i8, ptr %buffer, i64 3
  %byte19 = load i8, ptr %p19
  %ok19 = icmp eq i8 %byte19, 98
  %e19 = call i32 @check(i1 %ok19, ptr @bytes_name)
  %sum19 = add i32 %sum18, %e19
  %p20 = getelementptr i8, ptr %buffer, i64 4
  %byte20 = load i8, ptr %p20
  %ok20 = icmp eq i8 %byte20, 131
  %e20 = call i32 @check(i1 %ok20, ptr @bytes_name)
  %sum20 = add i32 %sum19, %e20
  %p21 = getelementptr i8, ptr %buffer, i64 5
  %byte21 = load i8, ptr %p21
  %ok21 = icmp eq i8 %byte21, 164
  %e21 = call i32 @check(i1 %ok21, ptr @bytes_name)
  %sum21 = add i32 %sum20, %e21
  %p22 = getelementptr i8, ptr %buffer, i64 6
  %byte22 = load i8, ptr %p22
  %ok22 = icmp eq i8 %byte22, 197
  %e22 = call i32 @check(i1 %ok22, ptr @bytes_name)
  %sum22 = add i32 %sum21, %e22
  %p23 = getelementptr i8, ptr %buffer, i64 7
  %byte23 = load i8, ptr %p23
  %ok23 = icmp eq i8 %byte23, 230
  %e23 = call i32 @check(i1 %ok23, ptr @bytes_name)
  %sum23 = add i32 %sum22, %e23
  %p24 = getelementptr i8, ptr %buffer, i64 8
  %byte24 = load i8, ptr %p24
  %ok24 = icmp eq i8 %byte24, 90
  %e24 = call i32 @check(i1 %ok24, ptr @tail_name)
  %sum24 = add i32 %sum23, %e24
  call void @llvm.memset.p0.i64(ptr %buffer, i8 90, i64 9, i1 false)
  call void @serialize64_decreasing(i64 16628878083331530767, ptr %buffer)
  %p25 = getelementptr i8, ptr %buffer, i64 0
  %byte25 = load i8, ptr %p25
  %ok25 = icmp eq i8 %byte25, 230
  %e25 = call i32 @check(i1 %ok25, ptr @bytes_name)
  %sum25 = add i32 %sum24, %e25
  %p26 = getelementptr i8, ptr %buffer, i64 1
  %byte26 = load i8, ptr %p26
  %ok26 = icmp eq i8 %byte26, 197
  %e26 = call i32 @check(i1 %ok26, ptr @bytes_name)
  %sum26 = add i32 %sum25, %e26
  %p27 = getelementptr i8, ptr %buffer, i64 2
  %byte27 = load i8, ptr %p27
  %ok27 = icmp eq i8 %byte27, 164
  %e27 = call i32 @check(i1 %ok27, ptr @bytes_name)
  %sum27 = add i32 %sum26, %e27
  %p28 = getelementptr i8, ptr %buffer, i64 3
  %byte28 = load i8, ptr %p28
  %ok28 = icmp eq i8 %byte28, 131
  %e28 = call i32 @check(i1 %ok28, ptr @bytes_name)
  %sum28 = add i32 %sum27, %e28
  %p29 = getelementptr i8, ptr %buffer, i64 4
  %byte29 = load i8, ptr %p29
  %ok29 = icmp eq i8 %byte29, 98
  %e29 = call i32 @check(i1 %ok29, ptr @bytes_name)
  %sum29 = add i32 %sum28, %e29
  %p30 = getelementptr i8, ptr %buffer, i64 5
  %byte30 = load i8, ptr %p30
  %ok30 = icmp eq i8 %byte30, 65
  %e30 = call i32 @check(i1 %ok30, ptr @bytes_name)
  %sum30 = add i32 %sum29, %e30
  %p31 = getelementptr i8, ptr %buffer, i64 6
  %byte31 = load i8, ptr %p31
  %ok31 = icmp eq i8 %byte31, 32
  %e31 = call i32 @check(i1 %ok31, ptr @bytes_name)
  %sum31 = add i32 %sum30, %e31
  %p32 = getelementptr i8, ptr %buffer, i64 7
  %byte32 = load i8, ptr %p32
  %ok32 = icmp eq i8 %byte32, 15
  %e32 = call i32 @check(i1 %ok32, ptr @bytes_name)
  %sum32 = add i32 %sum31, %e32
  %p33 = getelementptr i8, ptr %buffer, i64 8
  %byte33 = load i8, ptr %p33
  %ok33 = icmp eq i8 %byte33, 90
  %e33 = call i32 @check(i1 %ok33, ptr @tail_name)
  %sum33 = add i32 %sum32, %e33
  call void @llvm.memset.p0.i64(ptr %buffer, i8 90, i64 9, i1 false)
  call void @partial_store(i32 1648435215, ptr %buffer)
  %p34 = getelementptr i8, ptr %buffer, i64 0
  %byte34 = load i8, ptr %p34
  %ok34 = icmp eq i8 %byte34, 15
  %e34 = call i32 @check(i1 %ok34, ptr @tail_name)
  %sum34 = add i32 %sum33, %e34
  %p35 = getelementptr i8, ptr %buffer, i64 1
  %byte35 = load i8, ptr %p35
  %ok35 = icmp eq i8 %byte35, 32
  %e35 = call i32 @check(i1 %ok35, ptr @tail_name)
  %sum35 = add i32 %sum34, %e35
  %p36 = getelementptr i8, ptr %buffer, i64 2
  %byte36 = load i8, ptr %p36
  %ok36 = icmp eq i8 %byte36, 65
  %e36 = call i32 @check(i1 %ok36, ptr @tail_name)
  %sum36 = add i32 %sum35, %e36
  %p37 = getelementptr i8, ptr %buffer, i64 3
  %byte37 = load i8, ptr %p37
  %ok37 = icmp eq i8 %byte37, 90
  %e37 = call i32 @check(i1 %ok37, ptr @tail_name)
  %sum37 = add i32 %sum36, %e37
  %chosen_slot = alloca i32, align 4
  %full_slot = alloca [4 x i32], align 16
  %splat_slot = alloca [4 x i32], align 16
  call void @serialize_observed32(i32 undef, ptr %buffer, ptr %chosen_slot, ptr %full_slot, ptr %splat_slot)
  %chosen = load i32, ptr %chosen_slot
  %expected0 = lshr i32 %chosen, 0
  %expected_byte0 = trunc i32 %expected0 to i8
  %bytes_ptr0 = getelementptr i8, ptr %buffer, i64 0
  %observed_byte0 = load i8, ptr %bytes_ptr0
  %full_ptr0 = getelementptr i32, ptr %full_slot, i64 0
  %observed_full0 = load i32, ptr %full_ptr0
  %splat_ptr0 = getelementptr i32, ptr %splat_slot, i64 0
  %observed_splat0 = load i32, ptr %splat_ptr0
  %byte_ok0 = icmp eq i8 %observed_byte0, %expected_byte0
  %full_ok0 = icmp eq i32 %observed_full0, %expected0
  %splat_ok0 = icmp eq i32 %observed_splat0, %chosen
  %both_ok0 = and i1 %byte_ok0, %full_ok0
  %all_ok0 = and i1 %both_ok0, %splat_ok0
  %observed_error0 = call i32 @check(i1 %all_ok0, ptr @bytes_name)
  %observed_sum0 = add i32 %sum37, %observed_error0
  %expected1 = lshr i32 %chosen, 8
  %expected_byte1 = trunc i32 %expected1 to i8
  %bytes_ptr1 = getelementptr i8, ptr %buffer, i64 1
  %observed_byte1 = load i8, ptr %bytes_ptr1
  %full_ptr1 = getelementptr i32, ptr %full_slot, i64 1
  %observed_full1 = load i32, ptr %full_ptr1
  %splat_ptr1 = getelementptr i32, ptr %splat_slot, i64 1
  %observed_splat1 = load i32, ptr %splat_ptr1
  %byte_ok1 = icmp eq i8 %observed_byte1, %expected_byte1
  %full_ok1 = icmp eq i32 %observed_full1, %expected1
  %splat_ok1 = icmp eq i32 %observed_splat1, %chosen
  %both_ok1 = and i1 %byte_ok1, %full_ok1
  %all_ok1 = and i1 %both_ok1, %splat_ok1
  %observed_error1 = call i32 @check(i1 %all_ok1, ptr @bytes_name)
  %observed_sum1 = add i32 %observed_sum0, %observed_error1
  %expected2 = lshr i32 %chosen, 16
  %expected_byte2 = trunc i32 %expected2 to i8
  %bytes_ptr2 = getelementptr i8, ptr %buffer, i64 2
  %observed_byte2 = load i8, ptr %bytes_ptr2
  %full_ptr2 = getelementptr i32, ptr %full_slot, i64 2
  %observed_full2 = load i32, ptr %full_ptr2
  %splat_ptr2 = getelementptr i32, ptr %splat_slot, i64 2
  %observed_splat2 = load i32, ptr %splat_ptr2
  %byte_ok2 = icmp eq i8 %observed_byte2, %expected_byte2
  %full_ok2 = icmp eq i32 %observed_full2, %expected2
  %splat_ok2 = icmp eq i32 %observed_splat2, %chosen
  %both_ok2 = and i1 %byte_ok2, %full_ok2
  %all_ok2 = and i1 %both_ok2, %splat_ok2
  %observed_error2 = call i32 @check(i1 %all_ok2, ptr @bytes_name)
  %observed_sum2 = add i32 %observed_sum1, %observed_error2
  %expected3 = lshr i32 %chosen, 24
  %expected_byte3 = trunc i32 %expected3 to i8
  %bytes_ptr3 = getelementptr i8, ptr %buffer, i64 3
  %observed_byte3 = load i8, ptr %bytes_ptr3
  %full_ptr3 = getelementptr i32, ptr %full_slot, i64 3
  %observed_full3 = load i32, ptr %full_ptr3
  %splat_ptr3 = getelementptr i32, ptr %splat_slot, i64 3
  %observed_splat3 = load i32, ptr %splat_ptr3
  %byte_ok3 = icmp eq i8 %observed_byte3, %expected_byte3
  %full_ok3 = icmp eq i32 %observed_full3, %expected3
  %splat_ok3 = icmp eq i32 %observed_splat3, %chosen
  %both_ok3 = and i1 %byte_ok3, %full_ok3
  %all_ok3 = and i1 %both_ok3, %splat_ok3
  %observed_error3 = call i32 @check(i1 %all_ok3, ptr @bytes_name)
  %observed_sum3 = add i32 %observed_sum2, %observed_error3
  ret i32 %observed_sum3
}
