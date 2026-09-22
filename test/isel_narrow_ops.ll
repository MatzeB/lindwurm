; Operations that read the bits of a register above a narrow value, which are
; unspecified, have to extend it first: right shifts, abs, zext.

define i8 @_lshr8(i32 %x) {
  %t = trunc i32 %x to i8
  %r = lshr i8 %t, 1
  ret i8 %r
}

define i16 @_ashr16(i32 %x) {
  %t = trunc i32 %x to i16
  %r = ashr i16 %t, 3
  ret i16 %r
}

define i8 @_lshr8_var(i32 %x, i8 %c) {
  %t = trunc i32 %x to i8
  %r = lshr i8 %t, %c
  ret i8 %r
}

define i8 @_ashr8_var(i32 %x, i8 %c) {
  %t = trunc i32 %x to i8
  %r = ashr i8 %t, %c
  ret i8 %r
}

; Odd widths: below 32 bits and between 32 and 64.
define i32 @_ashr12(i32 %x) {
  %t = trunc i32 %x to i12
  %s = ashr i12 %t, 2
  %r = sext i12 %s to i32
  ret i32 %r
}

define i64 @_lshr48(i64 %x) {
  %t = trunc i64 %x to i48
  %s = lshr i48 %t, 5
  %r = zext i48 %s to i64
  ret i64 %r
}

declare i8 @llvm.abs.i8(i8, i1)
declare i16 @llvm.abs.i16(i16, i1)
declare i32 @llvm.abs.i32(i32, i1)
declare i64 @llvm.abs.i64(i64, i1)

define i8 @_abs8(i32 %x) {
  %t = trunc i32 %x to i8
  %r = call i8 @llvm.abs.i8(i8 %t, i1 false)
  ret i8 %r
}

define i16 @_abs16(i32 %x) {
  %t = trunc i32 %x to i16
  %r = call i16 @llvm.abs.i16(i16 %t, i1 false)
  ret i16 %r
}

define i32 @_abs32(i32 %x) {
  %r = call i32 @llvm.abs.i32(i32 %x, i1 false)
  ret i32 %r
}

define i64 @_abs64(i64 %x) {
  %r = call i64 @llvm.abs.i64(i64 %x, i1 false)
  ret i64 %r
}

; A comparison is 0 or 1 already; extending it costs nothing more.
define i32 @_zext_compare(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i64 @_zext_compare64(i64 %a, i64 %b) {
  %c = icmp ult i64 %a, %b
  %r = zext i1 %c to i64
  ret i64 %r
}

define i32 @_zext_i1(i32 %x) {
  %t = trunc i32 %x to i1
  %r = zext i1 %t to i32
  ret i32 %r
}

define i32 @_zext_i12(i32 %x) {
  %t = trunc i32 %x to i12
  %r = zext i12 %t to i32
  ret i32 %r
}

; What is extended already needs no extension: a narrow load zero-extends, a
; 32-bit instruction clears the upper half.
define i8 @_lshr_load8(ptr %p) {
  %v = load i8, ptr %p
  %r = lshr i8 %v, 2
  ret i8 %r
}

define i64 @_zext_add32(i32 %a, i32 %b) {
  %s = add i32 %a, %b
  %z = zext i32 %s to i64
  ret i64 %z
}

; A loop variable is known through its block argument: zero on entry and a
; 32-bit add after.
define i64 @_zext_loop(i32 %n, ptr %p) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %sum.next, %loop ]
  %wide = zext i32 %i to i64
  %sum.next = add i64 %sum, %wide
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %sum.next
}

; An argument's upper half is not known: it keeps its `movl`.
define i64 @_zext_argument(i32 %a) {
  %z = zext i32 %a to i64
  ret i64 %z
}
