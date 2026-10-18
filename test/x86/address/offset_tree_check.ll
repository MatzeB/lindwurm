; Scalar oracle for offset_tree.ll, including negative indices, stores,
; escaping pointers, a third address register, and unaligned packed reads.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
@data = global [16 x i64] [i64 100, i64 101, i64 102, i64 103, i64 104, i64 105, i64 106, i64 107, i64 108, i64 109, i64 110, i64 111, i64 112, i64 113, i64 114, i64 115], align 8
@a = global [64 x i16] zeroinitializer, align 32
@b = global [64 x i16] zeroinitializer, align 32
@out = global [18 x i32] zeroinitializer, align 32
@message = private constant [18 x i8] c"offset check: %d\0A\00"
declare i32 @printf(ptr, ...)
declare i64 @offset_reads(ptr, i64)
declare void @offset_stores(ptr, i64, i64)
declare ptr @offset_escape(ptr, i64, ptr)
declare i64 @variable_offset(ptr, i64, i64)
declare void @dot_pairs(ptr, ptr, ptr, i64)

define i32 @check(i1 %ok, i32 %number, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %printed = call i32 (ptr, ...) @printf(ptr @message, i32 %number)
  %next = add i32 %failures, 1
  ret i32 %next
pass:
  ret i32 %failures
}

define i32 @main() {
entry:
  %r0 = call i64 @offset_reads(ptr @data, i64 3)
  %c0 = icmp eq i64 %r0, 313
  %f0 = call i32 @check(i1 %c0, i32 1, i32 0)
  %mid = getelementptr [16 x i64], ptr @data, i64 0, i64 8
  %rn = call i64 @offset_reads(ptr %mid, i64 -3)
  %cn = icmp eq i64 %rn, 319
  %fn = call i32 @check(i1 %cn, i32 2, i32 %f0)
  %slot = alloca i64, align 8
  %escaped = call ptr @offset_escape(ptr @data, i64 3, ptr %slot)
  %expected = getelementptr [16 x i64], ptr @data, i64 0, i64 4
  %ce = icmp eq ptr %escaped, %expected
  %fe = call i32 @check(i1 %ce, i32 3, i32 %fn)
  %loaded = load i64, ptr %slot, align 8
  %cl = icmp eq i64 %loaded, 103
  %fl = call i32 @check(i1 %cl, i32 4, i32 %fe)
  %rv = call i64 @variable_offset(ptr @data, i64 5, i64 -16)
  %cv = icmp eq i64 %rv, 208
  %fv = call i32 @check(i1 %cv, i32 5, i32 %fl)
  call void @offset_stores(ptr %mid, i64 -3, i64 -987654321)
  br label %stores
stores:
  %j = phi i64 [ 0, %entry ], [ %jn, %stores ]
  %fs = phi i32 [ %fv, %entry ], [ %fsn, %stores ]
  %p = getelementptr [16 x i64], ptr @data, i64 0, i64 %j
  %v = load i64, ptr %p, align 8
  %c4 = icmp eq i64 %j, 4
  %c5 = icmp eq i64 %j, 5
  %c7 = icmp eq i64 %j, 7
  %s45 = or i1 %c4, %c5
  %selected = or i1 %s45, %c7
  %original = add i64 %j, 100
  %want = select i1 %selected, i64 -987654321, i64 %original
  %cs = icmp eq i64 %v, %want
  %fsn = call i32 @check(i1 %cs, i32 6, i32 %fs)
  %jn = add i64 %j, 1
  %done = icmp eq i64 %jn, 16
  br i1 %done, label %init, label %stores
init:
  %i = phi i64 [ 0, %stores ], [ %in, %init ]
  %ap = getelementptr [64 x i16], ptr @a, i64 0, i64 %i
  %bp = getelementptr [64 x i16], ptr @b, i64 0, i64 %i
  %x = mul i64 %i, 23003
  %y = mul i64 %i, 12345
  %z = xor i64 %y, 31
  %av = trunc i64 %x to i16
  %bv = trunc i64 %z to i16
  store i16 %av, ptr %ap, align 2
  store i16 %bv, ptr %bp, align 2
  %in = add i64 %i, 1
  %idone = icmp eq i64 %in, 64
  br i1 %idone, label %packed, label %init
packed:
  ; The first pair exercises PMADDWD's modulo-i32 overflow.
  %a1 = getelementptr [64 x i16], ptr @a, i64 0, i64 1
  %a2 = getelementptr [64 x i16], ptr @a, i64 0, i64 2
  %b1 = getelementptr [64 x i16], ptr @b, i64 0, i64 1
  %b2 = getelementptr [64 x i16], ptr @b, i64 0, i64 2
  store i16 -32768, ptr %a1, align 2
  store i16 -32768, ptr %a2, align 2
  store i16 -32768, ptr %b1, align 2
  store i16 -32768, ptr %b2, align 2
  %output = getelementptr [18 x i32], ptr @out, i64 0, i64 1
  %end = getelementptr [18 x i32], ptr @out, i64 0, i64 17
  store i32 1234567, ptr @out, align 4
  store i32 -7654321, ptr %end, align 4
  call void @dot_pairs(ptr @a, ptr @b, ptr %output, i64 2)
  br label %verify
verify:
  %k = phi i64 [ 0, %packed ], [ %kn, %verify ]
  %fp = phi i32 [ %fsn, %packed ], [ %fpn, %verify ]
  %twok = shl i64 %k, 1
  %ix = add i64 %twok, 1
  %iy = add i64 %ix, 1
  %axp = getelementptr [64 x i16], ptr @a, i64 0, i64 %ix
  %ayp = getelementptr [64 x i16], ptr @a, i64 0, i64 %iy
  %bxp = getelementptr [64 x i16], ptr @b, i64 0, i64 %ix
  %byp = getelementptr [64 x i16], ptr @b, i64 0, i64 %iy
  %ax = load i16, ptr %axp, align 2
  %ay = load i16, ptr %ayp, align 2
  %bx = load i16, ptr %bxp, align 2
  %by = load i16, ptr %byp, align 2
  %axw = sext i16 %ax to i32
  %ayw = sext i16 %ay to i32
  %bxw = sext i16 %bx to i32
  %byw = sext i16 %by to i32
  %px = mul i32 %axw, %bxw
  %py = mul i32 %ayw, %byw
  %sum = add i32 %px, %py
  %op = getelementptr i32, ptr %output, i64 %k
  %actual = load i32, ptr %op, align 4
  %cp = icmp eq i32 %sum, %actual
  %fpn = call i32 @check(i1 %cp, i32 7, i32 %fp)
  %kn = add i64 %k, 1
  %kdone = icmp eq i64 %kn, 16
  br i1 %kdone, label %canaries, label %verify
canaries:
  %first = load i32, ptr @out, align 4
  %last = load i32, ptr %end, align 4
  %cf = icmp eq i32 %first, 1234567
  %ff = call i32 @check(i1 %cf, i32 8, i32 %fpn)
  %ct = icmp eq i32 %last, -7654321
  %ft = call i32 @check(i1 %ct, i32 9, i32 %ff)
  ret i32 %ft
}
