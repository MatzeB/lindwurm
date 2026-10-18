; Independent scalar references for every legal count, signed extremes,
; pseudo-random lanes, high unused scalar-count bits and split vectors.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@input = internal global [64 x i8] zeroinitializer
@counts = internal global [64 x i8] zeroinitializer
@output = internal global [192 x i8] zeroinitializer
declare i32 @puts(ptr)
declare i32 @atoi(ptr)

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

define internal i64 @random(i64 %seed) {
entry:
  %a = shl i64 %seed, 13
  %b = xor i64 %seed, %a
  %c = lshr i64 %b, 7
  %d = xor i64 %b, %c
  %e = shl i64 %d, 17
  %r = xor i64 %d, %e
  ret i64 %r
}
@name_sse2_16 = private constant [25 x i8] c"sse2 i16 variable shifts\00"
declare void @uniform_sse2_16(ptr, i64, ptr)
declare void @lanes_sse2_16(ptr, ptr, ptr)
@name_sse2_32 = private constant [25 x i8] c"sse2 i32 variable shifts\00"
declare void @uniform_sse2_32(ptr, i64, ptr)
declare void @lanes_sse2_32(ptr, ptr, ptr)
@name_sse2_64 = private constant [25 x i8] c"sse2 i64 variable shifts\00"
declare void @uniform_sse2_64(ptr, i64, ptr)
declare void @lanes_sse2_64(ptr, ptr, ptr)
@name_avx_16 = private constant [24 x i8] c"avx i16 variable shifts\00"
declare void @uniform_avx_16(ptr, i64, ptr)
declare void @lanes_avx_16(ptr, ptr, ptr)
@name_avx_32 = private constant [24 x i8] c"avx i32 variable shifts\00"
declare void @uniform_avx_32(ptr, i64, ptr)
declare void @lanes_avx_32(ptr, ptr, ptr)
@name_avx_64 = private constant [24 x i8] c"avx i64 variable shifts\00"
declare void @uniform_avx_64(ptr, i64, ptr)
declare void @lanes_avx_64(ptr, ptr, ptr)
@name_avx2_16 = private constant [25 x i8] c"avx2 i16 variable shifts\00"
declare void @uniform_avx2_16(ptr, i64, ptr)
declare void @lanes_avx2_16(ptr, ptr, ptr)
@name_avx2_32 = private constant [25 x i8] c"avx2 i32 variable shifts\00"
declare void @uniform_avx2_32(ptr, i64, ptr)
declare void @lanes_avx2_32(ptr, ptr, ptr)
@name_avx2_64 = private constant [25 x i8] c"avx2 i64 variable shifts\00"
declare void @uniform_avx2_64(ptr, i64, ptr)
declare void @lanes_avx2_64(ptr, ptr, ptr)
@name_avx512_16 = private constant [27 x i8] c"avx512 i16 variable shifts\00"
declare void @uniform_avx512_16(ptr, i64, ptr)
declare void @lanes_avx512_16(ptr, ptr, ptr)
@name_avx512_32 = private constant [27 x i8] c"avx512 i32 variable shifts\00"
declare void @uniform_avx512_32(ptr, i64, ptr)
declare void @lanes_avx512_32(ptr, ptr, ptr)
@name_avx512_64 = private constant [27 x i8] c"avx512 i64 variable shifts\00"
declare void @uniform_avx512_64(ptr, i64, ptr)
declare void @lanes_avx512_64(ptr, ptr, ptr)
define internal void @verify16(i64 %lanes, i64 %count, i1 %uniform, ptr %name) {
entry:
  %bytes = mul i64 %lanes, 2
  %twice = mul i64 %bytes, 2
  %p1 = getelementptr i8, ptr @output, i64 %bytes
  %p2 = getelementptr i8, ptr @output, i64 %twice
  %shared = trunc i64 %count to i16
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %ip = getelementptr i16, ptr @input, i64 %i
  %cp = getelementptr i16, ptr @counts, i64 %i
  %x = load volatile i16, ptr %ip, align 1
  %lane_count = load volatile i16, ptr %cp, align 1
  %amount = select i1 %uniform, i16 %shared, i16 %lane_count
  %left_want = shl i16 %x, %amount
  %logical_want = lshr i16 %x, %amount
  %signed_want = ashr i16 %x, %amount
  %left_p = getelementptr i16, ptr @output, i64 %i
  %logical_p = getelementptr i16, ptr %p1, i64 %i
  %signed_p = getelementptr i16, ptr %p2, i64 %i
  %left = load i16, ptr %left_p, align 1
  %logical = load i16, ptr %logical_p, align 1
  %signed = load i16, ptr %signed_p, align 1
  %left_ok = icmp eq i16 %left, %left_want
  %logical_ok = icmp eq i16 %logical, %logical_want
  %signed_ok = icmp eq i16 %signed, %signed_want
  call void @check(i1 %left_ok, ptr %name)
  call void @check(i1 %logical_ok, ptr %name)
  call void @check(i1 %signed_ok, ptr %name)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %lanes
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test16(ptr %uniform, ptr %varying, i64 %lanes, ptr %name) {
entry:
  br label %trials
trials:
  %trial = phi i64 [0, %entry], [%next_trial, %tested]
  %seed = phi i64 [1311768467463790320, %entry], [%new_seed, %tested]
  br label %fill
fill:
  %i = phi i64 [0, %trials], [%next_i, %fill]
  %old_seed = phi i64 [%seed, %trials], [%new_seed, %fill]
  %new_seed = call i64 @random(i64 %old_seed)
  %raw = trunc i64 %new_seed to i16
  %zero = icmp eq i64 %trial, 0
  %minus_one = icmp eq i64 %trial, 1
  %minimum = icmp eq i64 %trial, 2
  %maximum = icmp eq i64 %trial, 3
  %v0 = select i1 %zero, i16 0, i16 %raw
  %v1 = select i1 %minus_one, i16 -1, i16 %v0
  %v2 = select i1 %minimum, i16 -32768, i16 %v1
  %v = select i1 %maximum, i16 32767, i16 %v2
  %seven = mul i64 %i, 7
  %sum = add i64 %trial, %seven
  %amount64 = urem i64 %sum, 16
  %amount = trunc i64 %amount64 to i16
  %ip = getelementptr i16, ptr @input, i64 %i
  %cp = getelementptr i16, ptr @counts, i64 %i
  store i16 %v, ptr %ip, align 1
  store i16 %amount, ptr %cp, align 1
  %next_i = add i64 %i, 1
  %filled = icmp eq i64 %next_i, %lanes
  br i1 %filled, label %tested, label %fill
tested:
  %count = urem i64 %trial, 16
  %raw_count = or i64 %count, -6551730241629978624
  call void %uniform(ptr @input, i64 %raw_count, ptr @output)
  call void @verify16(i64 %lanes, i64 %count, i1 true, ptr %name)
  call void %varying(ptr @input, ptr @counts, ptr @output)
  call void @verify16(i64 %lanes, i64 %count, i1 false, ptr %name)
  %next_trial = add i64 %trial, 1
  %done = icmp eq i64 %next_trial, 128
  br i1 %done, label %exit, label %trials
exit:
  ret void
}
define internal void @verify32(i64 %lanes, i64 %count, i1 %uniform, ptr %name) {
entry:
  %bytes = mul i64 %lanes, 4
  %twice = mul i64 %bytes, 2
  %p1 = getelementptr i8, ptr @output, i64 %bytes
  %p2 = getelementptr i8, ptr @output, i64 %twice
  %shared = trunc i64 %count to i32
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %ip = getelementptr i32, ptr @input, i64 %i
  %cp = getelementptr i32, ptr @counts, i64 %i
  %x = load volatile i32, ptr %ip, align 1
  %lane_count = load volatile i32, ptr %cp, align 1
  %amount = select i1 %uniform, i32 %shared, i32 %lane_count
  %left_want = shl i32 %x, %amount
  %logical_want = lshr i32 %x, %amount
  %signed_want = ashr i32 %x, %amount
  %left_p = getelementptr i32, ptr @output, i64 %i
  %logical_p = getelementptr i32, ptr %p1, i64 %i
  %signed_p = getelementptr i32, ptr %p2, i64 %i
  %left = load i32, ptr %left_p, align 1
  %logical = load i32, ptr %logical_p, align 1
  %signed = load i32, ptr %signed_p, align 1
  %left_ok = icmp eq i32 %left, %left_want
  %logical_ok = icmp eq i32 %logical, %logical_want
  %signed_ok = icmp eq i32 %signed, %signed_want
  call void @check(i1 %left_ok, ptr %name)
  call void @check(i1 %logical_ok, ptr %name)
  call void @check(i1 %signed_ok, ptr %name)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %lanes
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test32(ptr %uniform, ptr %varying, i64 %lanes, ptr %name) {
entry:
  br label %trials
trials:
  %trial = phi i64 [0, %entry], [%next_trial, %tested]
  %seed = phi i64 [1311768467463790320, %entry], [%new_seed, %tested]
  br label %fill
fill:
  %i = phi i64 [0, %trials], [%next_i, %fill]
  %old_seed = phi i64 [%seed, %trials], [%new_seed, %fill]
  %new_seed = call i64 @random(i64 %old_seed)
  %raw = trunc i64 %new_seed to i32
  %zero = icmp eq i64 %trial, 0
  %minus_one = icmp eq i64 %trial, 1
  %minimum = icmp eq i64 %trial, 2
  %maximum = icmp eq i64 %trial, 3
  %v0 = select i1 %zero, i32 0, i32 %raw
  %v1 = select i1 %minus_one, i32 -1, i32 %v0
  %v2 = select i1 %minimum, i32 -2147483648, i32 %v1
  %v = select i1 %maximum, i32 2147483647, i32 %v2
  %seven = mul i64 %i, 7
  %sum = add i64 %trial, %seven
  %amount64 = urem i64 %sum, 32
  %amount = trunc i64 %amount64 to i32
  %ip = getelementptr i32, ptr @input, i64 %i
  %cp = getelementptr i32, ptr @counts, i64 %i
  store i32 %v, ptr %ip, align 1
  store i32 %amount, ptr %cp, align 1
  %next_i = add i64 %i, 1
  %filled = icmp eq i64 %next_i, %lanes
  br i1 %filled, label %tested, label %fill
tested:
  %count = urem i64 %trial, 32
  %raw_count = or i64 %count, -6551730245043486720
  call void %uniform(ptr @input, i64 %raw_count, ptr @output)
  call void @verify32(i64 %lanes, i64 %count, i1 true, ptr %name)
  call void %varying(ptr @input, ptr @counts, ptr @output)
  call void @verify32(i64 %lanes, i64 %count, i1 false, ptr %name)
  %next_trial = add i64 %trial, 1
  %done = icmp eq i64 %next_trial, 128
  br i1 %done, label %exit, label %trials
exit:
  ret void
}
define internal void @verify64(i64 %lanes, i64 %count, i1 %uniform, ptr %name) {
entry:
  %bytes = mul i64 %lanes, 8
  %twice = mul i64 %bytes, 2
  %p1 = getelementptr i8, ptr @output, i64 %bytes
  %p2 = getelementptr i8, ptr @output, i64 %twice
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %ip = getelementptr i64, ptr @input, i64 %i
  %cp = getelementptr i64, ptr @counts, i64 %i
  %x = load volatile i64, ptr %ip, align 1
  %lane_count = load volatile i64, ptr %cp, align 1
  %amount = select i1 %uniform, i64 %count, i64 %lane_count
  %left_want = shl i64 %x, %amount
  %logical_want = lshr i64 %x, %amount
  %signed_want = ashr i64 %x, %amount
  %left_p = getelementptr i64, ptr @output, i64 %i
  %logical_p = getelementptr i64, ptr %p1, i64 %i
  %signed_p = getelementptr i64, ptr %p2, i64 %i
  %left = load i64, ptr %left_p, align 1
  %logical = load i64, ptr %logical_p, align 1
  %signed = load i64, ptr %signed_p, align 1
  %left_ok = icmp eq i64 %left, %left_want
  %logical_ok = icmp eq i64 %logical, %logical_want
  %signed_ok = icmp eq i64 %signed, %signed_want
  call void @check(i1 %left_ok, ptr %name)
  call void @check(i1 %logical_ok, ptr %name)
  call void @check(i1 %signed_ok, ptr %name)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %lanes
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test64(ptr %uniform, ptr %varying, i64 %lanes, ptr %name) {
entry:
  br label %trials
trials:
  %trial = phi i64 [0, %entry], [%next_trial, %tested]
  %seed = phi i64 [1311768467463790320, %entry], [%new_seed, %tested]
  br label %fill
fill:
  %i = phi i64 [0, %trials], [%next_i, %fill]
  %old_seed = phi i64 [%seed, %trials], [%new_seed, %fill]
  %new_seed = call i64 @random(i64 %old_seed)
  %zero = icmp eq i64 %trial, 0
  %minus_one = icmp eq i64 %trial, 1
  %minimum = icmp eq i64 %trial, 2
  %maximum = icmp eq i64 %trial, 3
  %v0 = select i1 %zero, i64 0, i64 %new_seed
  %v1 = select i1 %minus_one, i64 -1, i64 %v0
  %v2 = select i1 %minimum, i64 -9223372036854775808, i64 %v1
  %v = select i1 %maximum, i64 9223372036854775807, i64 %v2
  %seven = mul i64 %i, 7
  %sum = add i64 %trial, %seven
  %amount64 = urem i64 %sum, 64
  %ip = getelementptr i64, ptr @input, i64 %i
  %cp = getelementptr i64, ptr @counts, i64 %i
  store i64 %v, ptr %ip, align 1
  store i64 %amount64, ptr %cp, align 1
  %next_i = add i64 %i, 1
  %filled = icmp eq i64 %next_i, %lanes
  br i1 %filled, label %tested, label %fill
tested:
  %count = urem i64 %trial, 64
  call void %uniform(ptr @input, i64 %count, ptr @output)
  call void @verify64(i64 %lanes, i64 %count, i1 true, ptr %name)
  call void %varying(ptr @input, ptr @counts, ptr @output)
  call void @verify64(i64 %lanes, i64 %count, i1 false, ptr %name)
  %next_trial = add i64 %trial, 1
  %done = icmp eq i64 %next_trial, 128
  br i1 %done, label %exit, label %trials
exit:
  ret void
}
declare void @only_ashr_avx2(ptr, ptr, ptr)
declare void @volatile_ashr_avx2(ptr, ptr, ptr)
@name_folded = private constant [19 x i8] c"folded shift count\00"
define internal void @verify_ashr32() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %ip = getelementptr i32, ptr @input, i64 %i
  %cp = getelementptr i32, ptr @counts, i64 %i
  %op = getelementptr i32, ptr @output, i64 %i
  %x = load volatile i32, ptr %ip, align 1
  %n = load volatile i32, ptr %cp, align 1
  %r = load i32, ptr %op, align 1
  %want = ashr i32 %x, %n
  %ok = icmp eq i32 %r, %want
  call void @check(i1 %ok, ptr @name_folded)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 8
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
define i32 @main(i32 %argc, ptr %argv) {
entry:
  %has_arg = icmp sgt i32 %argc, 1
  br i1 %has_arg, label %read_mode, label %dispatch
read_mode:
  %p = getelementptr ptr, ptr %argv, i64 1
  %arg = load ptr, ptr %p
  %parsed = call i32 @atoi(ptr %arg)
  br label %dispatch
dispatch:
  %mode = phi i32 [0, %entry], [%parsed, %read_mode]
  switch i32 %mode, label %sse2 [i32 1, label %avx i32 2, label %avx2 i32 3, label %avx512]
sse2:
  call void @test16(ptr @uniform_sse2_16, ptr @lanes_sse2_16, i64 8, ptr @name_sse2_16)
  call void @test32(ptr @uniform_sse2_32, ptr @lanes_sse2_32, i64 4, ptr @name_sse2_32)
  call void @test64(ptr @uniform_sse2_64, ptr @lanes_sse2_64, i64 2, ptr @name_sse2_64)
  br label %exit
avx:
  call void @test16(ptr @uniform_avx_16, ptr @lanes_avx_16, i64 16, ptr @name_avx_16)
  call void @test32(ptr @uniform_avx_32, ptr @lanes_avx_32, i64 8, ptr @name_avx_32)
  call void @test64(ptr @uniform_avx_64, ptr @lanes_avx_64, i64 4, ptr @name_avx_64)
  br label %exit
avx2:
  call void @test16(ptr @uniform_avx2_16, ptr @lanes_avx2_16, i64 16, ptr @name_avx2_16)
  call void @test32(ptr @uniform_avx2_32, ptr @lanes_avx2_32, i64 8, ptr @name_avx2_32)
  call void @test64(ptr @uniform_avx2_64, ptr @lanes_avx2_64, i64 4, ptr @name_avx2_64)
  call void @test32(ptr @uniform_avx2_32, ptr @lanes_avx2_32, i64 8, ptr @name_avx2_32)
  call void @only_ashr_avx2(ptr @input, ptr @counts, ptr @output)
  call void @verify_ashr32()
  call void @volatile_ashr_avx2(ptr @input, ptr @counts, ptr @output)
  call void @verify_ashr32()
  br label %exit
avx512:
  call void @test16(ptr @uniform_avx512_16, ptr @lanes_avx512_16, i64 32, ptr @name_avx512_16)
  call void @test32(ptr @uniform_avx512_32, ptr @lanes_avx512_32, i64 16, ptr @name_avx512_32)
  call void @test64(ptr @uniform_avx512_64, ptr @lanes_avx512_64, i64 8, ptr @name_avx512_64)
  br label %exit
exit:
  %nfail = load i32, ptr @failures
  ret i32 %nfail
}
