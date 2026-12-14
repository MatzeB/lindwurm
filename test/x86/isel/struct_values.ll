; Struct and array values as a whole: loaded, stored, selected, frozen, in a
; phi, passed and returned. Every function here copies the value at %p to %q;
; none may write the padding in between, which struct_values_check.ll checks.
; They become one operation for each scalar (isel/aggregates.py).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare { i64, i32 } @id_flat(i32, i64, i64, i64, i64, { i64, i32 }, i64)

define void @copy_flat(ptr %p, ptr %q) {
  %v = load { i64, i32 }, ptr %p
  store { i64, i32 } %v, ptr %q
  ret void
}

define void @call_flat(ptr %p, ptr %q) {
  %v = load { i64, i32 }, ptr %p
  %r = call { i64, i32 } @id_flat(i32 1, i64 0, i64 0, i64 0, i64 0, { i64, i32 } %v, i64 2)
  store { i64, i32 } %r, ptr %q
  ret void
}

define void @volatile_flat(ptr %p, ptr %q) {
  %v = load volatile { i64, i32 }, ptr %p, align 4
  store volatile { i64, i32 } %v, ptr %q, align 4
  ret void
}

declare { float, double, i8 } @id_fp(i32, i64, i64, i64, i64, { float, double, i8 }, i64)

define void @copy_fp(ptr %p, ptr %q) {
  %v = load { float, double, i8 }, ptr %p
  store { float, double, i8 } %v, ptr %q
  ret void
}

define void @call_fp(ptr %p, ptr %q) {
  %v = load { float, double, i8 }, ptr %p
  %r = call { float, double, i8 } @id_fp(i32 1, i64 0, i64 0, i64 0, i64 0, { float, double, i8 } %v, i64 2)
  store { float, double, i8 } %r, ptr %q
  ret void
}

declare [3 x i32] @id_array(i32, i64, i64, i64, i64, [3 x i32], i64)

define void @copy_array(ptr %p, ptr %q) {
  %v = load [3 x i32], ptr %p
  store [3 x i32] %v, ptr %q
  ret void
}

define void @call_array(ptr %p, ptr %q) {
  %v = load [3 x i32], ptr %p
  %r = call [3 x i32] @id_array(i32 1, i64 0, i64 0, i64 0, i64 0, [3 x i32] %v, i64 2)
  store [3 x i32] %r, ptr %q
  ret void
}

declare { i8, { i32, [2 x i16] }, ptr } @id_nested(i32, i64, i64, i64, i64, { i8, { i32, [2 x i16] }, ptr }, i64)

define void @copy_nested(ptr %p, ptr %q) {
  %v = load { i8, { i32, [2 x i16] }, ptr }, ptr %p
  store { i8, { i32, [2 x i16] }, ptr } %v, ptr %q
  ret void
}

define void @call_nested(ptr %p, ptr %q) {
  %v = load { i8, { i32, [2 x i16] }, ptr }, ptr %p
  %r = call { i8, { i32, [2 x i16] }, ptr } @id_nested(i32 1, i64 0, i64 0, i64 0, i64 0, { i8, { i32, [2 x i16] }, ptr } %v, i64 2)
  store { i8, { i32, [2 x i16] }, ptr } %r, ptr %q
  ret void
}

; Three rounds, whose last takes what %p holds over the edge.
define void @loop_nested(ptr %p, ptr %q) {
entry:
  br label %loop
loop:
  %v = phi { i8, { i32, [2 x i16] }, ptr } [ zeroinitializer, %entry ], [ %w, %loop ]
  %k = phi i32 [ 0, %entry ], [ %k2, %loop ]
  %f = freeze { i8, { i32, [2 x i16] }, ptr } %v
  %x = load { i8, { i32, [2 x i16] }, ptr }, ptr %p
  %c = icmp eq i32 %k, 1
  %w = select i1 %c, { i8, { i32, [2 x i16] }, ptr } %x, { i8, { i32, [2 x i16] }, ptr } %f
  %k2 = add i32 %k, 1
  %done = icmp eq i32 %k2, 3
  br i1 %done, label %exit, label %loop
exit:
  store { i8, { i32, [2 x i16] }, ptr } %w, ptr %q
  ret void
}

define void @volatile_nested(ptr %p, ptr %q) {
  %v = load volatile { i8, { i32, [2 x i16] }, ptr }, ptr %p, align 4
  store volatile { i8, { i32, [2 x i16] }, ptr } %v, ptr %q, align 4
  ret void
}

declare <{ i8, i32, i16 }> @id_packed(i32, i64, i64, i64, i64, <{ i8, i32, i16 }>, i64)

define void @copy_packed(ptr %p, ptr %q) {
  %v = load <{ i8, i32, i16 }>, ptr %p
  store <{ i8, i32, i16 }> %v, ptr %q
  ret void
}

