; Original byte-reconstruction shapes; independent of benchmark sources.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i64 @read64_or(ptr %p) {
entry:
  %p0 = getelementptr i8, ptr %p, i64 0
  %b0 = load i8, ptr %p0, align 1
  %z0 = zext i8 %b0 to i64
  %p1 = getelementptr i8, ptr %p, i64 1
  %b1 = load i8, ptr %p1, align 1
  %z1 = zext i8 %b1 to i64
  %s1 = shl i64 %z1, 8
  %p2 = getelementptr i8, ptr %p, i64 2
  %b2 = load i8, ptr %p2, align 1
  %z2 = zext i8 %b2 to i64
  %s2 = shl i64 %z2, 16
  %p3 = getelementptr i8, ptr %p, i64 3
  %b3 = load i8, ptr %p3, align 1
  %z3 = zext i8 %b3 to i64
  %s3 = shl i64 %z3, 24
  %p4 = getelementptr i8, ptr %p, i64 4
  %b4 = load i8, ptr %p4, align 1
  %z4 = zext i8 %b4 to i64
  %s4 = shl i64 %z4, 32
  %p5 = getelementptr i8, ptr %p, i64 5
  %b5 = load i8, ptr %p5, align 1
  %z5 = zext i8 %b5 to i64
  %s5 = shl i64 %z5, 40
  %p6 = getelementptr i8, ptr %p, i64 6
  %b6 = load i8, ptr %p6, align 1
  %z6 = zext i8 %b6 to i64
  %s6 = shl i64 %z6, 48
  %p7 = getelementptr i8, ptr %p, i64 7
  %b7 = load i8, ptr %p7, align 1
  %z7 = zext i8 %b7 to i64
  %s7 = shl i64 %z7, 56
  %r1 = or i64 %z0, %s1
  %r2 = or i64 %r1, %s2
  %r3 = or i64 %r2, %s3
  %r4 = or i64 %r3, %s4
  %r5 = or i64 %r4, %s5
  %r6 = or i64 %r5, %s6
  %r7 = or i64 %r6, %s7
  ret i64 %r7
}

define i64 @read64_add(ptr %p) {
entry:
  %p0 = getelementptr i8, ptr %p, i64 0
  %b0 = load i8, ptr %p0, align 1
  %z0 = zext i8 %b0 to i64
  %p1 = getelementptr i8, ptr %p, i64 1
  %b1 = load i8, ptr %p1, align 1
  %z1 = zext i8 %b1 to i64
  %s1 = shl i64 %z1, 8
  %p2 = getelementptr i8, ptr %p, i64 2
  %b2 = load i8, ptr %p2, align 1
  %z2 = zext i8 %b2 to i64
  %s2 = shl i64 %z2, 16
  %p3 = getelementptr i8, ptr %p, i64 3
  %b3 = load i8, ptr %p3, align 1
  %z3 = zext i8 %b3 to i64
  %s3 = shl i64 %z3, 24
  %p4 = getelementptr i8, ptr %p, i64 4
  %b4 = load i8, ptr %p4, align 1
  %z4 = zext i8 %b4 to i64
  %s4 = shl i64 %z4, 32
  %p5 = getelementptr i8, ptr %p, i64 5
  %b5 = load i8, ptr %p5, align 1
  %z5 = zext i8 %b5 to i64
  %s5 = shl i64 %z5, 40
  %p6 = getelementptr i8, ptr %p, i64 6
  %b6 = load i8, ptr %p6, align 1
  %z6 = zext i8 %b6 to i64
  %s6 = shl i64 %z6, 48
  %p7 = getelementptr i8, ptr %p, i64 7
  %b7 = load i8, ptr %p7, align 1
  %z7 = zext i8 %b7 to i64
  %s7 = shl i64 %z7, 56
  %r1 = add i64 %z0, %s1
  %r2 = add i64 %r1, %s2
  %r3 = add i64 %r2, %s3
  %r4 = add i64 %r3, %s4
  %r5 = add i64 %r4, %s5
  %r6 = add i64 %r5, %s6
  %r7 = add i64 %r6, %s7
  ret i64 %r7
}

