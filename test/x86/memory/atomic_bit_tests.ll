; Single-bit or/and/xor read-modify-writes whose old value is read only
; for that bit, which become locked bit tests (x86/isel/atomic_rewrites.py),
; and the llvm.x86.atomic.bts/btr/btc intrinsics.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; A constant bit, tested.
define i1 @or_test_i16(ptr %p) {
  %old = atomicrmw or ptr %p, i16 -32768 seq_cst
  %bit = and i16 %old, -32768
  %set = icmp ne i16 %bit, 0
  ret i1 %set
}

; A constant bit, read in place.
define i16 @or_value_i16(ptr %p) {
  %old = atomicrmw or ptr %p, i16 -32768 monotonic
  %bit = and i16 -32768, %old
  ret i16 %bit
}

; A variable bit: tested, and its value.
define i16 @or_variable_i16(ptr %p, i16 %n) {
  %one = shl i16 1, %n
  %old = atomicrmw or ptr %p, i16 %one acq_rel
  %bit = and i16 %old, %one
  %clear = icmp eq i16 %bit, 0
  %r = select i1 %clear, i16 -1, i16 %bit
  ret i16 %r
}

; A constant bit, tested.
define i1 @or_test_i32(ptr %p) {
  %old = atomicrmw or ptr %p, i32 16 seq_cst
  %bit = and i32 %old, 16
  %set = icmp ne i32 %bit, 0
  ret i1 %set
}

; A constant bit, read in place.
define i32 @or_value_i32(ptr %p) {
  %old = atomicrmw or ptr %p, i32 16 monotonic
  %bit = and i32 16, %old
  ret i32 %bit
}

; A variable bit: tested, and its value.
define i32 @or_variable_i32(ptr %p, i32 %n) {
  %one = shl i32 1, %n
  %old = atomicrmw or ptr %p, i32 %one acq_rel
  %bit = and i32 %old, %one
  %clear = icmp eq i32 %bit, 0
  %r = select i1 %clear, i32 -1, i32 %bit
  ret i32 %r
}

; A constant bit, tested.
define i1 @or_test_i64(ptr %p) {
  %old = atomicrmw or ptr %p, i64 -9223372036854775808 seq_cst
  %bit = and i64 %old, -9223372036854775808
  %set = icmp ne i64 %bit, 0
  ret i1 %set
}

; A constant bit, read in place.
define i64 @or_value_i64(ptr %p) {
  %old = atomicrmw or ptr %p, i64 -9223372036854775808 monotonic
  %bit = and i64 -9223372036854775808, %old
  ret i64 %bit
}

; A variable bit: tested, and its value.
define i64 @or_variable_i64(ptr %p, i64 %n) {
  %one = shl i64 1, %n
  %old = atomicrmw or ptr %p, i64 %one acq_rel
  %bit = and i64 %old, %one
  %clear = icmp eq i64 %bit, 0
  %r = select i1 %clear, i64 -1, i64 %bit
  ret i64 %r
}

; A constant bit, tested.
define i1 @and_test_i16(ptr %p) {
  %old = atomicrmw and ptr %p, i16 32767 seq_cst
  %bit = and i16 %old, -32768
  %set = icmp ne i16 %bit, 0
  ret i1 %set
}

; A constant bit, read in place.
define i16 @and_value_i16(ptr %p) {
  %old = atomicrmw and ptr %p, i16 32767 monotonic
  %bit = and i16 -32768, %old
  ret i16 %bit
}

; A variable bit: tested, and its value.
define i16 @and_variable_i16(ptr %p, i16 %n) {
  %one = shl i16 1, %n
  %m = xor i16 %one, -1
  %old = atomicrmw and ptr %p, i16 %m acq_rel
  %bit = and i16 %old, %one
  %clear = icmp eq i16 %bit, 0
  %r = select i1 %clear, i16 -1, i16 %bit
  ret i16 %r
}

; A constant bit, tested.
define i1 @and_test_i32(ptr %p) {
  %old = atomicrmw and ptr %p, i32 -17 seq_cst
  %bit = and i32 %old, 16
  %set = icmp ne i32 %bit, 0
  ret i1 %set
}

; A constant bit, read in place.
define i32 @and_value_i32(ptr %p) {
  %old = atomicrmw and ptr %p, i32 -17 monotonic
  %bit = and i32 16, %old
  ret i32 %bit
}

; A variable bit: tested, and its value.
define i32 @and_variable_i32(ptr %p, i32 %n) {
  %one = shl i32 1, %n
  %m = xor i32 %one, -1
  %old = atomicrmw and ptr %p, i32 %m acq_rel
  %bit = and i32 %old, %one
  %clear = icmp eq i32 %bit, 0
  %r = select i1 %clear, i32 -1, i32 %bit
  ret i32 %r
}

; A constant bit, tested.
define i1 @and_test_i64(ptr %p) {
  %old = atomicrmw and ptr %p, i64 9223372036854775807 seq_cst
  %bit = and i64 %old, -9223372036854775808
  %set = icmp ne i64 %bit, 0
  ret i1 %set
}

; A constant bit, read in place.
define i64 @and_value_i64(ptr %p) {
  %old = atomicrmw and ptr %p, i64 9223372036854775807 monotonic
  %bit = and i64 -9223372036854775808, %old
  ret i64 %bit
}

; A variable bit: tested, and its value.
define i64 @and_variable_i64(ptr %p, i64 %n) {
  %one = shl i64 1, %n
  %m = xor i64 %one, -1
  %old = atomicrmw and ptr %p, i64 %m acq_rel
  %bit = and i64 %old, %one
  %clear = icmp eq i64 %bit, 0
  %r = select i1 %clear, i64 -1, i64 %bit
  ret i64 %r
}

