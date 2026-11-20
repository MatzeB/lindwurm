; Checks the CRC32 of crc32.ll: CRC-32C of "123456789" (0xE3069283) by
; bytes, words, dwords and qwords, from registers and folded loads; the
; 64-bit form against a CRC with a dirty upper half; a fold before a store
; to its bytes; and pseudo-random data against a bit-by-bit reference. A
; failed check prints its name, and the exit status counts the failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @crc8(i32, i8)
declare i32 @crc16(i32, i16)
declare i32 @crc32(i32, i32)
declare i64 @crc64(i64, i64)
declare i32 @crc8_load(i32, ptr)
declare i32 @crc16_load(i32, ptr)
declare i32 @crc32_load(i32, ptr)
declare i64 @crc64_load(i64, ptr)
declare i32 @crc32_store_between(i32, ptr)
declare i32 @crc8_volatile(i32, ptr)
declare i32 @crc64_narrow(i32, i64)
declare i64 @crc64_zext(i64, i64)
declare i32 @crc64_loop(i32, ptr, i64)
declare i32 @crc8_loop(i32, ptr, i64)
declare i32 @puts(ptr)

@digits = private constant [9 x i8] c"123456789"
@failures = internal global i32 0
@name_bytes = private constant [6 x i8] c"bytes\00"
@name_qwords = private constant [7 x i8] c"qwords\00"
@name_words = private constant [6 x i8] c"words\00"
@name_dwords = private constant [7 x i8] c"dwords\00"
@name_registers = private constant [10 x i8] c"registers\00"
@name_qword_load = private constant [11 x i8] c"qword load\00"
@name_upper = private constant [12 x i8] c"upper input\00"
@name_upper_result = private constant [13 x i8] c"upper result\00"
@name_narrow = private constant [7 x i8] c"narrow\00"
@name_zext = private constant [5 x i8] c"zext\00"
@name_store = private constant [14 x i8] c"store between\00"
@name_stored = private constant [7 x i8] c"stored\00"
@name_volatile = private constant [9 x i8] c"volatile\00"
@name_random8 = private constant [9 x i8] c"random 8\00"
@name_random16 = private constant [10 x i8] c"random 16\00"
@name_random32 = private constant [10 x i8] c"random 32\00"
@name_random64 = private constant [10 x i8] c"random 64\00"

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed

failed:
  %puts = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done

done:
  ret void
}

; The CRC-32C of one byte, bit by bit with the reflected polynomial.
define internal i32 @reference_byte(i32 %crc, i8 %byte) {
entry:
  %wide = zext i8 %byte to i32
  %start = xor i32 %crc, %wide
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  %c = phi i32 [ %start, %entry ], [ %shifted, %loop ]
  %low = and i32 %c, 1
  %mask = sub i32 0, %low
  %poly = and i32 %mask, -2097792136
  %half = lshr i32 %c, 1
  %shifted = xor i32 %half, %poly
  %next = add i32 %i, 1
  %end = icmp eq i32 %next, 8
  br i1 %end, label %done, label %loop

done:
  ret i32 %shifted
}

; The CRC-32C of the low `bytes` bytes of %data, least significant first.
define internal i32 @reference(i32 %crc, i64 %data, i32 %bytes) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  %c = phi i32 [ %crc, %entry ], [ %r, %loop ]
  %d = phi i64 [ %data, %entry ], [ %rest, %loop ]
  %byte = trunc i64 %d to i8
  %r = call i32 @reference_byte(i32 %c, i8 %byte)
  %rest = lshr i64 %d, 8
  %next = add i32 %i, 1
  %end = icmp eq i32 %next, %bytes
  br i1 %end, label %done, label %loop

done:
  ret i32 %r
}