define void @call_packed(ptr %p, ptr %q) {
  %v = load <{ i8, i32, i16 }>, ptr %p
  %r = call <{ i8, i32, i16 }> @id_packed(i32 1, i64 0, i64 0, i64 0, i64 0, <{ i8, i32, i16 }> %v, i64 2)
  store <{ i8, i32, i16 }> %r, ptr %q
  ret void
}

declare { i32, i128, i16 } @id_wide(i32, i64, i64, i64, i64, { i32, i128, i16 }, i64)

define void @copy_wide(ptr %p, ptr %q) {
  %v = load { i32, i128, i16 }, ptr %p
  store { i32, i128, i16 } %v, ptr %q
  ret void
}

define void @call_wide(ptr %p, ptr %q) {
  %v = load { i32, i128, i16 }, ptr %p
  %r = call { i32, i128, i16 } @id_wide(i32 1, i64 0, i64 0, i64 0, i64 0, { i32, i128, i16 } %v, i64 2)
  store { i32, i128, i16 } %r, ptr %q
  ret void
}

; Three rounds, whose last takes what %p holds over the edge.
define void @loop_wide(ptr %p, ptr %q) {
entry:
  br label %loop
loop:
  %v = phi { i32, i128, i16 } [ zeroinitializer, %entry ], [ %w, %loop ]
  %k = phi i32 [ 0, %entry ], [ %k2, %loop ]
  %f = freeze { i32, i128, i16 } %v
  %x = load { i32, i128, i16 }, ptr %p
  %c = icmp eq i32 %k, 1
  %w = select i1 %c, { i32, i128, i16 } %x, { i32, i128, i16 } %f
  %k2 = add i32 %k, 1
  %done = icmp eq i32 %k2, 3
  br i1 %done, label %exit, label %loop
exit:
  store { i32, i128, i16 } %w, ptr %q
  ret void
}

define void @volatile_wide(ptr %p, ptr %q) {
  %v = load volatile { i32, i128, i16 }, ptr %p, align 4
  store volatile { i32, i128, i16 } %v, ptr %q, align 4
  ret void
}

declare { i128, i32 } @id_pair(i32, i64, i64, i64, i64, { i128, i32 }, i64)

define void @copy_pair(ptr %p, ptr %q) {
  %v = load { i128, i32 }, ptr %p
  store { i128, i32 } %v, ptr %q
  ret void
}

define void @call_pair(ptr %p, ptr %q) {
  %v = load { i128, i32 }, ptr %p
  %r = call { i128, i32 } @id_pair(i32 1, i64 0, i64 0, i64 0, i64 0, { i128, i32 } %v, i64 2)
  store { i128, i32 } %r, ptr %q
  ret void
}

declare { [2 x i128], { i128, i8 } } @id_large(i32, i64, i64, i64, i64, { [2 x i128], { i128, i8 } }, i64)

define void @copy_large(ptr %p, ptr %q) {
  %v = load { [2 x i128], { i128, i8 } }, ptr %p
  store { [2 x i128], { i128, i8 } } %v, ptr %q
  ret void
}

define void @call_large(ptr %p, ptr %q) {
  %v = load { [2 x i128], { i128, i8 } }, ptr %p
  %r = call { [2 x i128], { i128, i8 } } @id_large(i32 1, i64 0, i64 0, i64 0, i64 0, { [2 x i128], { i128, i8 } } %v, i64 2)
  store { [2 x i128], { i128, i8 } } %r, ptr %q
  ret void
}

declare { i8, <4 x i32>, [1 x <2 x double>] } @id_vector(i32, i64, i64, i64, i64, { i8, <4 x i32>, [1 x <2 x double>] }, i64)

define void @copy_vector(ptr %p, ptr %q) {
  %v = load { i8, <4 x i32>, [1 x <2 x double>] }, ptr %p
  store { i8, <4 x i32>, [1 x <2 x double>] } %v, ptr %q
  ret void
}

define void @call_vector(ptr %p, ptr %q) {
  %v = load { i8, <4 x i32>, [1 x <2 x double>] }, ptr %p
  %r = call { i8, <4 x i32>, [1 x <2 x double>] } @id_vector(i32 1, i64 0, i64 0, i64 0, i64 0, { i8, <4 x i32>, [1 x <2 x double>] } %v, i64 2)
  store { i8, <4 x i32>, [1 x <2 x double>] } %r, ptr %q
  ret void
}

; Three rounds, whose last takes what %p holds over the edge.
define void @loop_vector(ptr %p, ptr %q) {
entry:
  br label %loop
loop:
  %v = phi { i8, <4 x i32>, [1 x <2 x double>] } [ zeroinitializer, %entry ], [ %w, %loop ]
  %k = phi i32 [ 0, %entry ], [ %k2, %loop ]
  %f = freeze { i8, <4 x i32>, [1 x <2 x double>] } %v
  %x = load { i8, <4 x i32>, [1 x <2 x double>] }, ptr %p
  %c = icmp eq i32 %k, 1
  %w = select i1 %c, { i8, <4 x i32>, [1 x <2 x double>] } %x, { i8, <4 x i32>, [1 x <2 x double>] } %f
  %k2 = add i32 %k, 1
  %done = icmp eq i32 %k2, 3
  br i1 %done, label %exit, label %loop
exit:
  store { i8, <4 x i32>, [1 x <2 x double>] } %w, ptr %q
  ret void
}

