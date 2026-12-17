; Checks address_vectors.ll against the addresses read from memory.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
declare i32 @puts(ptr)
@table = global [8 x i32] zeroinitializer
@other = global i32 0
@addresses = global [2 x ptr] [ptr @table, ptr @other]
declare void @cast_whole(ptr)
@name.cast_whole = private constant [11 x i8] c"cast_whole\00"
declare void @add_whole(ptr)
@name.add_whole = private constant [10 x i8] c"add_whole\00"
declare void @narrow_whole(ptr)
@name.narrow_whole = private constant [13 x i8] c"narrow_whole\00"
declare void @numbers(ptr)
@name.numbers = private constant [8 x i8] c"numbers\00"
declare void @difference(ptr)
@name.difference = private constant [11 x i8] c"difference\00"
declare void @difference_narrow(ptr)
@name.difference_narrow = private constant [18 x i8] c"difference_narrow\00"
declare void @regroup(ptr)
@name.regroup = private constant [8 x i8] c"regroup\00"
declare void @regroup_wide(ptr)
@name.regroup_wide = private constant [13 x i8] c"regroup_wide\00"
declare void @regroup_below(ptr)
@name.regroup_below = private constant [14 x i8] c"regroup_below\00"
declare void @regroup_numbers(ptr)
@name.regroup_numbers = private constant [16 x i8] c"regroup_numbers\00"
declare void @regroup_lane(ptr)
@name.regroup_lane = private constant [13 x i8] c"regroup_lane\00"
declare void @member(ptr)
@name.member = private constant [7 x i8] c"member\00"
declare void @splat_narrow(ptr)
@name.splat_narrow = private constant [13 x i8] c"splat_narrow\00"
declare void @splat_pointer(ptr)
@name.splat_pointer = private constant [14 x i8] c"splat_pointer\00"
declare void @in_loop(ptr, i64)
@name.in_loop = private constant [8 x i8] c"in_loop\00"
define internal i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %good, label %bad
bad:
  %p = call i32 @puts(ptr %name)
  ret i32 1
