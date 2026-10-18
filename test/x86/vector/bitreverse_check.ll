; Execution checker compiled by cg_test.py, independently of the tested module.
; A failed check prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)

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
  %next = xor i64 %d, %e
  ret i64 %next
}

@input = internal global [32 x i8] zeroinitializer
@output = internal global [32 x i8] zeroinitializer
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
define internal i64 @reference(i64 %x, i64 %width) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %v = phi i64 [%x, %entry], [%shifted, %loop]
  %r = phi i64 [0, %entry], [%combined, %loop]
  %twice = shl i64 %r, 1
  %bit = and i64 %v, 1
  %combined = or i64 %twice, %bit
  %shifted = lshr i64 %v, 1
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %width
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %combined
}
@scalar8 = private constant [14 x i8] c"bitreverse i8\00"
declare i8 @reverse8(i8)
@vector128_8 = private constant [17 x i8] c"bitreverse v16i8\00"
declare void @reverse_v16i8(ptr, ptr)
@vector256_8 = private constant [17 x i8] c"bitreverse v32i8\00"
declare void @reverse_v32i8(ptr, ptr)
define internal void @check_lanes8(i64 %count, ptr %name) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr i8, ptr @input, i64 %i
  %q = getelementptr i8, ptr @output, i64 %i
  %input = load i8, ptr %p
  %output = load i8, ptr %q
  %wide = zext i8 %input to i64
  %ref = call i64 @reference(i64 %wide, i64 8)
  %want = trunc i64 %ref to i8
  %ok = icmp eq i8 %output, %want
  call void @check(i1 %ok, ptr %name)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %count
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
define internal i64 @test8(i64 %initial_seed) {
entry:
  br label %iteration_loop
iteration_loop:
  %iteration = phi i64 [0, %entry], [%next_iteration, %tested]
  %seed = phi i64 [%initial_seed, %entry], [%new_seed, %tested]
  br label %fill
fill:
  %i = phi i64 [0, %iteration_loop], [%next_i, %fill]
  %old_seed = phi i64 [%seed, %iteration_loop], [%new_seed, %fill]
  %new_seed = call i64 @random(i64 %old_seed)
  %early = icmp ult i64 %iteration, 256
  %sequence = add i64 %iteration, %i
  %value64 = select i1 %early, i64 %sequence, i64 %new_seed
  %value = trunc i64 %value64 to i8
  %p = getelementptr i8, ptr @input, i64 %i
  store i8 %value, ptr %p
  %actual = call i8 @reverse8(i8 %value)
  %wide = zext i8 %value to i64
  %ref = call i64 @reference(i64 %wide, i64 8)
  %want = trunc i64 %ref to i8
  %ok = icmp eq i8 %actual, %want
  call void @check(i1 %ok, ptr @scalar8)
  %next_i = add i64 %i, 1
  %filled = icmp eq i64 %next_i, 32
  br i1 %filled, label %tested, label %fill
tested:
  call void @llvm.memset.p0.i64(ptr @output, i8 -91, i64 32, i1 false)
  call void @reverse_v16i8(ptr @input, ptr @output)
  call void @check_lanes8(i64 16, ptr @vector128_8)
  call void @llvm.memset.p0.i64(ptr @output, i8 -91, i64 32, i1 false)
  call void @reverse_v32i8(ptr @input, ptr @output)
  call void @check_lanes8(i64 32, ptr @vector256_8)
  %next_iteration = add i64 %iteration, 1
  %done = icmp eq i64 %next_iteration, 4096
  br i1 %done, label %exit, label %iteration_loop
exit:
  ret i64 %new_seed
}
@scalar16 = private constant [15 x i8] c"bitreverse i16\00"
declare i16 @reverse16(i16)
@vector128_16 = private constant [17 x i8] c"bitreverse v8i16\00"
declare void @reverse_v8i16(ptr, ptr)
@vector256_16 = private constant [18 x i8] c"bitreverse v16i16\00"
declare void @reverse_v16i16(ptr, ptr)
define internal void @check_lanes16(i64 %count, ptr %name) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr i16, ptr @input, i64 %i
  %q = getelementptr i16, ptr @output, i64 %i
  %input = load i16, ptr %p, align 1
  %output = load i16, ptr %q, align 1
  %wide = zext i16 %input to i64
  %ref = call i64 @reference(i64 %wide, i64 16)
  %want = trunc i64 %ref to i16
  %ok = icmp eq i16 %output, %want
  call void @check(i1 %ok, ptr %name)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %count
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
define internal i64 @test16(i64 %initial_seed) {
entry:
  br label %iteration_loop
iteration_loop:
  %iteration = phi i64 [0, %entry], [%next_iteration, %tested]
  %seed = phi i64 [%initial_seed, %entry], [%new_seed, %tested]
  br label %fill
fill:
  %i = phi i64 [0, %iteration_loop], [%next_i, %fill]
  %old_seed = phi i64 [%seed, %iteration_loop], [%new_seed, %fill]
  %new_seed = call i64 @random(i64 %old_seed)
  %early = icmp ult i64 %iteration, 256
  %sequence = add i64 %iteration, %i
  %value64 = select i1 %early, i64 %sequence, i64 %new_seed
  %value = trunc i64 %value64 to i16
  %p = getelementptr i16, ptr @input, i64 %i
  store i16 %value, ptr %p, align 1
  %actual = call i16 @reverse16(i16 %value)
  %wide = zext i16 %value to i64
  %ref = call i64 @reference(i64 %wide, i64 16)
  %want = trunc i64 %ref to i16
  %ok = icmp eq i16 %actual, %want
  call void @check(i1 %ok, ptr @scalar16)
  %next_i = add i64 %i, 1
  %filled = icmp eq i64 %next_i, 16
  br i1 %filled, label %tested, label %fill
tested:
  call void @llvm.memset.p0.i64(ptr @output, i8 -91, i64 32, i1 false)
  call void @reverse_v8i16(ptr @input, ptr @output)
  call void @check_lanes16(i64 8, ptr @vector128_16)
  call void @llvm.memset.p0.i64(ptr @output, i8 -91, i64 32, i1 false)
  call void @reverse_v16i16(ptr @input, ptr @output)
  call void @check_lanes16(i64 16, ptr @vector256_16)
  %next_iteration = add i64 %iteration, 1
  %done = icmp eq i64 %next_iteration, 4096
  br i1 %done, label %exit, label %iteration_loop
exit:
  ret i64 %new_seed
}
@scalar32 = private constant [15 x i8] c"bitreverse i32\00"
declare i32 @reverse32(i32)
@vector128_32 = private constant [17 x i8] c"bitreverse v4i32\00"
declare void @reverse_v4i32(ptr, ptr)
@vector256_32 = private constant [17 x i8] c"bitreverse v8i32\00"
declare void @reverse_v8i32(ptr, ptr)
define internal void @check_lanes32(i64 %count, ptr %name) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr i32, ptr @input, i64 %i
  %q = getelementptr i32, ptr @output, i64 %i
  %input = load i32, ptr %p, align 1
  %output = load i32, ptr %q, align 1
  %wide = zext i32 %input to i64
  %ref = call i64 @reference(i64 %wide, i64 32)
  %want = trunc i64 %ref to i32
  %ok = icmp eq i32 %output, %want
  call void @check(i1 %ok, ptr %name)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %count
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
define internal i64 @test32(i64 %initial_seed) {
entry:
  br label %iteration_loop
iteration_loop:
  %iteration = phi i64 [0, %entry], [%next_iteration, %tested]
  %seed = phi i64 [%initial_seed, %entry], [%new_seed, %tested]
  br label %fill
fill:
  %i = phi i64 [0, %iteration_loop], [%next_i, %fill]
  %old_seed = phi i64 [%seed, %iteration_loop], [%new_seed, %fill]
  %new_seed = call i64 @random(i64 %old_seed)
  %early = icmp ult i64 %iteration, 256
  %sequence = add i64 %iteration, %i
  %value64 = select i1 %early, i64 %sequence, i64 %new_seed
  %value = trunc i64 %value64 to i32
  %p = getelementptr i32, ptr @input, i64 %i
  store i32 %value, ptr %p, align 1
  %actual = call i32 @reverse32(i32 %value)
  %wide = zext i32 %value to i64
  %ref = call i64 @reference(i64 %wide, i64 32)
  %want = trunc i64 %ref to i32
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr @scalar32)
  %next_i = add i64 %i, 1
  %filled = icmp eq i64 %next_i, 8
  br i1 %filled, label %tested, label %fill
