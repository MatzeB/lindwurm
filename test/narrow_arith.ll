; add, sub, and, or and xor narrower than 32 bits, which selection computes
; with 32-bit instructions: only the low bits are defined afterwards, so every
; use that reads more of the register has to extend or compare narrow.

@.fmt = private unnamed_addr constant [46 x i8] c"%d %d %d %d %d %d %d %d %d %d %d %d %d %d %d\0A\00"

declare i32 @printf(ptr, ...)

; 200 + 100 wraps to 44 in i8; bits 8 and up of the 32-bit sum are not.
define i32 @add_zext(i8 %a, i8 %b) {
  %s = add i8 %a, %b
  %z = zext i8 %s to i32
  ret i32 %z
}

define i32 @add_sext(i8 %a, i8 %b) {
  %s = add i8 %a, %b
  %z = sext i8 %s to i32
  ret i32 %z
}

; The sum is 0 in i8 but not in 32 bits: the compare must be narrow.
define i32 @add_is_zero(i8 %a, i8 %b) {
  %s = add i8 %a, %b
  %c = icmp eq i8 %s, 0
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @sub_slt(i16 %a, i16 %b) {
  %d = sub i16 %a, %b
  %c = icmp slt i16 %d, 0
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @sub_immediate(i16 %a) {
  %d = sub i16 %a, 1000
  %z = zext i16 %d to i32
  ret i32 %z
}

define i32 @bitwise(i8 %a, i8 %b) {
  %x = xor i8 %a, %b
  %o = or i8 %x, 3
  %n = and i8 %o, -16
  %z = zext i8 %n to i32
  ret i32 %z
}

; The divisor and dividend are narrow results: division reads whole registers.
define i32 @add_udiv(i8 %a, i8 %b) {
  %s = add i8 %a, %b
  %q = udiv i8 %s, 7
  %z = zext i8 %q to i32
  ret i32 %z
}

define i32 @add_lshr(i8 %a, i8 %b) {
  %s = add i8 %a, %b
  %q = lshr i8 %s, 3
  %z = zext i8 %q to i32
  ret i32 %z
}

define i32 @add_store(ptr %p, i8 %a, i8 %b) {
  %s = add i8 %a, %b
  store i8 %s, ptr %p
  %l = load i8, ptr %p
  %z = zext i8 %l to i32
  ret i32 %z
}

define i8 @add_return(i8 %a, i8 %b) {
  %s = add i8 %a, %b
  ret i8 %s
}

define i32 @not_i1(i32 %a) {
  %c = icmp sgt i32 %a, 5
  %n = xor i1 %c, true
  %r = zext i1 %n to i32
  ret i32 %r
}

; An 8-bit counter that wraps from 127 to -128 on the way to %n.
define i32 @count_i8(i8 %n) {
entry:
  br label %loop

loop:
  %i = phi i8 [ 120, %entry ], [ %i.next, %loop ]
  %count = phi i32 [ 0, %entry ], [ %count.next, %loop ]
  %count.next = add i32 %count, 1
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i, %n
  br i1 %stop, label %exit, label %loop

exit:
  %wide = sext i8 %i to i32
  %mixed = mul i32 %wide, 1000
  %result = add i32 %mixed, %count.next
  ret i32 %result
}

define i32 @main() {
  %slot = alloca i8
  %r1 = call i32 @add_zext(i8 200, i8 100)
  %r2 = call i32 @add_sext(i8 100, i8 100)
  %r3 = call i32 @add_is_zero(i8 255, i8 1)
  %r4 = call i32 @add_is_zero(i8 254, i8 1)
  %r5 = call i32 @sub_slt(i16 -30000, i16 10000)
  %r6 = call i32 @sub_immediate(i16 500)
  %r7 = call i32 @bitwise(i8 -86, i8 15)
  %r8 = call i32 @add_udiv(i8 250, i8 10)
  %r9 = call i32 @add_lshr(i8 250, i8 10)
  %r10 = call i32 @add_store(ptr %slot, i8 200, i8 100)
  %s11 = call i8 @add_return(i8 127, i8 1)
  %r11 = sext i8 %s11 to i32
  %r12 = call i32 @not_i1(i32 3)
  %r13 = call i32 @not_i1(i32 9)
  %r14 = call i32 @count_i8(i8 -126)
  %r15 = call i32 @count_i8(i8 125)
  %p = call i32 (ptr, ...) @printf(ptr @.fmt, i32 %r1, i32 %r2, i32 %r3, i32 %r4, i32 %r5, i32 %r6, i32 %r7, i32 %r8, i32 %r9, i32 %r10, i32 %r11, i32 %r12, i32 %r13, i32 %r14, i32 %r15)
  ret i32 0
}
