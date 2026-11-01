; Unsigned 64x64 products under BMI2: MULX with one factor in RDX, both
; halves in any registers, the high-only form where nobody reads the low
; half, and a factor's load as the memory operand.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; The high half only: MULX64Hrr.
define i64 @high(i64 %a, i64 %b) #0 {
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %p = mul i128 %x, %y
  %h = lshr i128 %p, 64
  %r = trunc i128 %h to i64
  ret i64 %r
}

; Both halves, returned as an i128 in RAX and RDX.
define i128 @wide(i64 %a, i64 %b) #0 {
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %p = mul i128 %x, %y
  ret i128 %p
}

; Both halves, stored.
define void @wide_store(i64 %a, i64 %b, ptr %lo, ptr %hi) #0 {
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %p = mul i128 %x, %y
  %l = trunc i128 %p to i64
  %h0 = lshr i128 %p, 64
  %h = trunc i128 %h0 to i64
  store i64 %l, ptr %lo
  store i64 %h, ptr %hi
  ret void
}

; Halves mixed: the flags are free for nothing here, but no MUL is needed.
define i64 @mix(i64 %a, i64 %b) #0 {
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %p = mul i128 %x, %y
  %l = trunc i128 %p to i64
  %h0 = lshr i128 %p, 64
  %h = trunc i128 %h0 to i64
  %r = xor i64 %l, %h
  ret i64 %r
}

; A full i128 product: MULX for the low limbs, IMUL for the cross terms.
; The second factor's low limb arrives in RDX and stays there.
define i128 @mul128(i128 %a, i128 %b) #0 {
  %p = mul i128 %a, %b
  ret i128 %p
}

; The load of either factor is the memory operand, high only and both.
define i64 @high_load_first(ptr %p, i64 %b) #0 {
  %a = load i64, ptr %p
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %m = mul i128 %x, %y
  %h = lshr i128 %m, 64
  %r = trunc i128 %h to i64
  ret i64 %r
}

define i64 @high_load_second(i64 %a, ptr %p) #0 {
  %b = load i64, ptr %p
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %m = mul i128 %x, %y
  %h = lshr i128 %m, 64
  %r = trunc i128 %h to i64
  ret i64 %r
}

define i128 @wide_load(ptr %p, i64 %b) #0 {
  %a = load i64, ptr %p
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %m = mul i128 %x, %y
  ret i128 %m
}

; The folded load reads the factor before the store overwrites it.
define i64 @high_store_between(ptr %p, i64 %b) #0 {
  %a = load i64, ptr %p
  store i64 0, ptr %p
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %m = mul i128 %x, %y
  %h = lshr i128 %m, 64
  %r = trunc i128 %h to i64
  ret i64 %r
}

; A load the product does not read alone, and a volatile one, stay apart.
define i64 @high_load_shared(ptr %p, i64 %b) #0 {
  %a = load i64, ptr %p
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %m = mul i128 %x, %y
  %h = lshr i128 %m, 64
  %t = trunc i128 %h to i64
  %r = add i64 %t, %a
  ret i64 %r
}

define i64 @high_load_volatile(ptr %p, i64 %b) #0 {
  %a = load volatile i64, ptr %p
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %m = mul i128 %x, %y
  %h = lshr i128 %m, 64
  %r = trunc i128 %h to i64
  ret i64 %r
}

; A square reads its loaded factor twice: RDX and the register operand.
define i128 @square_load(ptr %p) #0 {
  %a = load i64, ptr %p
  %x = zext i64 %a to i128
  %m = mul i128 %x, %x
  ret i128 %m
}

; A row of multiply-accumulate: the invariant factor stays in RDX and the
; add/adc chain needs no flags from the multiplication.
define i64 @mac_row(ptr %r, ptr %a, i64 %n, i64 %b) #0 {
entry:
  %bz = zext i64 %b to i128
  %none = icmp eq i64 %n, 0
  br i1 %none, label %exit, label %loop
loop:
  %i = phi i64 [0, %entry], [%i1, %loop]
  %c = phi i64 [0, %entry], [%hi, %loop]
  %pa = getelementptr i64, ptr %a, i64 %i
  %pr = getelementptr i64, ptr %r, i64 %i
  %av = load i64, ptr %pa
  %rv = load i64, ptr %pr
  %az = zext i64 %av to i128
  %rz = zext i64 %rv to i128
  %cz = zext i64 %c to i128
  %p = mul i128 %az, %bz
  %s1 = add i128 %p, %rz
  %s = add i128 %s1, %cz
  %lo = trunc i128 %s to i64
  %h0 = lshr i128 %s, 64
  %hi = trunc i128 %h0 to i64
  store i64 %lo, ptr %pr
  %i1 = add i64 %i, 1
  %d = icmp eq i64 %i1, %n
  br i1 %d, label %exit, label %loop
exit:
  %carry = phi i64 [0, %entry], [%hi, %loop]
  ret i64 %carry
}

; The overflow intrinsic needs MUL's OF and keeps it.
define i64 @umul_overflow(i64 %a, i64 %b, ptr %o) #0 {
  %r = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %a, i64 %b)
  %v = extractvalue { i64, i1 } %r, 0
  %f = extractvalue { i64, i1 } %r, 1
  %z = zext i1 %f to i8
  store i8 %z, ptr %o
  ret i64 %v
}

; Without BMI2 the same products use MUL.
define i64 @high_mul(i64 %a, i64 %b) #1 {
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %p = mul i128 %x, %y
  %h = lshr i128 %p, 64
  %r = trunc i128 %h to i64
  ret i64 %r
}

declare { i64, i1 } @llvm.umul.with.overflow.i64(i64, i64)

attributes #0 = { nounwind "target-features"="+bmi2" }
attributes #1 = { nounwind }
