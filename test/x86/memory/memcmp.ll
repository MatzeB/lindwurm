; memcmp and bcmp calls that expand_memcmp() expands, as LLVM's
; ExpandMemCmp: equality in one block of at most two load pairs, vectors
; with a whole-vector test (ptest with SSE4.1, pcmpeqb and pmovmskb with
; SSE2); three-way results big-endian, in a block per load pair. And calls
; it keeps: too large, minsize, nobuiltin, a size not known.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@hello = private unnamed_addr constant [6 x i8] c"hello\00", align 1
@digits = private unnamed_addr constant [17 x i8] c"0123456789abcdef\00", align 1

declare i32 @bcmp(ptr, ptr, i64)
declare i32 @memcmp(ptr, ptr, i64)

; Two overlapping 4-byte loads, not 4 and 1 bytes.
define i1 @bcmp_5(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 5)
  %z = icmp eq i32 %r, 0
  ret i1 %z
}

; 403.gcc: 24 bytes, two overlapping 16-byte vectors.
define i1 @bcmp_24(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 24)
  %z = icmp eq i32 %r, 0
  ret i1 %z
}

define i1 @bcmp_24_sse41(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 24)
  %z = icmp ne i32 %r, 0
  ret i1 %z
}

define i1 @bcmp_24_sse2(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 24)
  %z = icmp eq i32 %r, 0
  ret i1 %z
}

define i1 @bcmp_33(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 33)
  %z = icmp eq i32 %r, 0
  ret i1 %z
}

; More than two 32-byte loads: the call stays.
define i1 @bcmp_65(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 65)
  %z = icmp eq i32 %r, 0
  ret i1 %z
}

; 456.hmmer: against a string constant, whose bytes become immediates.
define i1 @bcmp_hello(ptr %a) #0 {
  %r = call i32 @bcmp(ptr %a, ptr @hello, i64 5)
  %z = icmp eq i32 %r, 0
  ret i1 %z
}

; 445.gobmk: 16 bytes of a string constant, a constant vector.
define i1 @bcmp_digits(ptr %a) #0 {
  %r = call i32 @bcmp(ptr %a, ptr @digits, i64 16)
  %z = icmp eq i32 %r, 0
  ret i1 %z
}

; A bcmp result read otherwise is 0 or 1.
define i32 @bcmp_value(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 8)
  ret i32 %r
}

; memcmp compared with zero is a bcmp.
define i1 @memcmp_eq_16(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 16)
  %z = icmp eq i32 %r, 0
  ret i1 %z
}

define i32 @memcmp_1(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 1)
  ret i32 %r
}

define i32 @memcmp_2(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 2)
  ret i32 %r
}

define i32 @memcmp_4(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 4)
  ret i32 %r
}

; Two blocks: 2 bytes, then the third.
define i32 @memcmp_3(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 3)
  ret i32 %r
}

; 8 and 4 bytes.
define i32 @memcmp_12(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 12)
  ret i32 %r
}

; Two overlapping 4-byte loads, as greedy would take three.
define i32 @memcmp_7(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 7)
  ret i32 %r
}

; The only user asks one question: an unsigned comparison.
define i1 @memcmp_lt_8(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 8)
  %c = icmp slt i32 %r, 0
  ret i1 %c
}

define i1 @memcmp_ge_4(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 4)
  %c = icmp sgt i32 %r, -1
  ret i1 %c
}

define i32 @memcmp_sign_8(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 8)
  %s = lshr i32 %r, 31
  ret i32 %s
}

define i32 @memcmp_17(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 17)
  ret i32 %r
}

define i1 @bcmp_minsize(ptr %a, ptr %b) #3 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 8)
  %z = icmp eq i32 %r, 0
  ret i1 %z
}

define i1 @bcmp_nobuiltin(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 8) #4
  %z = icmp eq i32 %r, 0
  ret i1 %z
}

define i1 @bcmp_variable(ptr %a, ptr %b, i64 %n) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 %n)
  %z = icmp eq i32 %r, 0
  ret i1 %z
}

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
attributes #1 = { nounwind "target-cpu"="x86-64" "target-features"="+sse4.1" }
attributes #2 = { nounwind "target-cpu"="x86-64" }
attributes #3 = { minsize nounwind optsize "target-cpu"="x86-64-v3" }
attributes #4 = { nobuiltin }
