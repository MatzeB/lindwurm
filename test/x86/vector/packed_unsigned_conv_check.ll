target triple = "x86_64-unknown-linux-gnu"
@ints = constant [8 x i32] [i32 0, i32 1, i32 16777217, i32 2147483647, i32 2147483648, i32 2147483777, i32 4294967040, i32 4294967295]
@floats = constant [8 x i32] [i32 0, i32 1071644672, i32 1266679808, i32 1325400063, i32 1325400064, i32 1325400065, i32 1333788671, i32 1120468992]
@doubles = constant [8 x i64] [i64 0, i64 4610560118520545280, i64 4715268810326671360, i64 4746794007246405632, i64 4746794007248502784, i64 4746794007786946560, i64 4751297606873776128, i64 4636772475726725120]
declare i32 @puts(ptr)
declare void @tofp_float2_0(ptr, ptr)
declare void @tou32_float2_0(ptr, ptr)
declare void @tofp_float4_0(ptr, ptr)
declare void @tou32_float4_0(ptr, ptr)
declare void @tofp_float8_0(ptr, ptr)
declare void @tou32_float8_0(ptr, ptr)
declare void @tofp_double2_0(ptr, ptr)
declare void @tou32_double2_0(ptr, ptr)
declare void @tofp_double4_0(ptr, ptr)
declare void @tou32_double4_0(ptr, ptr)
declare void @tofp_double8_0(ptr, ptr)
declare void @tou32_double8_0(ptr, ptr)
declare void @tofp_float2_1(ptr, ptr)
declare void @tou32_float2_1(ptr, ptr)
declare void @tofp_float4_1(ptr, ptr)
declare void @tou32_float4_1(ptr, ptr)
declare void @tofp_float8_1(ptr, ptr)
declare void @tou32_float8_1(ptr, ptr)
declare void @tofp_double2_1(ptr, ptr)
declare void @tou32_double2_1(ptr, ptr)
declare void @tofp_double4_1(ptr, ptr)
declare void @tou32_double4_1(ptr, ptr)
declare void @tofp_double8_1(ptr, ptr)
declare void @tou32_double8_1(ptr, ptr)
declare void @tofp_float2_2(ptr, ptr)
declare void @tou32_float2_2(ptr, ptr)
declare void @tofp_float4_2(ptr, ptr)
declare void @tou32_float4_2(ptr, ptr)
declare void @tofp_float8_2(ptr, ptr)
declare void @tou32_float8_2(ptr, ptr)
declare void @tofp_double2_2(ptr, ptr)
declare void @tou32_double2_2(ptr, ptr)
declare void @tofp_double4_2(ptr, ptr)
declare void @tou32_double4_2(ptr, ptr)
declare void @tofp_double8_2(ptr, ptr)
declare void @tou32_double8_2(ptr, ptr)
@name_tofp_float2_0 = private constant [14 x i8] c"tofp_float2_0\00"
@name_tou32_float2_0 = private constant [15 x i8] c"tou32_float2_0\00"
@name_tofp_float4_0 = private constant [14 x i8] c"tofp_float4_0\00"
@name_tou32_float4_0 = private constant [15 x i8] c"tou32_float4_0\00"
@name_tofp_float8_0 = private constant [14 x i8] c"tofp_float8_0\00"
@name_tou32_float8_0 = private constant [15 x i8] c"tou32_float8_0\00"
@name_tofp_double2_0 = private constant [15 x i8] c"tofp_double2_0\00"
@name_tou32_double2_0 = private constant [16 x i8] c"tou32_double2_0\00"
@name_tofp_double4_0 = private constant [15 x i8] c"tofp_double4_0\00"
@name_tou32_double4_0 = private constant [16 x i8] c"tou32_double4_0\00"
@name_tofp_double8_0 = private constant [15 x i8] c"tofp_double8_0\00"
@name_tou32_double8_0 = private constant [16 x i8] c"tou32_double8_0\00"
@name_tofp_float2_1 = private constant [14 x i8] c"tofp_float2_1\00"
@name_tou32_float2_1 = private constant [15 x i8] c"tou32_float2_1\00"
@name_tofp_float4_1 = private constant [14 x i8] c"tofp_float4_1\00"
@name_tou32_float4_1 = private constant [15 x i8] c"tou32_float4_1\00"
@name_tofp_float8_1 = private constant [14 x i8] c"tofp_float8_1\00"
@name_tou32_float8_1 = private constant [15 x i8] c"tou32_float8_1\00"
@name_tofp_double2_1 = private constant [15 x i8] c"tofp_double2_1\00"
@name_tou32_double2_1 = private constant [16 x i8] c"tou32_double2_1\00"
@name_tofp_double4_1 = private constant [15 x i8] c"tofp_double4_1\00"
@name_tou32_double4_1 = private constant [16 x i8] c"tou32_double4_1\00"
@name_tofp_double8_1 = private constant [15 x i8] c"tofp_double8_1\00"
@name_tou32_double8_1 = private constant [16 x i8] c"tou32_double8_1\00"
@name_tofp_float2_2 = private constant [14 x i8] c"tofp_float2_2\00"
@name_tou32_float2_2 = private constant [15 x i8] c"tou32_float2_2\00"
@name_tofp_float4_2 = private constant [14 x i8] c"tofp_float4_2\00"
@name_tou32_float4_2 = private constant [15 x i8] c"tou32_float4_2\00"
@name_tofp_float8_2 = private constant [14 x i8] c"tofp_float8_2\00"
@name_tou32_float8_2 = private constant [15 x i8] c"tou32_float8_2\00"
@name_tofp_double2_2 = private constant [15 x i8] c"tofp_double2_2\00"
@name_tou32_double2_2 = private constant [16 x i8] c"tou32_double2_2\00"
@name_tofp_double4_2 = private constant [15 x i8] c"tofp_double4_2\00"
@name_tou32_double4_2 = private constant [16 x i8] c"tou32_double4_2\00"
@name_tofp_double8_2 = private constant [15 x i8] c"tofp_double8_2\00"
@name_tou32_double8_2 = private constant [16 x i8] c"tou32_double8_2\00"
@expected_tofp_float = constant [8 x i32] [i32 0, i32 1065353216, i32 1266679808, i32 1325400064, i32 1325400064, i32 1325400065, i32 1333788671, i32 1333788672]
@expected_tou32_float = constant [8 x i32] [i32 0, i32 1, i32 16777216, i32 2147483520, i32 2147483648, i32 2147483904, i32 4294967040, i32 100]
@expected_tofp_double = constant [8 x i64] [i64 0, i64 4607182418800017408, i64 4715268810125344768, i64 4746794007244308480, i64 4746794007248502784, i64 4746794007519035392, i64 4751297606339002368, i64 4751297606873776128]
@expected_tou32_double = constant [8 x i32] [i32 0, i32 1, i32 16777217, i32 2147483647, i32 2147483648, i32 2147483904, i32 4294967295, i32 100]
define i32 @main() {
  %buffer = alloca [8 x i64], align 32
  call void @tofp_float2_0(ptr @ints, ptr %buffer)
  %bad0 = call i32 @check32(ptr %buffer, ptr @expected_tofp_float, i64 2, ptr @name_tofp_float2_0)
  call void @tou32_float2_0(ptr @floats, ptr %buffer)
  %bad1 = call i32 @check32(ptr %buffer, ptr @expected_tou32_float, i64 2, ptr @name_tou32_float2_0)
  %total1 = add i32 %bad0, %bad1
  call void @tofp_float4_0(ptr @ints, ptr %buffer)
  %bad2 = call i32 @check32(ptr %buffer, ptr @expected_tofp_float, i64 4, ptr @name_tofp_float4_0)
  %total2 = add i32 %total1, %bad2
  call void @tou32_float4_0(ptr @floats, ptr %buffer)
  %bad3 = call i32 @check32(ptr %buffer, ptr @expected_tou32_float, i64 4, ptr @name_tou32_float4_0)
  %total3 = add i32 %total2, %bad3
  call void @tofp_float8_0(ptr @ints, ptr %buffer)
  %bad4 = call i32 @check32(ptr %buffer, ptr @expected_tofp_float, i64 8, ptr @name_tofp_float8_0)
  %total4 = add i32 %total3, %bad4
  call void @tou32_float8_0(ptr @floats, ptr %buffer)
  %bad5 = call i32 @check32(ptr %buffer, ptr @expected_tou32_float, i64 8, ptr @name_tou32_float8_0)
  %total5 = add i32 %total4, %bad5
  call void @tofp_double2_0(ptr @ints, ptr %buffer)
  %bad6 = call i32 @check64(ptr %buffer, ptr @expected_tofp_double, i64 2, ptr @name_tofp_double2_0)
  %total6 = add i32 %total5, %bad6
  call void @tou32_double2_0(ptr @doubles, ptr %buffer)
  %bad7 = call i32 @check32(ptr %buffer, ptr @expected_tou32_double, i64 2, ptr @name_tou32_double2_0)
  %total7 = add i32 %total6, %bad7
  call void @tofp_double4_0(ptr @ints, ptr %buffer)
  %bad8 = call i32 @check64(ptr %buffer, ptr @expected_tofp_double, i64 4, ptr @name_tofp_double4_0)
  %total8 = add i32 %total7, %bad8
  call void @tou32_double4_0(ptr @doubles, ptr %buffer)
  %bad9 = call i32 @check32(ptr %buffer, ptr @expected_tou32_double, i64 4, ptr @name_tou32_double4_0)
  %total9 = add i32 %total8, %bad9
  call void @tofp_double8_0(ptr @ints, ptr %buffer)
  %bad10 = call i32 @check64(ptr %buffer, ptr @expected_tofp_double, i64 8, ptr @name_tofp_double8_0)
  %total10 = add i32 %total9, %bad10
  call void @tou32_double8_0(ptr @doubles, ptr %buffer)
  %bad11 = call i32 @check32(ptr %buffer, ptr @expected_tou32_double, i64 8, ptr @name_tou32_double8_0)
  %total11 = add i32 %total10, %bad11
  call void @tofp_float2_1(ptr @ints, ptr %buffer)
  %bad12 = call i32 @check32(ptr %buffer, ptr @expected_tofp_float, i64 2, ptr @name_tofp_float2_1)
  %total12 = add i32 %total11, %bad12
  call void @tou32_float2_1(ptr @floats, ptr %buffer)
  %bad13 = call i32 @check32(ptr %buffer, ptr @expected_tou32_float, i64 2, ptr @name_tou32_float2_1)
  %total13 = add i32 %total12, %bad13
  call void @tofp_float4_1(ptr @ints, ptr %buffer)
  %bad14 = call i32 @check32(ptr %buffer, ptr @expected_tofp_float, i64 4, ptr @name_tofp_float4_1)
  %total14 = add i32 %total13, %bad14
  call void @tou32_float4_1(ptr @floats, ptr %buffer)
  %bad15 = call i32 @check32(ptr %buffer, ptr @expected_tou32_float, i64 4, ptr @name_tou32_float4_1)
  %total15 = add i32 %total14, %bad15
  call void @tofp_float8_1(ptr @ints, ptr %buffer)
  %bad16 = call i32 @check32(ptr %buffer, ptr @expected_tofp_float, i64 8, ptr @name_tofp_float8_1)
  %total16 = add i32 %total15, %bad16
  call void @tou32_float8_1(ptr @floats, ptr %buffer)
  %bad17 = call i32 @check32(ptr %buffer, ptr @expected_tou32_float, i64 8, ptr @name_tou32_float8_1)
  %total17 = add i32 %total16, %bad17
  call void @tofp_double2_1(ptr @ints, ptr %buffer)
  %bad18 = call i32 @check64(ptr %buffer, ptr @expected_tofp_double, i64 2, ptr @name_tofp_double2_1)
  %total18 = add i32 %total17, %bad18
  call void @tou32_double2_1(ptr @doubles, ptr %buffer)
  %bad19 = call i32 @check32(ptr %buffer, ptr @expected_tou32_double, i64 2, ptr @name_tou32_double2_1)
  %total19 = add i32 %total18, %bad19
  call void @tofp_double4_1(ptr @ints, ptr %buffer)
  %bad20 = call i32 @check64(ptr %buffer, ptr @expected_tofp_double, i64 4, ptr @name_tofp_double4_1)
  %total20 = add i32 %total19, %bad20
  call void @tou32_double4_1(ptr @doubles, ptr %buffer)
  %bad21 = call i32 @check32(ptr %buffer, ptr @expected_tou32_double, i64 4, ptr @name_tou32_double4_1)
  %total21 = add i32 %total20, %bad21
  call void @tofp_double8_1(ptr @ints, ptr %buffer)
  %bad22 = call i32 @check64(ptr %buffer, ptr @expected_tofp_double, i64 8, ptr @name_tofp_double8_1)
  %total22 = add i32 %total21, %bad22
  call void @tou32_double8_1(ptr @doubles, ptr %buffer)
  %bad23 = call i32 @check32(ptr %buffer, ptr @expected_tou32_double, i64 8, ptr @name_tou32_double8_1)
  %total23 = add i32 %total22, %bad23
  call void @tofp_float2_2(ptr @ints, ptr %buffer)
  %bad24 = call i32 @check32(ptr %buffer, ptr @expected_tofp_float, i64 2, ptr @name_tofp_float2_2)
  %total24 = add i32 %total23, %bad24
  call void @tou32_float2_2(ptr @floats, ptr %buffer)
  %bad25 = call i32 @check32(ptr %buffer, ptr @expected_tou32_float, i64 2, ptr @name_tou32_float2_2)
  %total25 = add i32 %total24, %bad25
  call void @tofp_float4_2(ptr @ints, ptr %buffer)
  %bad26 = call i32 @check32(ptr %buffer, ptr @expected_tofp_float, i64 4, ptr @name_tofp_float4_2)
  %total26 = add i32 %total25, %bad26
  call void @tou32_float4_2(ptr @floats, ptr %buffer)
  %bad27 = call i32 @check32(ptr %buffer, ptr @expected_tou32_float, i64 4, ptr @name_tou32_float4_2)
  %total27 = add i32 %total26, %bad27
  call void @tofp_float8_2(ptr @ints, ptr %buffer)
  %bad28 = call i32 @check32(ptr %buffer, ptr @expected_tofp_float, i64 8, ptr @name_tofp_float8_2)
  %total28 = add i32 %total27, %bad28
  call void @tou32_float8_2(ptr @floats, ptr %buffer)
  %bad29 = call i32 @check32(ptr %buffer, ptr @expected_tou32_float, i64 8, ptr @name_tou32_float8_2)
  %total29 = add i32 %total28, %bad29
  call void @tofp_double2_2(ptr @ints, ptr %buffer)
  %bad30 = call i32 @check64(ptr %buffer, ptr @expected_tofp_double, i64 2, ptr @name_tofp_double2_2)
  %total30 = add i32 %total29, %bad30
  call void @tou32_double2_2(ptr @doubles, ptr %buffer)
  %bad31 = call i32 @check32(ptr %buffer, ptr @expected_tou32_double, i64 2, ptr @name_tou32_double2_2)
  %total31 = add i32 %total30, %bad31
  call void @tofp_double4_2(ptr @ints, ptr %buffer)
  %bad32 = call i32 @check64(ptr %buffer, ptr @expected_tofp_double, i64 4, ptr @name_tofp_double4_2)
  %total32 = add i32 %total31, %bad32
  call void @tou32_double4_2(ptr @doubles, ptr %buffer)
  %bad33 = call i32 @check32(ptr %buffer, ptr @expected_tou32_double, i64 4, ptr @name_tou32_double4_2)
  %total33 = add i32 %total32, %bad33
  call void @tofp_double8_2(ptr @ints, ptr %buffer)
  %bad34 = call i32 @check64(ptr %buffer, ptr @expected_tofp_double, i64 8, ptr @name_tofp_double8_2)
  %total34 = add i32 %total33, %bad34
  call void @tou32_double8_2(ptr @doubles, ptr %buffer)
  %bad35 = call i32 @check32(ptr %buffer, ptr @expected_tou32_double, i64 8, ptr @name_tou32_double8_2)
  %total35 = add i32 %total34, %bad35
  ret i32 %total35
}
define i32 @check32(ptr %actual, ptr %expected, i64 %n, ptr %name) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %match]
  %ap = getelementptr i32, ptr %actual, i64 %i
  %ep = getelementptr i32, ptr %expected, i64 %i
  %a = load i32, ptr %ap
  %e = load i32, ptr %ep
  %ok = icmp eq i32 %a, %e
  br i1 %ok, label %match, label %fail
match:
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %pass, label %loop
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}
define i32 @check64(ptr %actual, ptr %expected, i64 %n, ptr %name) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %match]
  %ap = getelementptr i64, ptr %actual, i64 %i
  %ep = getelementptr i64, ptr %expected, i64 %i
  %a = load i64, ptr %ap
  %e = load i64, ptr %ep
  %ok = icmp eq i64 %a, %e
  br i1 %ok, label %match, label %fail
match:
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %pass, label %loop
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}
