; The SSE4.2 CRC32 intrinsics, as clang's _mm_crc32_u8/u16/u32/u64 and
; __builtin_ia32_crc32{qi,hi,si,di} call them: CRC32 of each width, with a
; load of the data that only the call reads as the memory operand. The
; 64-bit form reads only the low half of the CRC it continues and clears the
; upper half of its result, so the zext and trunc around it cost nothing.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i32 @crc8(i32 %crc, i8 %v) #0 {
  %r = call i32 @llvm.x86.sse42.crc32.32.8(i32 %crc, i8 %v)
  ret i32 %r
}

define i32 @crc16(i32 %crc, i16 %v) #0 {
  %r = call i32 @llvm.x86.sse42.crc32.32.16(i32 %crc, i16 %v)
  ret i32 %r
}

define i32 @crc32(i32 %crc, i32 %v) #0 {
  %r = call i32 @llvm.x86.sse42.crc32.32.32(i32 %crc, i32 %v)
  ret i32 %r
}

; The CRC's upper half is ignored, whatever it holds.
define i64 @crc64(i64 %crc, i64 %v) #0 {
  %r = call i64 @llvm.x86.sse42.crc32.64.64(i64 %crc, i64 %v)
  ret i64 %r
}

define i32 @crc8_load(i32 %crc, ptr %p) #0 {
  %v = load i8, ptr %p
  %r = call i32 @llvm.x86.sse42.crc32.32.8(i32 %crc, i8 %v)
  ret i32 %r
}

define i32 @crc16_load(i32 %crc, ptr %p) #0 {
  %v = load i16, ptr %p, align 1
  %r = call i32 @llvm.x86.sse42.crc32.32.16(i32 %crc, i16 %v)
  ret i32 %r
}

define i32 @crc32_load(i32 %crc, ptr %p) #0 {
  %v = load i32, ptr %p, align 1
  %r = call i32 @llvm.x86.sse42.crc32.32.32(i32 %crc, i32 %v)
  ret i32 %r
}

define i64 @crc64_load(i64 %crc, ptr %p) #0 {
  %v = load i64, ptr %p, align 1
  %r = call i64 @llvm.x86.sse42.crc32.64.64(i64 %crc, i64 %v)
  ret i64 %r
}

; The load reads before the store to the same bytes: the CRC32 that folds
; it takes the load's place in the state chain.
define i32 @crc32_store_between(i32 %crc, ptr %p) #0 {
  %v = load i32, ptr %p, align 1
  store i32 0, ptr %p, align 1
  %r = call i32 @llvm.x86.sse42.crc32.32.32(i32 %crc, i32 %v)
  ret i32 %r
}

; A volatile load stays a load of its own.
define i32 @crc8_volatile(i32 %crc, ptr %p) #0 {
  %v = load volatile i8, ptr %p
  %r = call i32 @llvm.x86.sse42.crc32.32.8(i32 %crc, i8 %v)
  ret i32 %r
}

; _mm_crc32_u64 on a 32-bit CRC: no copy zero-extends it.
define i32 @crc64_narrow(i32 %crc, i64 %v) #0 {
  %wide = zext i32 %crc to i64
  %r = call i64 @llvm.x86.sse42.crc32.64.64(i64 %wide, i64 %v)
  %narrow = trunc i64 %r to i32
  ret i32 %narrow
}

; The result is zero-extended already.
define i64 @crc64_zext(i64 %crc, i64 %v) #0 {
  %r = call i64 @llvm.x86.sse42.crc32.64.64(i64 %crc, i64 %v)
  %narrow = trunc i64 %r to i32
  %wide = zext i32 %narrow to i64
  ret i64 %wide
}

; Clang's loop of _mm_crc32_u64 over n words: its i32 CRC is zero-extended
; for each step, which costs LLVM a `movl %eax, %eax` in the loop.
define i32 @crc64_loop(i32 %crc, ptr %p, i64 %n) #0 {
entry:
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %done, label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %c = phi i32 [ %crc, %entry ], [ %narrow, %loop ]
  %wide = zext i32 %c to i64
  %address = getelementptr inbounds i64, ptr %p, i64 %i
  %v = load i64, ptr %address, align 8
  %r = call i64 @llvm.x86.sse42.crc32.64.64(i64 %wide, i64 %v)
  %narrow = trunc i64 %r to i32
  %next = add nuw i64 %i, 1
  %end = icmp eq i64 %next, %n
  br i1 %end, label %done, label %loop

done:
  %result = phi i32 [ %crc, %entry ], [ %narrow, %loop ]
  ret i32 %result
}

; Bytes, as _mm_crc32_u8 in a loop.
define i32 @crc8_loop(i32 %crc, ptr %p, i64 %n) #0 {
entry:
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %done, label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %c = phi i32 [ %crc, %entry ], [ %r, %loop ]
  %address = getelementptr inbounds i8, ptr %p, i64 %i
  %v = load i8, ptr %address
  %r = call i32 @llvm.x86.sse42.crc32.32.8(i32 %c, i8 %v)
  %next = add nuw i64 %i, 1
  %end = icmp eq i64 %next, %n
  br i1 %end, label %done, label %loop

done:
  %result = phi i32 [ %crc, %entry ], [ %r, %loop ]
  ret i32 %result
}

declare i32 @llvm.x86.sse42.crc32.32.8(i32, i8)
declare i32 @llvm.x86.sse42.crc32.32.16(i32, i16)
declare i32 @llvm.x86.sse42.crc32.32.32(i32, i32)
declare i64 @llvm.x86.sse42.crc32.64.64(i64, i64)

attributes #0 = { nounwind "target-features"="+crc32" }
