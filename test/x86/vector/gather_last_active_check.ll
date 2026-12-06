target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@one = private constant i64 1
@other = private constant i64 2
@all_ones = private constant [8 x ptr] [ptr @one, ptr @one, ptr @one, ptr @one, ptr @one, ptr @one, ptr @one, ptr @one]
@last_low = private constant [8 x ptr] [ptr @other, ptr @one, ptr @other, ptr @one, ptr @one, ptr @one, ptr @one, ptr @one]
@last_high = private constant [8 x ptr] [ptr @one, ptr @other, ptr @one, ptr @one, ptr @one, ptr @one, ptr @one, ptr @other]
@msg_none = private constant [27 x i8] c"empty gather mask fallback\00"
@msg_low = private constant [21 x i8] c"last active low lane\00"
@msg_high = private constant [22 x i8] c"last active high lane\00"
@failures = private global i32 0

declare i32 @last_matching_lane(ptr)
declare i32 @puts(ptr)

define internal void @check(i1 %ok, ptr %message) {
  br i1 %ok, label %done, label %fail

fail:
  %count = load i32, ptr @failures
  %next = add i32 %count, 1
  store i32 %next, ptr @failures
  call i32 @puts(ptr %message)
  br label %done

done:
  ret void
}

define i32 @main() {
  %none = call i32 @last_matching_lane(ptr @all_ones)
  %none_ok = icmp eq i32 %none, -1
  call void @check(i1 %none_ok, ptr @msg_none)
  %low = call i32 @last_matching_lane(ptr @last_low)
  %low_ok = icmp eq i32 %low, 2
  call void @check(i1 %low_ok, ptr @msg_low)
  %high = call i32 @last_matching_lane(ptr @last_high)
  %high_ok = icmp eq i32 %high, 7
  call void @check(i1 %high_ok, ptr @msg_high)
  %exit_code = load i32, ptr @failures
  ret i32 %exit_code
}
