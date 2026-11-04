; Loads that fold into an instruction on memory across a store the alias
; query proves disjoint (doc/memory_disambiguation.md), and the stores
; that keep them apart: the same address, an overlap, an unknown pointer,
; another plain argument, or a call.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"

@counter = global i32 0
@other = global i32 0

declare void @touch(ptr)
; Writes only through its argument.
declare void @fill_word(ptr) memory(argmem: write)
; May write errno and nothing else.
declare double @scale(double) memory(errnomem: write)

; Read-modify-write over a store 8 bytes further on.
define void @rmw_offset(ptr %p, i32 %x) {
  %q = getelementptr i8, ptr %p, i64 8
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  store i32 7, ptr %q, align 4
  store i32 %sum, ptr %p, align 4
  ret void
}

; Over a store to another global.
define void @rmw_globals(i32 %x) {
  %old = load i32, ptr @counter, align 4
  %sum = sub i32 %old, %x
  store i32 7, ptr @other, align 4
  store i32 %sum, ptr @counter, align 4
  ret void
}

; Over a store through an argument the `noalias` one cannot be reached by.
define void @rmw_restrict(ptr noalias %p, ptr %q, i64 %x) {
  %old = load i64, ptr %p, align 8
  %sum = or i64 %old, %x
  store i64 0, ptr %q, align 8
  store i64 %sum, ptr %p, align 8
  ret void
}

; Over a store into the function's own array.
define i32 @rmw_local(ptr %p, i32 %x) {
  %local = alloca [2 x i32], align 4
  call void @touch(ptr %local)
  %old = load i32, ptr %p, align 4
  %sum = xor i32 %old, %x
  store i32 3, ptr %local, align 4
  store i32 %sum, ptr %p, align 4
  %back = load i32, ptr %local, align 4
  ret i32 %back
}

; A memory operand of a subtraction placed after a disjoint store.
define void @sub_offset(ptr %p, i32 %x) {
  %q = getelementptr i8, ptr %p, i64 8
  %r = getelementptr i8, ptr %p, i64 16
  %old = load i32, ptr %p, align 4
  store i32 7, ptr %q, align 4
  %d = sub i32 %x, %old
  store i32 %d, ptr %r, align 4
  ret void
}

; Over a call that writes only through its argument, into a global the
; `noalias` argument cannot point into.
define void @rmw_call_other(ptr noalias %p, i32 %x) {
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  call void @fill_word(ptr @other)
  store i32 %sum, ptr %p, align 4
  ret void
}

; Over a call that may write errno only: errno is an int, the access wider.
define void @rmw_call_errno(ptr %p, i64 %x, double %d) {
  %old = load i64, ptr %p, align 8
  %sum = add i64 %old, %x
  %r = call double @scale(double %d)
  store i64 %sum, ptr %p, align 8
  ret void
}

; The same, but a later store of the call's result selects the call first;
; a selected effect cannot be crossed, its instruction keeps the state it
; took.
define void @rmw_call_selected(ptr %p, i64 %x, double %d, ptr %out) {
  %old = load i64, ptr %p, align 8
  %sum = add i64 %old, %x
  %r = call double @scale(double %d)
  store i64 %sum, ptr %p, align 8
  store double %r, ptr %out, align 8
  ret void
}

; Over a store of a float: an int is never a float (`!tbaa`).
define void @rmw_tbaa(ptr %p, ptr %q, i32 %x) {
  %old = load i32, ptr %p, align 4, !tbaa !1
  %sum = add i32 %old, %x
  store float 0.0, ptr %q, align 4, !tbaa !4
  store i32 %sum, ptr %p, align 4, !tbaa !1
  ret void
}

; Over a store in another scope of an inlined function's `noalias`
; arguments (`!alias.scope`, `!noalias`).
define void @rmw_scoped(ptr %p, ptr %q, i32 %x) {
  %old = load i32, ptr %p, align 4, !alias.scope !10, !noalias !11
  %sum = add i32 %old, %x
  store i32 7, ptr %q, align 4, !alias.scope !11, !noalias !10
  store i32 %sum, ptr %p, align 4, !alias.scope !10, !noalias !11
  ret void
}

; The stores in between may write the loaded bytes: no instruction on
; memory, the read stays before the store.
define void @rmw_same(ptr %p, i32 %x) {
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  store i32 7, ptr %p, align 4
  store i32 %sum, ptr %p, align 4
  ret void
}

define void @rmw_overlap(ptr %p, i32 %x) {
  %q = getelementptr i8, ptr %p, i64 3
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  store i8 7, ptr %q, align 1
  store i32 %sum, ptr %p, align 4
  ret void
}

define void @rmw_arguments(ptr %p, ptr %q, i32 %x) {
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  store i32 7, ptr %q, align 4
  store i32 %sum, ptr %p, align 4
  ret void
}

define void @rmw_global_argument(ptr %q, i32 %x) {
  %old = load i32, ptr @counter, align 4
  %sum = add i32 %old, %x
  store i32 7, ptr %q, align 4
  store i32 %sum, ptr @counter, align 4
  ret void
}

define void @rmw_call(ptr %p, i32 %x) {
  %q = getelementptr i8, ptr %p, i64 8
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  call void @touch(ptr %q)
  store i32 %sum, ptr %p, align 4
  ret void
}

define void @sub_same(ptr %p, i32 %x) {
  %r = getelementptr i8, ptr %p, i64 16
  %old = load i32, ptr %p, align 4
  store i32 7, ptr %p, align 4
  %d = sub i32 %x, %old
  store i32 %d, ptr %r, align 4
  ret void
}

; The call may write the loaded object through its argument, though at
; other bytes: its extent is unknown.
define void @rmw_call_same(ptr %p, i32 %x) {
  %q = getelementptr i8, ptr %p, i64 8
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  call void @fill_word(ptr %q)
  store i32 %sum, ptr %p, align 4
  ret void
}

; A char store may write any type's bytes.
define void @rmw_tbaa_char(ptr %p, ptr %q, i32 %x) {
  %old = load i32, ptr %p, align 4, !tbaa !1
  %sum = add i32 %old, %x
  store i8 7, ptr %q, align 1, !tbaa !5
  store i32 %sum, ptr %p, align 4, !tbaa !1
  ret void
}

!0 = !{!"Simple C/C++ TBAA"}
!1 = !{!2, !2, i64 0}
!2 = !{!"int", !3, i64 0}
!3 = !{!"omnipotent char", !0, i64 0}
!4 = !{!6, !6, i64 0}
!5 = !{!3, !3, i64 0}
!6 = !{!"float", !3, i64 0}
!10 = !{!12}
!11 = !{!13}
!12 = distinct !{!12, !14, !"callee: argument 0"}
!13 = distinct !{!13, !14, !"callee: argument 1"}
!14 = distinct !{!14, !"callee"}
