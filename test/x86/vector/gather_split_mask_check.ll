target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@values = private constant [32 x i32] [i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31], align 4
@indices = private constant [16 x i64] [i64 0, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8, i64 9, i64 10, i64 11, i64 12, i64 13, i64 14, i64 15], align 8
@bounds = private constant [16 x i64] [i64 1, i64 5, i64 2, i64 3, i64 4, i64 5, i64 6, i64 8, i64 8, i64 9, i64 11, i64 11, i64 13, i64 14, i64 14, i64 15], align 8
@failures = internal global i32 0
@message = private constant [18 x i8] c"gather split mask\00"

declare void @gather_split_mask(ptr, ptr, ptr, ptr)
declare void @gather_shared_split_mask(ptr, ptr, ptr, ptr)
declare i32 @puts(ptr)

define internal void @check(i1 %matches) {
  br i1 %matches, label %done, label %failed
failed:
  %unused = call i32 @puts(ptr @message)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
entry:
  %out = alloca [16 x i32], align 4
  %shared = alloca [16 x i32], align 4
  call void @gather_split_mask(ptr @values, ptr @indices, ptr @bounds, ptr %out)
  store <16 x i32> splat (i32 -1), ptr %shared, align 4
  call void @gather_shared_split_mask(ptr @values, ptr @indices, ptr @bounds, ptr %shared)
  br label %lanes
lanes:
  %lane = phi i64 [0, %entry], [%next, %lanes]
  %bound_ptr = getelementptr i64, ptr @bounds, i64 %lane
  %bound = load i64, ptr %bound_ptr
  %active = icmp ult i64 %lane, %bound
  %offset = sub i64 %lane, 3
  %index = and i64 %offset, 31
  %element = trunc i64 %index to i32
  %expected = select i1 %active, i32 %element, i32 -1
  %ptr = getelementptr i32, ptr %out, i64 %lane
  %actual = load i32, ptr %ptr
  %shared_ptr = getelementptr i32, ptr %shared, i64 %lane
  %shared_lane = load i32, ptr %shared_ptr
  %equal = icmp eq i32 %actual, %expected
  %equal_shared = icmp eq i32 %shared_lane, %expected
  %ok = and i1 %equal, %equal_shared
  call void @check(i1 %ok)
  %next = add i64 %lane, 1
  %done = icmp eq i64 %next, 16
  br i1 %done, label %exit, label %lanes
exit:
  %status = load i32, ptr @failures
  ret i32 %status
}
