target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare void @shift_flags_clobber(i64)

; Full boolean materialization must zero its destination before the shift.
define i32 @shr32_zero(i32 %x) {
  %s = lshr i32 %x, 7
  %c = icmp eq i32 %s, 0
  %r = zext i1 %c to i32
  ret i32 %r
}

define i1 @sar64_nonzero(i64 %x) {
  %s = ashr i64 %x, 9
  %c = icmp ne i64 %s, 0
  ret i1 %c
}

define i32 @shl32_sign(i32 %x) {
  %s = shl i32 %x, 5
  %c = icmp slt i32 %s, 0
  %r = select i1 %c, i32 %s, i32 42
  ret i32 %r
}

define i64 @shl64_branch(i64 %x) {
  %s = shl i64 %x, 17
  %c = icmp eq i64 %s, 0
  br i1 %c, label %yes, label %no
yes:
  ret i64 7
no:
  ret i64 %s
}

; SHL's OF is not TEST's cleared OF, even for a count of one.
define i1 @shl32_greater(i32 %x) {
  %s = shl i32 %x, 1
  %c = icmp sgt i32 %s, 0
  ret i1 %c
}

; A zero count leaves old flags intact; variable counts can be zero too.
define i1 @shr64_zero_count(i64 %x) {
  %s = lshr i64 %x, 0
  %c = icmp eq i64 %s, 0
  ret i1 %c
}

define i1 @shr32_variable(i32 %x, i32 %n) {
  %count = and i32 %n, 31
  %s = lshr i32 %x, %count
  %c = icmp eq i32 %s, 0
  ret i1 %c
}

; Promoted SHL's flags describe a register, not the narrow logical value.
define i1 @shl8_zero(i8 %x) {
  %s = shl i8 %x, 4
  %c = icmp eq i8 %s, 0
  ret i1 %c
}

define i1 @shl16_sign(i16 %x) {
  %s = shl i16 %x, 3
  %c = icmp slt i16 %s, 0
  ret i1 %c
}

; The scheduler must reconstruct TEST, rather than repeat a destructive shift.
define i1 @shr64_after_call(i64 %x) {
  %s = lshr i64 %x, 11
  call void @shift_flags_clobber(i64 %s)
  %c = icmp eq i64 %s, 0
  ret i1 %c
}

; Shift-derived flags crossing an edge need the same reconstruction policy.
define i64 @sar64_edge(i64 %x, i1 %path) {
  %s = ashr i64 %x, 6
  %c = icmp ne i64 %s, 0
  br i1 %path, label %yes, label %no
yes:
  call void @shift_flags_clobber(i64 %s)
  %a = select i1 %c, i64 17, i64 23
  ret i64 %a
no:
  %b = select i1 %c, i64 31, i64 41
  ret i64 %b
}