define i32 @main() {
entry:
  %slot = alloca i32, align 4
  %d4 = getelementptr i8, ptr @digits, i64 4
  %d8 = getelementptr i8, ptr @digits, i64 8

  ; "123456789" a byte at a time.
  %b = call i32 @crc8_loop(i32 -1, ptr @digits, i64 9)
  %b.final = xor i32 %b, -1
  %ok.b = icmp eq i32 %b.final, -486108541
  call void @check(i1 %ok.b, ptr @name_bytes)

  ; A qword "12345678", then the byte "9".
  %q = call i32 @crc64_loop(i32 -1, ptr @digits, i64 1)
  %q.9 = call i32 @crc8_load(i32 %q, ptr %d8)
  %q.final = xor i32 %q.9, -1
  %ok.q = icmp eq i32 %q.final, -486108541
  call void @check(i1 %ok.q, ptr @name_qwords)

  ; Four words, then the byte.
  %w0 = call i32 @crc16_load(i32 -1, ptr @digits)
  %d2 = getelementptr i8, ptr @digits, i64 2
  %w1 = call i32 @crc16_load(i32 %w0, ptr %d2)
  %w2 = call i32 @crc16_load(i32 %w1, ptr %d4)
  %d6 = getelementptr i8, ptr @digits, i64 6
  %w3 = call i32 @crc16_load(i32 %w2, ptr %d6)
  %w.9 = call i32 @crc8_load(i32 %w3, ptr %d8)
  %w.final = xor i32 %w.9, -1
  %ok.w = icmp eq i32 %w.final, -486108541
  call void @check(i1 %ok.w, ptr @name_words)

  ; Two dwords, then the byte.
  %l0 = call i32 @crc32_load(i32 -1, ptr @digits)
  %l1 = call i32 @crc32_load(i32 %l0, ptr %d4)
  %l.9 = call i32 @crc8_load(i32 %l1, ptr %d8)
  %l.final = xor i32 %l.9, -1
  %ok.l = icmp eq i32 %l.final, -486108541
  call void @check(i1 %ok.l, ptr @name_dwords)

  ; The same from registers: "12", "34", "5678" and "9".
  %r0 = call i32 @crc16(i32 -1, i16 12849)
  %r1 = call i32 @crc16(i32 %r0, i16 13363)
  %r2 = call i32 @crc32(i32 %r1, i32 943142453)
  %r.9 = call i32 @crc8(i32 %r2, i8 57)
  %r.final = xor i32 %r.9, -1
  %ok.r = icmp eq i32 %r.final, -486108541
  call void @check(i1 %ok.r, ptr @name_registers)

  ; The qword from memory with a CRC whose upper half is set: CRC32 reads
  ; only its low half and clears the upper half of its result.
  %ql = call i64 @crc64_load(i64 -1, ptr @digits)
  %ql.narrow = trunc i64 %ql to i32
  %ok.ql = icmp eq i32 %ql.narrow, %q
  call void @check(i1 %ok.ql, ptr @name_qword_load)
  %u = call i64 @crc64(i64 -2401053088317177857, i64 4050765991979987505)
  %ok.u = icmp eq i64 %u, %ql
  call void @check(i1 %ok.u, ptr @name_upper)
  %u.high = lshr i64 %u, 32
  %ok.uh = icmp eq i64 %u.high, 0
  call void @check(i1 %ok.uh, ptr @name_upper_result)
  %n = call i32 @crc64_narrow(i32 -1, i64 4050765991979987505)
  %ok.n = icmp eq i32 %n, %q
  call void @check(i1 %ok.n, ptr @name_narrow)
  %z = call i64 @crc64_zext(i64 -1, i64 4050765991979987505)
  %ok.z = icmp eq i64 %z, %ql
  call void @check(i1 %ok.z, ptr @name_zext)

  ; The folded load reads "1234" before the store clears it.
  store i32 875770417, ptr %slot
  %s = call i32 @crc32_store_between(i32 -1, ptr %slot)
  %ok.s = icmp eq i32 %s, %l0
  call void @check(i1 %ok.s, ptr @name_store)
  %stored = load i32, ptr %slot
  %ok.st = icmp eq i32 %stored, 0
  call void @check(i1 %ok.st, ptr @name_stored)

  %v = call i32 @crc8_volatile(i32 -1, ptr @digits)
  %v.expected = call i32 @crc8(i32 -1, i8 49)
  %ok.v = icmp eq i32 %v, %v.expected
  call void @check(i1 %ok.v, ptr @name_volatile)
  br label %random

  ; xorshift64 data and CRCs against the reference, each width from the
  ; same state.
random:
  %i = phi i32 [ 0, %entry ], [ %i.next, %random.next ]
  %x = phi i64 [ 88172645463325252, %entry ], [ %x3, %random.next ]
  %bad8 = phi i1 [ false, %entry ], [ %bad8.next, %random.next ]
  %bad16 = phi i1 [ false, %entry ], [ %bad16.next, %random.next ]
  %bad32 = phi i1 [ false, %entry ], [ %bad32.next, %random.next ]
  %bad64 = phi i1 [ false, %entry ], [ %bad64.next, %random.next ]
  %s1 = shl i64 %x, 13
  %x1 = xor i64 %x, %s1
  %s2 = lshr i64 %x1, 7
  %x2 = xor i64 %x1, %s2
  %s3 = shl i64 %x2, 17
  %x3 = xor i64 %x2, %s3
  %crc = trunc i64 %x to i32
  %crc.dirty = xor i64 %x, -4294967296
  %data8 = trunc i64 %x3 to i8
  %data16 = trunc i64 %x3 to i16
  %data32 = trunc i64 %x3 to i32
  %c8 = call i32 @crc8(i32 %crc, i8 %data8)
  %e8 = call i32 @reference(i32 %crc, i64 %x3, i32 1)
  %ne8 = icmp ne i32 %c8, %e8
  %bad8.next = or i1 %bad8, %ne8
  %c16 = call i32 @crc16(i32 %crc, i16 %data16)
  %e16 = call i32 @reference(i32 %crc, i64 %x3, i32 2)
  %ne16 = icmp ne i32 %c16, %e16
  %bad16.next = or i1 %bad16, %ne16
  %c32 = call i32 @crc32(i32 %crc, i32 %data32)
  %e32 = call i32 @reference(i32 %crc, i64 %x3, i32 4)
  %ne32 = icmp ne i32 %c32, %e32
  %bad32.next = or i1 %bad32, %ne32
  %c64 = call i64 @crc64(i64 %crc.dirty, i64 %x3)
  %e64 = call i32 @reference(i32 %crc, i64 %x3, i32 8)
  %e64.wide = zext i32 %e64 to i64
  %ne64 = icmp ne i64 %c64, %e64.wide
  %bad64.next = or i1 %bad64, %ne64
  br label %random.next

random.next:
  %i.next = add i32 %i, 1
  %more = icmp ult i32 %i.next, 1000
  br i1 %more, label %random, label %report

report:
  %ok8 = xor i1 %bad8.next, true
  call void @check(i1 %ok8, ptr @name_random8)
  %ok16 = xor i1 %bad16.next, true
  call void @check(i1 %ok16, ptr @name_random16)
  %ok32 = xor i1 %bad32.next, true
  call void @check(i1 %ok32, ptr @name_random32)
  %ok64 = xor i1 %bad64.next, true
  call void @check(i1 %ok64, ptr @name_random64)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
