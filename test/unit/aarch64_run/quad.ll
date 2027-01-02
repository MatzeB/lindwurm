target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; fp128 as AArch64 Linux's long double: arithmetic, compares, conversions,
; constants, memory, selects, joins and calls, through the runtime library,
; against their llc copies. Every result is returned as its bits.

define fp128 @arith(fp128 %a, fp128 %b) {
  %s = fadd fp128 %a, %b
  %d = fsub fp128 %s, %b
  %m = fmul fp128 %d, %a
  %q = fdiv fp128 %m, %b
  %n = fneg fp128 %q
  ret fp128 %n
}

define fp128 @remainder(fp128 %a, fp128 %b) {
  %r = frem fp128 %a, %b
  ret fp128 %r
}

define i32 @compares(fp128 %a, fp128 %b) {
  %c0 = fcmp oeq fp128 %a, %b
  %c1 = fcmp olt fp128 %a, %b
  %c2 = fcmp ole fp128 %a, %b
  %c3 = fcmp ogt fp128 %a, %b
  %c4 = fcmp oge fp128 %a, %b
  %c5 = fcmp une fp128 %a, %b
  %c6 = fcmp uno fp128 %a, %b
  %c7 = fcmp ult fp128 %a, %b
  %c8 = fcmp ord fp128 %a, %b
  %z0 = zext i1 %c0 to i32
  %z1 = zext i1 %c1 to i32
  %z2 = zext i1 %c2 to i32
  %z3 = zext i1 %c3 to i32
  %z4 = zext i1 %c4 to i32
  %z5 = zext i1 %c5 to i32
  %z6 = zext i1 %c6 to i32
  %z7 = zext i1 %c7 to i32
  %z8 = zext i1 %c8 to i32
  %s1 = shl i32 %z1, 1
  %s2 = shl i32 %z2, 2
  %s3 = shl i32 %z3, 3
  %s4 = shl i32 %z4, 4
  %s5 = shl i32 %z5, 5
  %s6 = shl i32 %z6, 6
  %s7 = shl i32 %z7, 7
  %s8 = shl i32 %z8, 8
  %o1 = or i32 %z0, %s1
  %o2 = or i32 %o1, %s2
  %o3 = or i32 %o2, %s3
  %o4 = or i32 %o3, %s4
  %o5 = or i32 %o4, %s5
  %o6 = or i32 %o5, %s6
  %o7 = or i32 %o6, %s7
  %o8 = or i32 %o7, %s8
  ret i32 %o8
}

define fp128 @from_double(double %x) {
  %r = fpext double %x to fp128
  ret fp128 %r
}

define fp128 @from_float(float %x) {
  %r = fpext float %x to fp128
  ret fp128 %r
}

define double @to_double(fp128 %x) {
  %r = fptrunc fp128 %x to double
  ret double %r
}

define float @to_float(fp128 %x) {
  %r = fptrunc fp128 %x to float
  ret float %r
}

define i64 @to_integers(fp128 %x) {
  %s = fptosi fp128 %x to i32
  %u = fptoui fp128 %x to i32
  %sz = zext i32 %s to i64
  %uz = zext i32 %u to i64
  %us = shl i64 %uz, 32
  %r = or i64 %sz, %us
  ret i64 %r
}

define i64 @to_i64(fp128 %x) {
  %r = fptosi fp128 %x to i64
  ret i64 %r
}

define i128 @to_i128(fp128 %x) {
  %r = fptosi fp128 %x to i128
  ret i128 %r
}

define fp128 @from_integers(i32 %a, i64 %b, i128 %c) {
  %x = sitofp i32 %a to fp128
  %y = uitofp i64 %b to fp128
  %z = sitofp i128 %c to fp128
  %s = fadd fp128 %x, %y
  %t = fadd fp128 %s, %z
  ret fp128 %t
}

define fp128 @constants(i1 %c) {
  %r = select i1 %c, fp128 0xL00000000000000004000921FB54442D1, fp128 0xL0000000000000000BFFF000000000000
  %s = fadd fp128 %r, 0xL00000000000000003FFF800000000000
  ret fp128 %s
}

define void @copy(ptr %d, ptr %s) {
  %v = load fp128, ptr %s, align 16
  %w = fadd fp128 %v, %v
  store fp128 %w, ptr %d, align 16
  ret void
}

define fp128 @unaligned(ptr %p) {
  %q = getelementptr i8, ptr %p, i64 1
  %v = load fp128, ptr %q, align 1
  ret fp128 %v
}

define fp128 @join(i32 %n, fp128 %x) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %acc = phi fp128 [ 0xL00000000000000000000000000000000, %entry ], [ %acc.next, %loop ]
  %acc.next = fadd fp128 %acc, %x
  %i.next = add i32 %i, 1
  %done = icmp sge i32 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret fp128 %acc.next
}

define fp128 @magnitudes(fp128 %a, fp128 %b) {
  %x = call fp128 @llvm.fabs.f128(fp128 %a)
  %y = call fp128 @llvm.copysign.f128(fp128 %x, fp128 %b)
  ret fp128 %y
}

define fp128 @math(fp128 %a, fp128 %b) {
  %s = call fp128 @llvm.sqrt.f128(fp128 %a)
  %f = call fp128 @llvm.floor.f128(fp128 %s)
  %m = call fp128 @llvm.maxnum.f128(fp128 %f, fp128 %b)
  %p = call fp128 @llvm.fmuladd.f128(fp128 %m, fp128 %a, fp128 %b)
  ret fp128 %p
}

define fp128 @split_modf(fp128 %a, ptr %p) {
  %r = call { fp128, fp128 } @llvm.modf.f128(fp128 %a)
  %i = extractvalue { fp128, fp128 } %r, 1
  store fp128 %i, ptr %p
  %f = extractvalue { fp128, fp128 } %r, 0
  ret fp128 %f
}

define fp128 @many(fp128 %a, fp128 %b, fp128 %c, fp128 %d, fp128 %e, fp128 %f, fp128 %g, fp128 %h, fp128 %i, fp128 %j) {
  %s1 = fadd fp128 %a, %j
  %s2 = fsub fp128 %s1, %i
  %s3 = fmul fp128 %s2, %h
  ret fp128 %s3
}

define fp128 @calls_many(fp128 %a) {
  %r = call fp128 @many(fp128 %a, fp128 %a, fp128 %a, fp128 %a, fp128 %a, fp128 %a, fp128 %a, fp128 %a, fp128 0xL00000000000000004000000000000000, fp128 0xL00000000000000004000800000000000)
  ret fp128 %r
}

define { fp128, fp128 } @pair(fp128 %a, fp128 %b) {
  %s = fadd fp128 %a, %b
  %p0 = insertvalue { fp128, fp128 } poison, fp128 %s, 0
  %p1 = insertvalue { fp128, fp128 } %p0, fp128 %a, 1
  ret { fp128, fp128 } %p1
}

define fp128 @takes_pair(fp128 %a, fp128 %b) {
  %r = call { fp128, fp128 } @pair(fp128 %a, fp128 %b)
  %x = extractvalue { fp128, fp128 } %r, 0
  %y = extractvalue { fp128, fp128 } %r, 1
  %z = fsub fp128 %x, %y
  ret fp128 %z
}
