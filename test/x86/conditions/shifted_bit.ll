; Bit n of x spelled as a truncation of x >> n to i1, with a variable n:
; as a returned boolean, a branch, a select, a zero extension, behind
; a freeze, sign extended to a mask, also negated, and read by AND, OR
; and XOR with a compare, those with BMI2.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define zeroext i1 @value_8(i8 %x, i8 %n) {
  %s = lshr i8 %x, %n
  %r = trunc i8 %s to i1
  ret i1 %r
}

define i32 @branch_8(i8 %x, i8 %n) {
entry:
  %s = lshr i8 %x, %n
  %r = trunc i8 %s to i1
  br i1 %r, label %set, label %clear
set:
  %a = call i32 @observe(i32 7)
  ret i32 %a
clear:
  ret i32 3
}

define i32 @select_8(i8 %x, i8 %n, i32 %a, i32 %b) {
  %s = lshr i8 %x, %n
  %r = trunc i8 %s to i1
  %v = select i1 %r, i32 %a, i32 %b
  ret i32 %v
}

define i32 @zext_8(i8 %x, i8 %n) {
  %s = lshr i8 %x, %n
  %r = trunc i8 %s to i1
  %v = zext i1 %r to i32
  ret i32 %v
}

define i32 @sext_8(i8 %x, i8 %n) {
  %s = lshr i8 %x, %n
  %r = trunc i8 %s to i1
  %v = sext i1 %r to i32
  ret i32 %v
}

define i64 @sext64_8(i8 %x, i8 %n) {
  %s = lshr i8 %x, %n
  %r = trunc i8 %s to i1
  %v = sext i1 %r to i64
  ret i64 %v
}

define i32 @sextnot_8(i8 %x, i8 %n) {
  %s = lshr i8 %x, %n
  %r = trunc i8 %s to i1
  %c = xor i1 %r, true
  %v = sext i1 %c to i32
  ret i32 %v
}

define i32 @and_8(i8 %x, i8 %n, i32 %a) #0 {
  %s = lshr i8 %x, %n
  %r = trunc i8 %s to i1
  %c = icmp slt i32 %a, 5
  %l = and i1 %r, %c
  %v = zext i1 %l to i32
  ret i32 %v
}

define i32 @or_8(i8 %x, i8 %n, i32 %a) #0 {
entry:
  %s = lshr i8 %x, %n
  %r = trunc i8 %s to i1
  %c = icmp slt i32 %a, 5
  %l = or i1 %r, %c
  br i1 %l, label %set, label %clear
set:
  %b = call i32 @observe(i32 7)
  ret i32 %b
clear:
  ret i32 3
}

define zeroext i1 @xor_8(i8 %x, i8 %n, i32 %a) #0 {
  %s = lshr i8 %x, %n
  %r = trunc i8 %s to i1
  %c = icmp slt i32 %a, 5
  %l = xor i1 %r, %c
  ret i1 %l
}

define i32 @freeze_8(i8 %x, i8 %n) {
entry:
  %s = lshr i8 %x, %n
  %r = trunc i8 %s to i1
  %f = freeze i1 %r
  br i1 %f, label %set, label %clear
set:
  %a = call i32 @observe(i32 7)
  ret i32 %a
clear:
  ret i32 3
}

define zeroext i1 @value_16(i16 %x, i16 %n) {
  %s = lshr i16 %x, %n
  %r = trunc i16 %s to i1
  ret i1 %r
}

define i32 @branch_16(i16 %x, i16 %n) {
entry:
  %s = lshr i16 %x, %n
  %r = trunc i16 %s to i1
  br i1 %r, label %set, label %clear
set:
  %a = call i32 @observe(i32 7)
  ret i32 %a
clear:
  ret i32 3
}

define i32 @select_16(i16 %x, i16 %n, i32 %a, i32 %b) {
  %s = lshr i16 %x, %n
  %r = trunc i16 %s to i1
  %v = select i1 %r, i32 %a, i32 %b
  ret i32 %v
}

define i32 @zext_16(i16 %x, i16 %n) {
  %s = lshr i16 %x, %n
  %r = trunc i16 %s to i1
  %v = zext i1 %r to i32
  ret i32 %v
}

define i32 @sext_16(i16 %x, i16 %n) {
  %s = lshr i16 %x, %n
  %r = trunc i16 %s to i1
  %v = sext i1 %r to i32
  ret i32 %v
}

