; Immutable table reads can be the indirect jump's memory operand. Reads
; with ordering, a second value user or volatility must stay separate.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@memory_targets = internal constant [2 x ptr] [ptr blockaddress(@memory_dispatch, %one), ptr blockaddress(@memory_dispatch, %two)]
@freeze_targets = internal constant [2 x ptr] [ptr blockaddress(@frozen_dispatch, %one), ptr blockaddress(@frozen_dispatch, %two)]
@shared_targets = internal constant [2 x ptr] [ptr blockaddress(@shared_dispatch, %one), ptr blockaddress(@shared_dispatch, %two)]
@volatile_targets = internal constant [2 x ptr] [ptr blockaddress(@volatile_dispatch, %one), ptr blockaddress(@volatile_dispatch, %two)]
@joined_targets = internal constant [2 x ptr] [ptr blockaddress(@joined_dispatch, %one), ptr blockaddress(@joined_dispatch, %two)]
@observed_target = global ptr null
@ordered_target = internal global ptr blockaddress(@ordered_dispatch, %old)

define i32 @memory_dispatch(i64 %index, i32 %bias) {
entry:
  %slot = getelementptr [2 x ptr], ptr @memory_targets, i64 0, i64 %index
  %target = load ptr, ptr %slot
  indirectbr ptr %target, [label %one, label %two]
one:
  %first = add i32 %bias, 11
  ret i32 %first
two:
  %second = add i32 %bias, 29
  ret i32 %second
}

define i32 @frozen_dispatch(i64 %index) {
entry:
  %slot = getelementptr [2 x ptr], ptr @freeze_targets, i64 0, i64 %index
  %loaded = load ptr, ptr %slot
  %target = freeze ptr %loaded
  indirectbr ptr %target, [label %one, label %two]
one:
  ret i32 13
two:
  ret i32 31
}

define i32 @shared_dispatch(i64 %index) {
entry:
  %slot = getelementptr [2 x ptr], ptr @shared_targets, i64 0, i64 %index
  %target = load ptr, ptr %slot
  store ptr %target, ptr @observed_target
  indirectbr ptr %target, [label %one, label %two]
one:
  ret i32 17
two:
  ret i32 37
}

define i32 @volatile_dispatch(i64 %index) {
entry:
  %slot = getelementptr [2 x ptr], ptr @volatile_targets, i64 0, i64 %index
  %target = load volatile ptr, ptr %slot
  indirectbr ptr %target, [label %one, label %two]
one:
  ret i32 19
two:
  ret i32 41
}

; The first call jumps to the old target even though the store replaces it;
; the next call sees the new target. Folding this read would change that.
define i32 @ordered_dispatch() {
entry:
  %target = load ptr, ptr @ordered_target
  store ptr blockaddress(@ordered_dispatch, %new), ptr @ordered_target
  indirectbr ptr %target, [label %old, label %new]
old:
  ret i32 23
new:
  ret i32 43
}

; The parallel reads join their states before entering the successors. The
; memory jump reads the target after the other read, and its state stands
; for the join, which so never depends on the terminator's result.
define i32 @joined_dispatch(i64 %index, ptr %input) {
entry:
  %slot = getelementptr [2 x ptr], ptr @joined_targets, i64 0, i64 %index
  %target = load ptr, ptr %slot
  %bias = load i32, ptr %input
  indirectbr ptr %target, [label %one, label %two]
one:
  %first = add i32 %bias, 47
  ret i32 %first
two:
  %second = add i32 %bias, 53
  ret i32 %second
}