good:
  ret i32 0
}
define i32 @main() {
  %buffer = alloca [4 x i64], align 32
  %pa = load volatile ptr, ptr @addresses
  %slot = getelementptr i8, ptr @addresses, i64 8
  %pb = load volatile ptr, ptr %slot
  %a = ptrtoint ptr %pa to i64
  %b = ptrtoint ptr %pb to i64
  %a.low = and i64 %a, 4294967295
  %b.high = shl i64 %b, 32
  %low = or i64 %a.low, %b.high
  %d = sub i64 %a, %b
  %d.high = shl i64 %d, 32
  %high = or i64 %d.high, 1
  %sum.0 = add i32 0, 0
  call void @cast_whole(ptr %buffer)
  %p1 = getelementptr i64, ptr %buffer, i64 0
  %v1 = load i64, ptr %p1
  %c1 = icmp eq i64 %v1, %a
  %f1 = call i32 @check(i1 %c1, ptr @name.cast_whole)
  %sum.1 = add i32 %sum.0, %f1
  %p2 = getelementptr i64, ptr %buffer, i64 1
  %v2 = load i64, ptr %p2
  %c2 = icmp eq i64 %v2, %b
  %f2 = call i32 @check(i1 %c2, ptr @name.cast_whole)
  %sum.2 = add i32 %sum.1, %f2
  call void @add_whole(ptr %buffer)
  %e3 = add i64 %a, 1
  %p3 = getelementptr i64, ptr %buffer, i64 0
  %v3 = load i64, ptr %p3
  %c3 = icmp eq i64 %v3, %e3
  %f3 = call i32 @check(i1 %c3, ptr @name.add_whole)
  %sum.3 = add i32 %sum.2, %f3
  %e4 = add i64 %b, -2
  %p4 = getelementptr i64, ptr %buffer, i64 1
  %v4 = load i64, ptr %p4
  %c4 = icmp eq i64 %v4, %e4
  %f4 = call i32 @check(i1 %c4, ptr @name.add_whole)
  %sum.4 = add i32 %sum.3, %f4
  call void @narrow_whole(ptr %buffer)
  %p5 = getelementptr i64, ptr %buffer, i64 0
  %v5 = load i64, ptr %p5
  %c5 = icmp eq i64 %v5, %low
  %f5 = call i32 @check(i1 %c5, ptr @name.narrow_whole)
  %sum.5 = add i32 %sum.4, %f5
  call void @numbers(ptr %buffer)
  %e6 = add i64 5, 0
  %p6 = getelementptr i64, ptr %buffer, i64 0
  %v6 = load i64, ptr %p6
  %c6 = icmp eq i64 %v6, %e6
  %f6 = call i32 @check(i1 %c6, ptr @name.numbers)
  %sum.6 = add i32 %sum.5, %f6
  %e7 = add i64 6, 0
  %p7 = getelementptr i64, ptr %buffer, i64 1
  %v7 = load i64, ptr %p7
  %c7 = icmp eq i64 %v7, %e7
  %f7 = call i32 @check(i1 %c7, ptr @name.numbers)
  %sum.7 = add i32 %sum.6, %f7
  call void @difference(ptr %buffer)
  %e8 = sub i64 %a, %b
  %p8 = getelementptr i64, ptr %buffer, i64 0
  %v8 = load i64, ptr %p8
  %c8 = icmp eq i64 %v8, %e8
  %f8 = call i32 @check(i1 %c8, ptr @name.difference)
  %sum.8 = add i32 %sum.7, %f8
  %e9 = add i64 5, 0
  %p9 = getelementptr i64, ptr %buffer, i64 1
  %v9 = load i64, ptr %p9
  %c9 = icmp eq i64 %v9, %e9
  %f9 = call i32 @check(i1 %c9, ptr @name.difference)
  %sum.9 = add i32 %sum.8, %f9
  call void @difference_narrow(ptr %buffer)
  %p10 = getelementptr i64, ptr %buffer, i64 0
  %v10 = load i64, ptr %p10
  %c10 = icmp eq i64 %v10, %high
  %f10 = call i32 @check(i1 %c10, ptr @name.difference_narrow)
  %sum.10 = add i32 %sum.9, %f10
  %e11 = add i64 12884901890, 0
  %p11 = getelementptr i64, ptr %buffer, i64 1
  %v11 = load i64, ptr %p11
  %c11 = icmp eq i64 %v11, %e11
  %f11 = call i32 @check(i1 %c11, ptr @name.difference_narrow)
  %sum.11 = add i32 %sum.10, %f11
  call void @regroup(ptr %buffer)
  %p12 = getelementptr i64, ptr %buffer, i64 0
  %v12 = load i64, ptr %p12
  %c12 = icmp eq i64 %v12, %a
  %f12 = call i32 @check(i1 %c12, ptr @name.regroup)
  %sum.12 = add i32 %sum.11, %f12
  %e13 = add i64 7, 0
  %p13 = getelementptr i64, ptr %buffer, i64 1
  %v13 = load i64, ptr %p13
  %c13 = icmp eq i64 %v13, %e13
  %f13 = call i32 @check(i1 %c13, ptr @name.regroup)
  %sum.13 = add i32 %sum.12, %f13
  call void @regroup_wide(ptr %buffer)
  %p14 = getelementptr i64, ptr %buffer, i64 0
  %v14 = load i64, ptr %p14
  %c14 = icmp eq i64 %v14, %a
  %f14 = call i32 @check(i1 %c14, ptr @name.regroup_wide)
  %sum.14 = add i32 %sum.13, %f14
  %e15 = add i64 7, 0
  %p15 = getelementptr i64, ptr %buffer, i64 1
  %v15 = load i64, ptr %p15
  %c15 = icmp eq i64 %v15, %e15
  %f15 = call i32 @check(i1 %c15, ptr @name.regroup_wide)
  %sum.15 = add i32 %sum.14, %f15
  %e16 = add i64 0, 0
  %p16 = getelementptr i64, ptr %buffer, i64 2
  %v16 = load i64, ptr %p16
  %c16 = icmp eq i64 %v16, %e16
  %f16 = call i32 @check(i1 %c16, ptr @name.regroup_wide)
  %sum.16 = add i32 %sum.15, %f16
  %p17 = getelementptr i64, ptr %buffer, i64 3
  %v17 = load i64, ptr %p17
  %c17 = icmp eq i64 %v17, %b
  %f17 = call i32 @check(i1 %c17, ptr @name.regroup_wide)
  %sum.17 = add i32 %sum.16, %f17
  call void @regroup_below(ptr %buffer)
  %e18 = add i64 %a, 4294967296
  %p18 = getelementptr i64, ptr %buffer, i64 0
  %v18 = load i64, ptr %p18
  %c18 = icmp eq i64 %v18, %e18
  %f18 = call i32 @check(i1 %c18, ptr @name.regroup_below)
  %sum.18 = add i32 %sum.17, %f18
  %e19 = add i64 7, 0
  %p19 = getelementptr i64, ptr %buffer, i64 1
  %v19 = load i64, ptr %p19
  %c19 = icmp eq i64 %v19, %e19
  %f19 = call i32 @check(i1 %c19, ptr @name.regroup_below)
  %sum.19 = add i32 %sum.18, %f19
  call void @regroup_numbers(ptr %buffer)
  %e20 = add i64 4294967298, 0
  %p20 = getelementptr i64, ptr %buffer, i64 0
  %v20 = load i64, ptr %p20
  %c20 = icmp eq i64 %v20, %e20
  %f20 = call i32 @check(i1 %c20, ptr @name.regroup_numbers)
  %sum.20 = add i32 %sum.19, %f20
  %e21 = add i64 -1, 0
  %p21 = getelementptr i64, ptr %buffer, i64 1
  %v21 = load i64, ptr %p21
  %c21 = icmp eq i64 %v21, %e21
  %f21 = call i32 @check(i1 %c21, ptr @name.regroup_numbers)
  %sum.21 = add i32 %sum.20, %f21
  call void @regroup_lane(ptr %buffer)
  %p22 = getelementptr i64, ptr %buffer, i64 0
  %v22 = load i64, ptr %p22
  %c22 = icmp eq i64 %v22, %low
  %f22 = call i32 @check(i1 %c22, ptr @name.regroup_lane)
  %sum.22 = add i32 %sum.21, %f22
  %e23 = add i64 9, 0
  %p23 = getelementptr i64, ptr %buffer, i64 1
  %v23 = load i64, ptr %p23
  %c23 = icmp eq i64 %v23, %e23
  %f23 = call i32 @check(i1 %c23, ptr @name.regroup_lane)
  %sum.23 = add i32 %sum.22, %f23
  call void @member(ptr %buffer)
  %e24 = add i64 3, 0
  %p24 = getelementptr i64, ptr %buffer, i64 0
  %v24 = load i64, ptr %p24
  %c24 = icmp eq i64 %v24, %e24
  %f24 = call i32 @check(i1 %c24, ptr @name.member)
  %sum.24 = add i32 %sum.23, %f24
  %p25 = getelementptr i64, ptr %buffer, i64 2
  %v25 = load i64, ptr %p25
  %c25 = icmp eq i64 %v25, %a
  %f25 = call i32 @check(i1 %c25, ptr @name.member)
  %sum.25 = add i32 %sum.24, %f25
  %e26 = add i64 7, 0
  %p26 = getelementptr i64, ptr %buffer, i64 3
  %v26 = load i64, ptr %p26
  %c26 = icmp eq i64 %v26, %e26
  %f26 = call i32 @check(i1 %c26, ptr @name.member)
  %sum.26 = add i32 %sum.25, %f26
  store [4 x i64] zeroinitializer, ptr %buffer
  call void @in_loop(ptr %buffer, i64 2)
  %p27 = getelementptr i64, ptr %buffer, i64 0
  %v27 = load i64, ptr %p27
  %c27 = icmp eq i64 %v27, %a
  %f27 = call i32 @check(i1 %c27, ptr @name.in_loop)
  %sum.27 = add i32 %sum.26, %f27
  %e28 = add i64 7, 0
  %p28 = getelementptr i64, ptr %buffer, i64 1
  %v28 = load i64, ptr %p28
  %c28 = icmp eq i64 %v28, %e28
  %f28 = call i32 @check(i1 %c28, ptr @name.in_loop)
  %sum.28 = add i32 %sum.27, %f28
  %p29 = getelementptr i64, ptr %buffer, i64 2
  %v29 = load i64, ptr %p29
  %c29 = icmp eq i64 %v29, %a
  %f29 = call i32 @check(i1 %c29, ptr @name.in_loop)
  %sum.29 = add i32 %sum.28, %f29
  %e30 = add i64 7, 0
  %p30 = getelementptr i64, ptr %buffer, i64 3
  %v30 = load i64, ptr %p30
  %c30 = icmp eq i64 %v30, %e30
  %f30 = call i32 @check(i1 %c30, ptr @name.in_loop)
  %sum.30 = add i32 %sum.29, %f30
  %narrow = add i64 %a, -3
  %narrow.low = and i64 %narrow, 4294967295
  %narrow.high = shl i64 %narrow, 32
  %narrow.both = or i64 %narrow.low, %narrow.high
  %field = add i64 %a, 16
  call void @splat_narrow(ptr %buffer)
  %p31 = getelementptr i64, ptr %buffer, i64 0
  %v31 = load i64, ptr %p31
  %c31 = icmp eq i64 %v31, %narrow.both
  %f31 = call i32 @check(i1 %c31, ptr @name.splat_narrow)
  %sum.31 = add i32 %sum.30, %f31
  %p32 = getelementptr i64, ptr %buffer, i64 1
  %v32 = load i64, ptr %p32
  %c32 = icmp eq i64 %v32, %narrow.both
  %f32 = call i32 @check(i1 %c32, ptr @name.splat_narrow)
  %sum.32 = add i32 %sum.31, %f32
  %p33 = getelementptr i64, ptr %buffer, i64 2
  %v33 = load i64, ptr %p33
  %c33 = icmp eq i64 %v33, %narrow.both
  %f33 = call i32 @check(i1 %c33, ptr @name.splat_narrow)
  %sum.33 = add i32 %sum.32, %f33
  %p34 = getelementptr i64, ptr %buffer, i64 3
  %v34 = load i64, ptr %p34
  %c34 = icmp eq i64 %v34, %narrow.both
  %f34 = call i32 @check(i1 %c34, ptr @name.splat_narrow)
  %sum.34 = add i32 %sum.33, %f34
  call void @splat_pointer(ptr %buffer)
  %p35 = getelementptr i64, ptr %buffer, i64 0
  %v35 = load i64, ptr %p35
  %c35 = icmp eq i64 %v35, %field
  %f35 = call i32 @check(i1 %c35, ptr @name.splat_pointer)
  %sum.35 = add i32 %sum.34, %f35
  %p36 = getelementptr i64, ptr %buffer, i64 1
  %v36 = load i64, ptr %p36
  %c36 = icmp eq i64 %v36, %field
  %f36 = call i32 @check(i1 %c36, ptr @name.splat_pointer)
  %sum.36 = add i32 %sum.35, %f36
  %p37 = getelementptr i64, ptr %buffer, i64 2
  %v37 = load i64, ptr %p37
  %c37 = icmp eq i64 %v37, %field
  %f37 = call i32 @check(i1 %c37, ptr @name.splat_pointer)
  %sum.37 = add i32 %sum.36, %f37
  %p38 = getelementptr i64, ptr %buffer, i64 3
  %v38 = load i64, ptr %p38
  %c38 = icmp eq i64 %v38, %field
  %f38 = call i32 @check(i1 %c38, ptr @name.splat_pointer)
  %sum.38 = add i32 %sum.37, %f38
  ret i32 %sum.38
}