define i64 @sext64_16(i16 %x, i16 %n) {
  %s = lshr i16 %x, %n
  %r = trunc i16 %s to i1
  %v = sext i1 %r to i64
  ret i64 %v
}

define i32 @sextnot_16(i16 %x, i16 %n) {
  %s = lshr i16 %x, %n
  %r = trunc i16 %s to i1
  %c = xor i1 %r, true
  %v = sext i1 %c to i32
  ret i32 %v
}

define i32 @and_16(i16 %x, i16 %n, i32 %a) #0 {
  %s = lshr i16 %x, %n
  %r = trunc i16 %s to i1
  %c = icmp slt i32 %a, 5
  %l = and i1 %r, %c
  %v = zext i1 %l to i32
  ret i32 %v
}

define i32 @or_16(i16 %x, i16 %n, i32 %a) #0 {
entry:
  %s = lshr i16 %x, %n
  %r = trunc i16 %s to i1
  %c = icmp slt i32 %a, 5
  %l = or i1 %r, %c
  br i1 %l, label %set, label %clear
set:
  %b = call i32 @observe(i32 7)
  ret i32 %b
clear:
  ret i32 3
}

define zeroext i1 @xor_16(i16 %x, i16 %n, i32 %a) #0 {
  %s = lshr i16 %x, %n
  %r = trunc i16 %s to i1
  %c = icmp slt i32 %a, 5
  %l = xor i1 %r, %c
  ret i1 %l
}

define i32 @freeze_16(i16 %x, i16 %n) {
entry:
  %s = lshr i16 %x, %n
  %r = trunc i16 %s to i1
  %f = freeze i1 %r
  br i1 %f, label %set, label %clear
set:
  %a = call i32 @observe(i32 7)
  ret i32 %a
clear:
  ret i32 3
}

define zeroext i1 @value_32(i32 %x, i32 %n) {
  %s = lshr i32 %x, %n
  %r = trunc i32 %s to i1
  ret i1 %r
}

define i32 @branch_32(i32 %x, i32 %n) {
entry:
  %s = lshr i32 %x, %n
  %r = trunc i32 %s to i1
  br i1 %r, label %set, label %clear
set:
  %a = call i32 @observe(i32 7)
  ret i32 %a
clear:
  ret i32 3
}

define i32 @select_32(i32 %x, i32 %n, i32 %a, i32 %b) {
  %s = lshr i32 %x, %n
  %r = trunc i32 %s to i1
  %v = select i1 %r, i32 %a, i32 %b
  ret i32 %v
}

define i32 @zext_32(i32 %x, i32 %n) {
  %s = lshr i32 %x, %n
  %r = trunc i32 %s to i1
  %v = zext i1 %r to i32
  ret i32 %v
}

define i32 @sext_32(i32 %x, i32 %n) {
  %s = lshr i32 %x, %n
  %r = trunc i32 %s to i1
  %v = sext i1 %r to i32
  ret i32 %v
}

define i64 @sext64_32(i32 %x, i32 %n) {
  %s = lshr i32 %x, %n
  %r = trunc i32 %s to i1
  %v = sext i1 %r to i64
  ret i64 %v
}

define i32 @sextnot_32(i32 %x, i32 %n) {
  %s = lshr i32 %x, %n
  %r = trunc i32 %s to i1
  %c = xor i1 %r, true
  %v = sext i1 %c to i32
  ret i32 %v
}

define i32 @and_32(i32 %x, i32 %n, i32 %a) #0 {
  %s = lshr i32 %x, %n
  %r = trunc i32 %s to i1
  %c = icmp slt i32 %a, 5
  %l = and i1 %r, %c
  %v = zext i1 %l to i32
  ret i32 %v
}

define i32 @or_32(i32 %x, i32 %n, i32 %a) #0 {
entry:
  %s = lshr i32 %x, %n
  %r = trunc i32 %s to i1
  %c = icmp slt i32 %a, 5
  %l = or i1 %r, %c
  br i1 %l, label %set, label %clear
set:
  %b = call i32 @observe(i32 7)
  ret i32 %b
clear:
  ret i32 3
}

define zeroext i1 @xor_32(i32 %x, i32 %n, i32 %a) #0 {
  %s = lshr i32 %x, %n
  %r = trunc i32 %s to i1
  %c = icmp slt i32 %a, 5
  %l = xor i1 %r, %c
  ret i1 %l
}