declare { i8, fp128 } @id_quad(i32, i64, i64, i64, i64, { i8, fp128 }, i64)

define void @copy_quad(ptr %p, ptr %q) {
  %v = load { i8, fp128 }, ptr %p
  store { i8, fp128 } %v, ptr %q
  ret void
}

define void @call_quad(ptr %p, ptr %q) {
  %v = load { i8, fp128 }, ptr %p
  %r = call { i8, fp128 } @id_quad(i32 1, i64 0, i64 0, i64 0, i64 0, { i8, fp128 } %v, i64 2)
  store { i8, fp128 } %r, ptr %q
  ret void
}

; Three rounds, whose last takes what %p holds over the edge.
define void @loop_quad(ptr %p, ptr %q) {
entry:
  br label %loop
loop:
  %v = phi { i8, fp128 } [ zeroinitializer, %entry ], [ %w, %loop ]
  %k = phi i32 [ 0, %entry ], [ %k2, %loop ]
  %f = freeze { i8, fp128 } %v
  %x = load { i8, fp128 }, ptr %p
  %c = icmp eq i32 %k, 1
  %w = select i1 %c, { i8, fp128 } %x, { i8, fp128 } %f
  %k2 = add i32 %k, 1
  %done = icmp eq i32 %k2, 3
  br i1 %done, label %exit, label %loop
exit:
  store { i8, fp128 } %w, ptr %q
  ret void
}

; Built member by member, some of them twice and one as a whole, and taken
; apart again by more reads than are followed one by one.
define void @chain_nested(ptr %p, ptr %q) {
  %l = load { i8, { i32, [2 x i16] }, ptr }, ptr %p
  %a = extractvalue { i8, { i32, [2 x i16] }, ptr } %l, 0
  %b = extractvalue { i8, { i32, [2 x i16] }, ptr } %l, 1, 0
  %c = extractvalue { i8, { i32, [2 x i16] }, ptr } %l, 1, 1, 0
  %d = extractvalue { i8, { i32, [2 x i16] }, ptr } %l, 1, 1, 1
  %e = extractvalue { i8, { i32, [2 x i16] }, ptr } %l, 2
  %i0 = insertvalue { i32, [2 x i16] } poison, i32 %b, 0
  %i1 = insertvalue { i32, [2 x i16] } %i0, i16 %d, 1, 0
  %i2 = insertvalue { i32, [2 x i16] } %i1, i16 %d, 1, 1
  %i3 = insertvalue { i32, [2 x i16] } %i2, i16 %c, 1, 0
  %v0 = insertvalue { i8, { i32, [2 x i16] }, ptr } zeroinitializer, i32 7, 1, 0
  %v1 = insertvalue { i8, { i32, [2 x i16] }, ptr } %v0, ptr %e, 2
  %v2 = insertvalue { i8, { i32, [2 x i16] }, ptr } %v1, { i32, [2 x i16] } %i3, 1
  %v3 = insertvalue { i8, { i32, [2 x i16] }, ptr } %v2, i8 %a, 0
  store { i8, { i32, [2 x i16] }, ptr } %v3, ptr %q
  %f = extractvalue { i8, { i32, [2 x i16] }, ptr } %v3, 0
  %g = extractvalue { i8, { i32, [2 x i16] }, ptr } %v3, 1, 0
  %h = extractvalue { i8, { i32, [2 x i16] }, ptr } %v3, 1, 1, 0
  %j = extractvalue { i8, { i32, [2 x i16] }, ptr } %v3, 1, 1, 1
  %k = extractvalue { i8, { i32, [2 x i16] }, ptr } %v3, 2
  %m = extractvalue { i8, { i32, [2 x i16] }, ptr } %v3, 1
  %n = extractvalue { i32, [2 x i16] } %m, 1
  %o = extractvalue { i8, { i32, [2 x i16] }, ptr } %v3, 1, 1
  %qg = getelementptr { i8, { i32, [2 x i16] }, ptr }, ptr %q, i32 0, i32 1
  %qh = getelementptr { i8, { i32, [2 x i16] }, ptr }, ptr %q, i32 0, i32 1, i32 1
  %qj = getelementptr { i8, { i32, [2 x i16] }, ptr }, ptr %q, i32 0, i32 1, i32 1, i32 1
  %qk = getelementptr { i8, { i32, [2 x i16] }, ptr }, ptr %q, i32 0, i32 2
  store volatile i8 %f, ptr %q
  store volatile i32 %g, ptr %qg
  store volatile i16 %h, ptr %qh
  store volatile i16 %j, ptr %qj
  store volatile ptr %k, ptr %qk
  store { i32, [2 x i16] } %m, ptr %qg
  store [2 x i16] %n, ptr %qh
  store [2 x i16] %o, ptr %qh
  ret void
}
