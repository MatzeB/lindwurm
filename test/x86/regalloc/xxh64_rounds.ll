; XXH64's main loop, as zstd's ZSTD_XXH64_update has it: four accumulators,
; each advanced by a 64-bit word times PRIME64_2, rotated and multiplied by
; PRIME64_1. Every caller-saved register is in use, and both primes are
; wider than an immediate of `imul` (xxh64_rounds_asm.mi).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define ptr @xxh64_rounds(ptr %state, ptr %p, ptr %limit) #0 {
entry:
  %s1 = getelementptr inbounds i8, ptr %state, i64 8
  %s2 = getelementptr inbounds i8, ptr %state, i64 16
  %s3 = getelementptr inbounds i8, ptr %state, i64 24
  %v1.0 = load i64, ptr %state, align 8
  %v2.0 = load i64, ptr %s1, align 8
  %v3.0 = load i64, ptr %s2, align 8
  %v4.0 = load i64, ptr %s3, align 8
  br label %loop

loop:
  %at = phi ptr [ %p, %entry ], [ %next, %loop ]
  %v1 = phi i64 [ %v1.0, %entry ], [ %r1, %loop ]
  %v2 = phi i64 [ %v2.0, %entry ], [ %r2, %loop ]
  %v3 = phi i64 [ %v3.0, %entry ], [ %r3, %loop ]
  %v4 = phi i64 [ %v4.0, %entry ], [ %r4, %loop ]
  %a2 = getelementptr inbounds i8, ptr %at, i64 8
  %a3 = getelementptr inbounds i8, ptr %at, i64 16
  %a4 = getelementptr inbounds i8, ptr %at, i64 24
  %w1 = load i64, ptr %at, align 1
  %m1 = mul i64 %w1, -4417276706812531889
  %x1 = add i64 %m1, %v1
  %o1 = call i64 @llvm.fshl.i64(i64 %x1, i64 %x1, i64 31)
  %r1 = mul i64 %o1, -7046029288634856825
  store i64 %r1, ptr %state, align 8
  %w2 = load i64, ptr %a2, align 1
  %m2 = mul i64 %w2, -4417276706812531889
  %x2 = add i64 %m2, %v2
  %o2 = call i64 @llvm.fshl.i64(i64 %x2, i64 %x2, i64 31)
  %r2 = mul i64 %o2, -7046029288634856825
  store i64 %r2, ptr %s1, align 8
  %w3 = load i64, ptr %a3, align 1
  %m3 = mul i64 %w3, -4417276706812531889
  %x3 = add i64 %m3, %v3
  %o3 = call i64 @llvm.fshl.i64(i64 %x3, i64 %x3, i64 31)
  %r3 = mul i64 %o3, -7046029288634856825
  store i64 %r3, ptr %s2, align 8
  %w4 = load i64, ptr %a4, align 1
  %m4 = mul i64 %w4, -4417276706812531889
  %x4 = add i64 %m4, %v4
  %o4 = call i64 @llvm.fshl.i64(i64 %x4, i64 %x4, i64 31)
  %r4 = mul i64 %o4, -7046029288634856825
  store i64 %r4, ptr %s3, align 8
  %next = getelementptr inbounds i8, ptr %at, i64 32
  %more = icmp ule ptr %next, %limit
  br i1 %more, label %loop, label %done

done:
  ret ptr %next
}

declare i64 @llvm.fshl.i64(i64, i64, i64)

attributes #0 = { nounwind "target-cpu"="raptorlake" }