tested:
  call void @llvm.memset.p0.i64(ptr @output, i8 -91, i64 32, i1 false)
  call void @reverse_v4i32(ptr @input, ptr @output)
  call void @check_lanes32(i64 4, ptr @vector128_32)
  call void @llvm.memset.p0.i64(ptr @output, i8 -91, i64 32, i1 false)
  call void @reverse_v8i32(ptr @input, ptr @output)
  call void @check_lanes32(i64 8, ptr @vector256_32)
  %next_iteration = add i64 %iteration, 1
  %done = icmp eq i64 %next_iteration, 4096
  br i1 %done, label %exit, label %iteration_loop
exit:
  ret i64 %new_seed
}
@scalar64 = private constant [15 x i8] c"bitreverse i64\00"
declare i64 @reverse64(i64)
@vector128_64 = private constant [17 x i8] c"bitreverse v2i64\00"
declare void @reverse_v2i64(ptr, ptr)
@vector256_64 = private constant [17 x i8] c"bitreverse v4i64\00"
declare void @reverse_v4i64(ptr, ptr)
define internal void @check_lanes64(i64 %count, ptr %name) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr i64, ptr @input, i64 %i
  %q = getelementptr i64, ptr @output, i64 %i
  %input = load i64, ptr %p, align 1
  %output = load i64, ptr %q, align 1
  %ref = call i64 @reference(i64 %input, i64 64)
  %ok = icmp eq i64 %output, %ref
  call void @check(i1 %ok, ptr %name)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %count
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
define internal i64 @test64(i64 %initial_seed) {
entry:
  br label %iteration_loop
iteration_loop:
  %iteration = phi i64 [0, %entry], [%next_iteration, %tested]
  %seed = phi i64 [%initial_seed, %entry], [%new_seed, %tested]
  br label %fill
fill:
  %i = phi i64 [0, %iteration_loop], [%next_i, %fill]
  %old_seed = phi i64 [%seed, %iteration_loop], [%new_seed, %fill]
  %new_seed = call i64 @random(i64 %old_seed)
  %early = icmp ult i64 %iteration, 256
  %sequence = add i64 %iteration, %i
  %value64 = select i1 %early, i64 %sequence, i64 %new_seed
  %p = getelementptr i64, ptr @input, i64 %i
  store i64 %value64, ptr %p, align 1
  %actual = call i64 @reverse64(i64 %value64)
  %ref = call i64 @reference(i64 %value64, i64 64)
  %ok = icmp eq i64 %actual, %ref
  call void @check(i1 %ok, ptr @scalar64)
  %next_i = add i64 %i, 1
  %filled = icmp eq i64 %next_i, 4
  br i1 %filled, label %tested, label %fill
tested:
  call void @llvm.memset.p0.i64(ptr @output, i8 -91, i64 32, i1 false)
  call void @reverse_v2i64(ptr @input, ptr @output)
  call void @check_lanes64(i64 2, ptr @vector128_64)
  call void @llvm.memset.p0.i64(ptr @output, i8 -91, i64 32, i1 false)
  call void @reverse_v4i64(ptr @input, ptr @output)
  call void @check_lanes64(i64 4, ptr @vector256_64)
  %next_iteration = add i64 %iteration, 1
  %done = icmp eq i64 %next_iteration, 4096
  br i1 %done, label %exit, label %iteration_loop
exit:
  ret i64 %new_seed
}
define i32 @main() {
entry:
  %s8 = call i64 @test8(i64 1311768467463790320)
  %s16 = call i64 @test16(i64 %s8)
  %s32 = call i64 @test32(i64 %s16)
  %s64 = call i64 @test64(i64 %s32)
  %nfail = load i32, ptr @failures
  ret i32 %nfail
}
