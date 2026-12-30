; A test against zero gives its branch static probabilities when selected,
; and block layout reads them to move the early return out of line: the MIR
; round trip must keep them.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

declare void @put(ptr, i32, i64)

define i64 @early_return(ptr %state, i64 %seed, i64 %step) {
entry:
  %slot = alloca [1 x i64], align 8
  %count_at = getelementptr inbounds nuw i8, ptr %state, i64 24
  %count = load i64, ptr %count_at, align 8
  %empty = icmp eq i64 %count, 0
  br i1 %empty, label %done, label %work

work:
  store i64 %seed, ptr %slot, align 8
  call void @put(ptr nonnull %slot, i32 1, i64 %step)
  %stored = load i64, ptr %slot, align 8
  %scaled = mul i64 %step, 31
  %sum = add i64 %stored, %scaled
  %total_at = getelementptr inbounds nuw i8, ptr %state, i64 16
  %total = load i64, ptr %total_at, align 8
  %new_total = add i64 %total, %sum
  store i64 %new_total, ptr %total_at, align 8
  br label %done

done:
  %result = phi i64 [ %sum, %work ], [ 5, %entry ]
  ret i64 %result
}
