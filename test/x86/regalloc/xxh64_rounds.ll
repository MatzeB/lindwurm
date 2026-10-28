; XXH64's main loop, as zstd's ZSTD_XXH64_update has it: four accumulators,
; each advanced by a 64-bit word times PRIME64_2, rotated and multiplied by
; PRIME64_1. Every caller-saved register is in use, and both primes are
; wider than an immediate of `imul` (xxh64_rounds_asm.mi).
;
; best_row multiplies by PRIME64_2 in an inner loop that needs every
; register for the values it reads, below an outer loop that carries %n
; and the best sum through it: the copy would save bytes only, and the
; register for the prime would cost a spill.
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

define i64 @best_row(ptr %rows, i64 %n, i64 %len, ptr %params) #0 {
entry:
  %p1 = getelementptr inbounds i8, ptr %params, i64 8
  %p2 = getelementptr inbounds i8, ptr %params, i64 16
  %p3 = getelementptr inbounds i8, ptr %params, i64 24
  %p4 = getelementptr inbounds i8, ptr %params, i64 32
  %p5 = getelementptr inbounds i8, ptr %params, i64 40
  %c0 = load i64, ptr %params, align 8
  %c1 = load i64, ptr %p1, align 8
  %c2 = load i64, ptr %p2, align 8
  %c3 = load i64, ptr %p3, align 8
  %c4 = load i64, ptr %p4, align 8
  %c5 = load i64, ptr %p5, align 8
  %p6 = getelementptr inbounds i8, ptr %params, i64 48
  %c6 = load i64, ptr %p6, align 8
  br label %outer

outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %row.done ]
  %best = phi i64 [ 0, %entry ], [ %best.next, %row.done ]
  %slot = getelementptr inbounds ptr, ptr %rows, i64 %i
  %row = load ptr, ptr %slot, align 8
  br label %inner

inner:
  %j = phi i64 [ 0, %outer ], [ %j.next, %inner ]
  %acc = phi i64 [ 0, %outer ], [ %acc.next, %inner ]
  %at = getelementptr inbounds i64, ptr %row, i64 %j
  %w = load i64, ptr %at, align 8
  %m = mul i64 %w, -4417276706812531889
  %t0 = add i64 %m, %c0
  %t1 = xor i64 %t0, %c1
  %t2 = add i64 %t1, %c2
  %t3 = xor i64 %t2, %c3
  %t4 = add i64 %t3, %c4
  %t5 = xor i64 %t4, %c5
  %t6 = add i64 %t5, %c6
  %acc.next = add i64 %acc, %t6
  %j.next = add nuw i64 %j, 1
  %more = icmp ult i64 %j.next, %len
  br i1 %more, label %inner, label %row.done

row.done:
  %higher = icmp ugt i64 %acc.next, %best
  %best.next = select i1 %higher, i64 %acc.next, i64 %best
  %i.next = add nuw i64 %i, 1
  %rows.more = icmp ult i64 %i.next, %n
  br i1 %rows.more, label %outer, label %exit

exit:
  ret i64 %best.next
}

declare i64 @llvm.fshl.i64(i64, i64, i64)

attributes #0 = { nounwind "target-cpu"="raptorlake" }
