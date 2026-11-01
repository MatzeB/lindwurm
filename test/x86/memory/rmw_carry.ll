; Hand-written stored sums whose only other observation is carry.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define i64 @rmw_carry(ptr %p, i64 %x) {
  %old = load i64, ptr %p
  %sum = add i64 %old, %x
  store i64 %sum, ptr %p
  %carry = icmp ult i64 %sum, %old
  %out = zext i1 %carry to i64
  ret i64 %out
}

define i64 @rmw_no_carry(ptr %p, i64 %x) {
  %old = load i64, ptr %p
  %sum = add i64 %old, %x
  store i64 %sum, ptr %p
  %no_carry = icmp uge i64 %sum, %x
  %out = zext i1 %no_carry to i64
  ret i64 %out
}

define i64 @rmw_mirrored(ptr %p, i64 %x) {
  %old = load i64, ptr %p
  %sum = add i64 %x, %old
  store i64 %sum, ptr %p
  %carry = icmp ugt i64 %old, %sum
  %out = zext i1 %carry to i64
  ret i64 %out
}

define i64 @rmw_mirrored_no_carry(ptr %p, i64 %x) {
  %old = load i64, ptr %p
  %sum = add i64 %x, %old
  store i64 %sum, ptr %p
  %no_carry = icmp ule i64 %x, %sum
  %out = zext i1 %no_carry to i64
  ret i64 %out
}

define i64 @rmw_carry32(ptr %p, i64 %x) {
  %word = trunc i64 %x to i32
  %old = load i32, ptr %p
  %sum = add i32 %old, %word
  store i32 %sum, ptr %p
  %carry = icmp ult i32 %sum, %old
  %out = zext i1 %carry to i64
  ret i64 %out
}

; CF and ZF observers share the same memory operation's flags.
define i64 @rmw_both_flags(ptr %p, i64 %x) {
  %old = load i64, ptr %p
  %sum = add i64 %old, %x
  store i64 %sum, ptr %p
  %carry = icmp ult i64 %sum, %old
  %zero = icmp eq i64 %sum, 0
  %c = zext i1 %carry to i64
  %z = zext i1 %zero to i64
  %high = shl i64 %z, 1
  %out = or i64 %c, %high
  ret i64 %out
}

; The branch must recover carry across a real CF clobber, not retest memory.
define i64 @rmw_clobber(ptr %p, i64 %x) {
  %old = load i64, ptr %p
  %sum = add i64 %old, %x
  store i64 %sum, ptr %p
  %carry = icmp ult i64 %sum, %old
  call void asm sideeffect "clc", "~{dirflag},~{fpsr},~{flags}"()
  br i1 %carry, label %yes, label %no
yes:
  ret i64 1
no:
  ret i64 0
}

; An unrelated use of the old value prevents consuming its register load.
define i64 @rmw_old_used(ptr %p, i64 %x) {
  %old = load i64, ptr %p
  %sum = add i64 %old, %x
  store i64 %sum, ptr %p
  %carry = icmp ult i64 %sum, %old
  %bit = zext i1 %carry to i64
  %out = xor i64 %old, %bit
  ret i64 %out
}

; Returning the sum requires its register value, not only CF.
define i64 @rmw_sum_used(ptr %p, i64 %x) {
  %old = load i64, ptr %p
  %sum = add i64 %old, %x
  store i64 %sum, ptr %p
  %carry = icmp ult i64 %sum, %old
  %bit = zext i1 %carry to i64
  %out = xor i64 %sum, %bit
  ret i64 %out
}

; Re-reading memory after the intervening store would use the wrong addend.
define i64 @rmw_barrier(ptr %p, i64 %x) {
  %old = load i64, ptr %p
  %sum = add i64 %old, %x
  store volatile i64 17, ptr %p
  store i64 %sum, ptr %p
  %carry = icmp ult i64 %sum, %old
  %out = zext i1 %carry to i64
  ret i64 %out
}

define i64 @rmw_volatile(ptr %p, i64 %x) {
  %old = load volatile i64, ptr %p
  %sum = add i64 %old, %x
  store volatile i64 %sum, ptr %p
  %carry = icmp ult i64 %sum, %old
  %out = zext i1 %carry to i64
  ret i64 %out
}

; Narrow logical carries retain their existing promoted-register path.
define i64 @rmw_byte(ptr %p, i64 %x) {
  %byte = trunc i64 %x to i8
  %old = load i8, ptr %p
  %sum = add i8 %old, %byte
  store i8 %sum, ptr %p
  %carry = icmp ult i8 %sum, %old
  %out = zext i1 %carry to i64
  ret i64 %out
}
