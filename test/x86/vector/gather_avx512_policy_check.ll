; AVX-512 gather admission and its explicit/slow-AVX2 rejection policies.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@row_table = global [256 x i32] zeroinitializer
declare void @gather_rows(i64, ptr)
@table = internal global [64 x i32] zeroinitializer
@indices = internal global [8 x i32] zeroinitializer
@output = internal global [8 x i32] zeroinitializer
@failures = internal global i32 0
@name = private constant [14 x i8] c"gather policy\00"
declare i32 @puts(ptr)
declare void @gather_zen4(ptr, ptr, ptr)
declare void @gather_avoid(ptr, ptr, ptr)
declare void @gather_slow(ptr, ptr, ptr)
declare void @gather_short(ptr, ptr, ptr)
declare void @gather_short_avoid(ptr, ptr, ptr)
declare void @gather_half(ptr, ptr, ptr)
declare void @gather_short_masked(ptr, ptr, ptr)
define internal void @check(i1 %ok) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr @name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}
define internal void @test(ptr %callee, ptr %base, i64 %lanes, i1 %partial_mask) {
entry:
  br label %trials
trials:
  %trial = phi i32 [0, %entry], [%next_trial, %tested]
  br label %fill
fill:
  %i = phi i64 [0, %trials], [%next_i, %fill]
  %small = trunc i64 %i to i32
  %offset = mul i32 %small, 7
  %sum = add i32 %trial, %offset
  %masked = and i32 %sum, 63
  %index = sub i32 %masked, 32
  %p = getelementptr i32, ptr @indices, i64 %i
  store i32 %index, ptr %p
  %next_i = add i64 %i, 1
  %filled = icmp eq i64 %next_i, 8
  br i1 %filled, label %run, label %fill
run:
  call void %callee(ptr %base, ptr @indices, ptr @output)
  br label %compare
compare:
  %j = phi i64 [0, %run], [%next_j, %compare]
  %ip = getelementptr i32, ptr @indices, i64 %j
  %op = getelementptr i32, ptr @output, i64 %j
  %idx = load volatile i32, ptr %ip
  %wide = sext i32 %idx to i64
  %tp = getelementptr i32, ptr %base, i64 %wide
  %want = load volatile i32, ptr %tp
  %actual = load i32, ptr %op
  %odd = trunc i64 %j to i1
  %inactive = and i1 %partial_mask, %odd
  %small_j = trunc i64 %j to i32
  %pass = add i32 %small_j, 71
  %expected = select i1 %inactive, i32 %pass, i32 %want
  %ok = icmp eq i32 %actual, %expected
  call void @check(i1 %ok)
  %next_j = add i64 %j, 1
  %compared = icmp eq i64 %next_j, %lanes
  br i1 %compared, label %tested, label %compare
tested:
  %next_trial = add i32 %trial, 1
  %done = icmp eq i32 %next_trial, 256
  br i1 %done, label %exit, label %trials
exit:
  ret void
}
define internal void @test_rows() {
entry:
  br label %init
init:
  %i = phi i64 [0, %entry], [%next_i, %init]
  %small = trunc i64 %i to i32
  %v = mul i32 %small, 19
  %p = getelementptr i32, ptr @row_table, i64 %i
  store i32 %v, ptr %p
  %next_i = add i64 %i, 1
  %initialized = icmp eq i64 %next_i, 256
  br i1 %initialized, label %groups, label %init
groups:
  %group = phi i64 [0, %init], [%next_group, %tested]
  call void @gather_rows(i64 %group, ptr @output)
  br label %lanes
lanes:
  %lane = phi i64 [0, %groups], [%next_lane, %lanes]
  %group_index = mul i64 %group, 64
  %lane_index = mul i64 %lane, 16
  %index = add i64 %group_index, %lane_index
  %want_p = getelementptr i32, ptr @row_table, i64 %index
  %want = load volatile i32, ptr %want_p
  %actual_p = getelementptr i32, ptr @output, i64 %lane
  %actual = load i32, ptr %actual_p
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok)
  %next_lane = add i64 %lane, 1
  %done = icmp eq i64 %next_lane, 4
  br i1 %done, label %tested, label %lanes
tested:
  %next_group = add i64 %group, 1
  %all = icmp eq i64 %next_group, 4
  br i1 %all, label %exit, label %groups
exit:
  ret void
}
define i32 @main() {
entry:
  br label %init
init:
  %i = phi i64 [0, %entry], [%next, %init]
  %small = trunc i64 %i to i32
  %product = mul i32 %small, 37
  %v = xor i32 %product, -123456
  %p = getelementptr i32, ptr @table, i64 %i
  store i32 %v, ptr %p
  %next = add i64 %i, 1
  %initialized = icmp eq i64 %next, 64
  br i1 %initialized, label %run, label %init
run:
  %base = getelementptr i32, ptr @table, i64 32
  call void @test(ptr @gather_zen4, ptr %base, i64 8, i1 false)
  call void @test(ptr @gather_avoid, ptr %base, i64 8, i1 false)
  call void @test(ptr @gather_slow, ptr %base, i64 8, i1 false)
  call void @test(ptr @gather_short, ptr %base, i64 4, i1 false)
  call void @test(ptr @gather_short_avoid, ptr %base, i64 4, i1 false)
  call void @test(ptr @gather_half, ptr %base, i64 2, i1 false)
  call void @test(ptr @gather_short_masked, ptr %base, i64 4, i1 true)
  call void @test_rows()
  %nfail = load i32, ptr @failures
  ret i32 %nfail
}