define i64 @read64_overlap(ptr %p) {
entry:
  %p0 = getelementptr i8, ptr %p, i64 0
  %b0 = load i8, ptr %p0, align 1
  %z0 = zext i8 %b0 to i64
  %p1 = getelementptr i8, ptr %p, i64 1
  %b1 = load i8, ptr %p1, align 1
  %z1 = zext i8 %b1 to i64
  %s1 = shl i64 %z1, 7
  %p2 = getelementptr i8, ptr %p, i64 2
  %b2 = load i8, ptr %p2, align 1
  %z2 = zext i8 %b2 to i64
  %s2 = shl i64 %z2, 14
  %p3 = getelementptr i8, ptr %p, i64 3
  %b3 = load i8, ptr %p3, align 1
  %z3 = zext i8 %b3 to i64
  %s3 = shl i64 %z3, 21
  %p4 = getelementptr i8, ptr %p, i64 4
  %b4 = load i8, ptr %p4, align 1
  %z4 = zext i8 %b4 to i64
  %s4 = shl i64 %z4, 28
  %p5 = getelementptr i8, ptr %p, i64 5
  %b5 = load i8, ptr %p5, align 1
  %z5 = zext i8 %b5 to i64
  %s5 = shl i64 %z5, 35
  %p6 = getelementptr i8, ptr %p, i64 6
  %b6 = load i8, ptr %p6, align 1
  %z6 = zext i8 %b6 to i64
  %s6 = shl i64 %z6, 42
  %p7 = getelementptr i8, ptr %p, i64 7
  %b7 = load i8, ptr %p7, align 1
  %z7 = zext i8 %b7 to i64
  %s7 = shl i64 %z7, 49
  %r1 = add i64 %z0, %s1
  %r2 = add i64 %r1, %s2
  %r3 = add i64 %r2, %s3
  %r4 = add i64 %r3, %s4
  %r5 = add i64 %r4, %s5
  %r6 = add i64 %r5, %s6
  %r7 = add i64 %r6, %s7
  ret i64 %r7
}

define i64 @read64_volatile(ptr %p) {
entry:
  %p0 = getelementptr i8, ptr %p, i64 0
  %b0 = load volatile i8, ptr %p0, align 1
  %z0 = zext i8 %b0 to i64
  %p1 = getelementptr i8, ptr %p, i64 1
  %b1 = load volatile i8, ptr %p1, align 1
  %z1 = zext i8 %b1 to i64
  %s1 = shl i64 %z1, 8
  %p2 = getelementptr i8, ptr %p, i64 2
  %b2 = load volatile i8, ptr %p2, align 1
  %z2 = zext i8 %b2 to i64
  %s2 = shl i64 %z2, 16
  %p3 = getelementptr i8, ptr %p, i64 3
  %b3 = load volatile i8, ptr %p3, align 1
  %z3 = zext i8 %b3 to i64
  %s3 = shl i64 %z3, 24
  %p4 = getelementptr i8, ptr %p, i64 4
  %b4 = load volatile i8, ptr %p4, align 1
  %z4 = zext i8 %b4 to i64
  %s4 = shl i64 %z4, 32
  %p5 = getelementptr i8, ptr %p, i64 5
  %b5 = load volatile i8, ptr %p5, align 1
  %z5 = zext i8 %b5 to i64
  %s5 = shl i64 %z5, 40
  %p6 = getelementptr i8, ptr %p, i64 6
  %b6 = load volatile i8, ptr %p6, align 1
  %z6 = zext i8 %b6 to i64
  %s6 = shl i64 %z6, 48
  %p7 = getelementptr i8, ptr %p, i64 7
  %b7 = load volatile i8, ptr %p7, align 1
  %z7 = zext i8 %b7 to i64
  %s7 = shl i64 %z7, 56
  %r1 = add i64 %z0, %s1
  %r2 = add i64 %r1, %s2
  %r3 = add i64 %r2, %s3
  %r4 = add i64 %r3, %s4
  %r5 = add i64 %r4, %s5
  %r6 = add i64 %r5, %s6
  %r7 = add i64 %r6, %s7
  ret i64 %r7
}