define i32 @freeze_32(i32 %x, i32 %n) {
entry:
  %s = lshr i32 %x, %n
  %r = trunc i32 %s to i1
  %f = freeze i1 %r
  br i1 %f, label %set, label %clear
set:
  %a = call i32 @observe(i32 7)
  ret i32 %a
clear:
  ret i32 3
}

define zeroext i1 @value_64(i64 %x, i64 %n) {
  %s = lshr i64 %x, %n
  %r = trunc i64 %s to i1
  ret i1 %r
}

define i32 @branch_64(i64 %x, i64 %n) {
entry:
  %s = lshr i64 %x, %n
  %r = trunc i64 %s to i1
  br i1 %r, label %set, label %clear
set:
  %a = call i32 @observe(i32 7)
  ret i32 %a
clear:
  ret i32 3
}

define i32 @select_64(i64 %x, i64 %n, i32 %a, i32 %b) {
  %s = lshr i64 %x, %n
  %r = trunc i64 %s to i1
  %v = select i1 %r, i32 %a, i32 %b
  ret i32 %v
}

define i32 @zext_64(i64 %x, i64 %n) {
  %s = lshr i64 %x, %n
  %r = trunc i64 %s to i1
  %v = zext i1 %r to i32
  ret i32 %v
}

define i32 @sext_64(i64 %x, i64 %n) {
  %s = lshr i64 %x, %n
  %r = trunc i64 %s to i1
  %v = sext i1 %r to i32
  ret i32 %v
}

define i64 @sext64_64(i64 %x, i64 %n) {
  %s = lshr i64 %x, %n
  %r = trunc i64 %s to i1
  %v = sext i1 %r to i64
  ret i64 %v
}

define i32 @sextnot_64(i64 %x, i64 %n) {
  %s = lshr i64 %x, %n
  %r = trunc i64 %s to i1
  %c = xor i1 %r, true
  %v = sext i1 %c to i32
  ret i32 %v
}

define i32 @and_64(i64 %x, i64 %n, i32 %a) #0 {
  %s = lshr i64 %x, %n
  %r = trunc i64 %s to i1
  %c = icmp slt i32 %a, 5
  %l = and i1 %r, %c
  %v = zext i1 %l to i32
  ret i32 %v
}

define i32 @or_64(i64 %x, i64 %n, i32 %a) #0 {
entry:
  %s = lshr i64 %x, %n
  %r = trunc i64 %s to i1
  %c = icmp slt i32 %a, 5
  %l = or i1 %r, %c
  br i1 %l, label %set, label %clear
set:
  %b = call i32 @observe(i32 7)
  ret i32 %b
clear:
  ret i32 3
}

define zeroext i1 @xor_64(i64 %x, i64 %n, i32 %a) #0 {
  %s = lshr i64 %x, %n
  %r = trunc i64 %s to i1
  %c = icmp slt i32 %a, 5
  %l = xor i1 %r, %c
  ret i1 %l
}

define i32 @freeze_64(i64 %x, i64 %n) {
entry:
  %s = lshr i64 %x, %n
  %r = trunc i64 %s to i1
  %f = freeze i1 %r
  br i1 %f, label %set, label %clear
set:
  %a = call i32 @observe(i32 7)
  ret i32 %a
clear:
  ret i32 3
}

; `trunc nuw` promises a shift of 0 or 1: the same bit test (not run).
define zeroext i1 @value_nuw_16(i16 %x, i16 %n) {
  %s = lshr i16 %x, %n
  %r = trunc nuw i16 %s to i1
  ret i1 %r
}

define i32 @branch_nuw_64(i64 %x, i64 %n) {
entry:
  %s = lshr i64 %x, %n
  %r = trunc nuw i64 %s to i1
  br i1 %r, label %set, label %clear
set:
  %a = call i32 @observe(i32 7)
  ret i32 %a
clear:
  ret i32 3
}

; A shift that is also read otherwise stays a shift (not run).
define i32 @shared_shift_32(i32 %x, i32 %n) {
  %s = lshr i32 %x, %n
  %r = trunc i32 %s to i1
  %v = select i1 %r, i32 %s, i32 0
  ret i32 %v
}

; A constant count keeps its `test` of the mask (not run).
define i32 @constant_count_32(i32 %x) {
entry:
  %s = lshr i32 %x, 5
  %r = trunc i32 %s to i1
  br i1 %r, label %set, label %clear
set:
  %a = call i32 @observe(i32 7)
  ret i32 %a
clear:
  ret i32 3
}

declare i32 @observe(i32)

attributes #0 = { "target-cpu"="haswell" "tune-cpu"="znver4" }