; A constant bit, tested.
define i1 @xor_test_i16(ptr %p) {
  %old = atomicrmw xor ptr %p, i16 -32768 seq_cst
  %bit = and i16 %old, -32768
  %set = icmp ne i16 %bit, 0
  ret i1 %set
}

; A constant bit, read in place.
define i16 @xor_value_i16(ptr %p) {
  %old = atomicrmw xor ptr %p, i16 -32768 monotonic
  %bit = and i16 -32768, %old
  ret i16 %bit
}

; A variable bit: tested, and its value.
define i16 @xor_variable_i16(ptr %p, i16 %n) {
  %one = shl i16 1, %n
  %old = atomicrmw xor ptr %p, i16 %one acq_rel
  %bit = and i16 %old, %one
  %clear = icmp eq i16 %bit, 0
  %r = select i1 %clear, i16 -1, i16 %bit
  ret i16 %r
}

; A constant bit, tested.
define i1 @xor_test_i32(ptr %p) {
  %old = atomicrmw xor ptr %p, i32 16 seq_cst
  %bit = and i32 %old, 16
  %set = icmp ne i32 %bit, 0
  ret i1 %set
}

; A constant bit, read in place.
define i32 @xor_value_i32(ptr %p) {
  %old = atomicrmw xor ptr %p, i32 16 monotonic
  %bit = and i32 16, %old
  ret i32 %bit
}

; A variable bit: tested, and its value.
define i32 @xor_variable_i32(ptr %p, i32 %n) {
  %one = shl i32 1, %n
  %old = atomicrmw xor ptr %p, i32 %one acq_rel
  %bit = and i32 %old, %one
  %clear = icmp eq i32 %bit, 0
  %r = select i1 %clear, i32 -1, i32 %bit
  ret i32 %r
}

; A constant bit, tested.
define i1 @xor_test_i64(ptr %p) {
  %old = atomicrmw xor ptr %p, i64 -9223372036854775808 seq_cst
  %bit = and i64 %old, -9223372036854775808
  %set = icmp ne i64 %bit, 0
  ret i1 %set
}

; A constant bit, read in place.
define i64 @xor_value_i64(ptr %p) {
  %old = atomicrmw xor ptr %p, i64 -9223372036854775808 monotonic
  %bit = and i64 -9223372036854775808, %old
  ret i64 %bit
}

; A variable bit: tested, and its value.
define i64 @xor_variable_i64(ptr %p, i64 %n) {
  %one = shl i64 1, %n
  %old = atomicrmw xor ptr %p, i64 %one acq_rel
  %bit = and i64 %old, %one
  %clear = icmp eq i64 %bit, 0
  %r = select i1 %clear, i64 -1, i64 %bit
  ret i64 %r
}

; llvm.x86.atomic.bts, which returns the bit in place.
define i64 @bts_intrinsic_i64(ptr %p) {
  %r = call i64 @llvm.x86.atomic.bts.i64(ptr %p, i8 40)
  ret i64 %r
}

; llvm.x86.atomic.bts.rm with a register position.
define i8 @bts_rm_i64(ptr %p, i64 %n) {
  %r = call i8 @llvm.x86.atomic.bts.rm.i64(ptr %p, i64 %n)
  ret i8 %r
}

; llvm.x86.atomic.btr, which returns the bit in place.
define i32 @btr_intrinsic_i32(ptr %p) {
  %r = call i32 @llvm.x86.atomic.btr.i32(ptr %p, i8 0)
  ret i32 %r
}

; llvm.x86.atomic.btr.rm with a register position.
define i8 @btr_rm_i32(ptr %p, i32 %n) {
  %r = call i8 @llvm.x86.atomic.btr.rm.i32(ptr %p, i32 %n)
  ret i8 %r
}

; llvm.x86.atomic.btc, which returns the bit in place.
define i16 @btc_intrinsic_i16(ptr %p) {
  %r = call i16 @llvm.x86.atomic.btc.i16(ptr %p, i8 9)
  ret i16 %r
}

; llvm.x86.atomic.btc.rm with a register position.
define i8 @btc_rm_i16(ptr %p, i16 %n) {
  %r = call i8 @llvm.x86.atomic.btc.rm.i16(ptr %p, i16 %n)
  ret i8 %r
}

; A branch on the old bit reads CF.
define i32 @or_branch_i32(ptr %p) {
  %old = atomicrmw or ptr %p, i32 1 acquire
  %bit = and i32 %old, 1
  %was = icmp eq i32 %bit, 0
  br i1 %was, label %first, label %again
first:
  ret i32 10
again:
  ret i32 20
}

; Another reader of the old value keeps the compare-exchange loop.
define i32 @or_other_reader_i32(ptr %p) {
  %old = atomicrmw or ptr %p, i32 8 seq_cst
  %bit = and i32 %old, 8
  %sum = add i32 %bit, %old
  ret i32 %sum
}

; The sign bit flipped, the old value read: lock xadd.
define i32 @xor_sign_old_i32(ptr %p) {
  %old = atomicrmw xor ptr %p, i32 -2147483648 seq_cst
  ret i32 %old
}

; Bytes have no bit test; they stay a loop.
define i8 @or_byte_i8(ptr %p) {
  %old = atomicrmw or ptr %p, i8 64 seq_cst
  %bit = and i8 %old, 64
  ret i8 %bit
}
