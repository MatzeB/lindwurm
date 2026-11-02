; Booleans whose register holds more than bit 0: truncations, i1 arguments
; and results without an extension, high bytes, lanes of masks. Each
; function reads one such boolean in one way; boolean_bits_check.ll runs
; them on every low byte below defined but arbitrary high bits.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@slot = global i8 0

define i32 @zext_trunc(i32 %x) {
  %c = trunc i32 %x to i1
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @sext_trunc(i32 %x) {
  %c = trunc i32 %x to i1
  %r = sext i1 %c to i32
  ret i32 %r
}

define i32 @branch_trunc(i32 %x) {
  %c = trunc i32 %x to i1
  br i1 %c, label %yes, label %no
yes:
  ret i32 7
no:
  ret i32 9
}

define i32 @select_trunc(i32 %x, i32 %y) {
  %c = trunc i32 %x to i1
  %r = select i1 %c, i32 %y, i32 22
  ret i32 %r
}

; The stored byte is 0 or 1.
define i32 @store_trunc(i32 %x) {
  %c = trunc i32 %x to i1
  store i1 %c, ptr @slot
  %v = load volatile i8, ptr @slot
  %r = zext i8 %v to i32
  ret i32 %r
}

; A loaded i1 counts as 0 or 1, which holds only if the store made it so.
define i32 @load_stored(i32 %x) {
  %c = trunc i32 %x to i1
  store volatile i1 %c, ptr @slot
  %v = load volatile i1, ptr @slot
  %n = xor i1 %v, true
  br i1 %n, label %yes, label %no
yes:
  ret i32 7
no:
  ret i32 9
}

define i32 @zeroext_callee(i1 zeroext %c) noinline {
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @zeroext_argument(i32 %x) {
  %c = trunc i32 %x to i1
  %r = call i32 @zeroext_callee(i1 zeroext %c)
  ret i32 %r
}

; The checker passes an i32: an i1 argument without zeroext has arbitrary
; bits above bit 0.
define i32 @argument(i1 %c) {
  %r = zext i1 %c to i32
  ret i32 %r
}

define i1 @truncated_result(i32 %x) noinline {
  %c = trunc i32 %x to i1
  ret i1 %c
}

define i32 @call_result(i32 %x) {
  %c = call i1 @truncated_result(i32 %x)
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @high_byte(i32 %x) {
  %s = lshr i32 %x, 8
  %c = trunc i32 %s to i1
  br i1 %c, label %yes, label %no
yes:
  ret i32 7
no:
  ret i32 9
}

define i32 @high_byte_load(i32 %x) {
  %m = alloca i32
  store volatile i32 %x, ptr %m
  %p = getelementptr i8, ptr %m, i64 1
  %b = load i8, ptr %p
  %c = trunc i8 %b to i1
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @mask_lane(i32 %x) {
  %b = trunc i32 %x to i8
  %v = bitcast i8 %b to <8 x i1>
  %c = extractelement <8 x i1> %v, i32 3
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @mask_insert(i32 %x) {
  %c = trunc i32 %x to i1
  %v = insertelement <8 x i1> zeroinitializer, i1 %c, i32 3
  %b = bitcast <8 x i1> %v to i8
  %r = zext i8 %b to i32
  ret i32 %r
}

define i32 @compare_lane(i32 %x) {
  %i = insertelement <4 x i32> poison, i32 %x, i32 0
  %s = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %m = and <4 x i32> %s, <i32 1, i32 2, i32 4, i32 8>
  %v = icmp ne <4 x i32> %m, zeroinitializer
  %c = extractelement <4 x i1> %v, i32 1
  br i1 %c, label %yes, label %no
yes:
  ret i32 7
no:
  ret i32 9
}

; Bit 1 of a zero-extended boolean is zero.
define i32 @masked_extension(i32 %x) {
  %c = trunc i32 %x to i1
  %z = zext i1 %c to i32
  %a = and i32 %z, 2
  %t = icmp ne i32 %a, 0
  %r = zext i1 %t to i32
  ret i32 %r
}

define i32 @byte_extension(i32 %x) {
  %c = trunc i32 %x to i1
  %z = zext i1 %c to i8
  %t = icmp ne i8 %z, 0
  %r = zext i1 %t to i32
  ret i32 %r
}

define i32 @or_branch(i32 %x, i32 %y) {
  %c = trunc i32 %x to i1
  %k = icmp sgt i32 %y, 3
  %o = or i1 %c, %k
  br i1 %o, label %yes, label %no
yes:
  ret i32 7
no:
  ret i32 9
}

define i32 @and_branch(i32 %x, i32 %y) {
  %c = trunc i32 %x to i1
  %k = icmp sgt i32 %y, 3
  %a = and i1 %c, %k
  br i1 %a, label %yes, label %no
yes:
  ret i32 7
no:
  ret i32 9
}

define i32 @logical_or_arm(i32 %x, i32 %y) {
  %c = trunc i32 %x to i1
  %k = icmp sgt i32 %y, 3
  %o = select i1 %k, i1 true, i1 %c
  %r = zext i1 %o to i32
  ret i32 %r
}

define i32 @logical_and_arm(i32 %x, i32 %y) {
  %c = trunc i32 %x to i1
  %k = icmp sgt i32 %y, 3
  %a = select i1 %k, i1 %c, i1 false
  br i1 %a, label %yes, label %no
yes:
  ret i32 7
no:
  ret i32 9
}

define i32 @not_and_branch(i32 %x, i32 %y) {
  %c = trunc i32 %x to i1
  %n = xor i1 %c, true
  %k = icmp sgt i32 %y, 3
  %a = and i1 %n, %k
  br i1 %a, label %yes, label %no
yes:
  ret i32 7
no:
  ret i32 9
}

; The branch in the next block may read the flags of the `and`.
define i32 @and_next_block(i32 %x, i32 %y) {
  %c = trunc i32 %x to i1
  %k = icmp sgt i32 %y, 3
  %a = and i1 %c, %k
  br label %next
next:
  br i1 %a, label %yes, label %no
yes:
  ret i32 7
no:
  ret i32 9
}

define i32 @and_select(i32 %x, i32 %y) {
  %c = trunc i32 %x to i1
  %k = icmp sgt i32 %y, 3
  %a = and i1 %c, %k
  %r = select i1 %a, i32 %y, i32 -9
  ret i32 %r
}

; A test of the extension's source byte, which has bits above it.
define i32 @byte_mask_test(i32 %x) {
  %b = trunc i32 %x to i8
  %z = zext i8 %b to i32
  %a = and i32 %z, 128
  %t = icmp ne i32 %a, 0
  %r = zext i1 %t to i32
  ret i32 %r
}

define i32 @sign_of_extension(i32 %x) {
  %c = trunc i32 %x to i1
  %s = sext i1 %c to i32
  %t = icmp slt i32 %s, 0
  %r = zext i1 %t to i32
  ret i32 %r
}

define i32 @to_double(i32 %x) {
  %c = trunc i32 %x to i1
  %d = uitofp i1 %c to double
  %r = fptosi double %d to i32
  ret i32 %r
}

; The truncation is the select's condition, so its bits above bit 0 reach
; the `or` that the select becomes.
define i32 @logical_or_branch(i32 %x, i32 %y) {
  %c = trunc i32 %x to i1
  %k = icmp sgt i32 %y, 3
  %o = select i1 %c, i1 true, i1 %k
  br i1 %o, label %yes, label %no
yes:
  ret i32 7
no:
  ret i32 9
}

define i32 @logical_and_branch(i32 %x, i32 %y) {
  %c = trunc i32 %x to i1
  %k = icmp sgt i32 %y, 3
  %a = select i1 %c, i1 %k, i1 false
  br i1 %a, label %yes, label %no
yes:
  ret i32 7
no:
  ret i32 9
}
