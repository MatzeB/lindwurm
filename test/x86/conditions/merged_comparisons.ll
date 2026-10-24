; Two comparisons with the same constant, joined by `and` or `or`, as one
; comparison of the values joined bitwise (isel/generic_rewrite.py).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; gcc's bitmap_operation: `while (a_elt || b_elt)`, a logical `or` of two
; pointers' null tests, is one `or` and a branch on its flags.
define i32 @either_list(ptr %a, ptr %b) {
entry:
  br label %loop

loop:
  %x = phi ptr [ %a, %entry ], [ %x.next, %loop ]
  %y = phi ptr [ %b, %entry ], [ %y.next, %loop ]
  %n = phi i32 [ 0, %entry ], [ %n.next, %loop ]
  %n.next = add i32 %n, 1
  %x.next = load ptr, ptr %x, align 8
  %y.next = load ptr, ptr %y, align 8
  %x.more = icmp ne ptr %x.next, null
  %y.more = icmp ne ptr %y.next, null
  %more = select i1 %x.more, i1 true, i1 %y.more
  br i1 %more, label %loop, label %exit

exit:
  ret i32 %n.next
}

; Bitwise, with the constant on the left of one comparison.
define i1 @any_set(i64 %a, i64 %b) {
  %a.set = icmp ne i64 %a, 0
  %b.set = icmp ne i64 0, %b
  %set = or i1 %a.set, %b.set
  ret i1 %set
}

; A logical `and`: both zero.
define i1 @both_clear(i32 %a, i32 %b) {
  %a.clear = icmp eq i32 %a, 0
  %b.clear = icmp eq i32 %b, 0
  %clear = select i1 %a.clear, i1 %b.clear, i1 false
  ret i1 %clear
}

; Either sign set: the sign of the `or`.
define i1 @any_negative(i32 %a, i32 %b) {
  %a.negative = icmp slt i32 %a, 0
  %b.negative = icmp slt i32 %b, 0
  %negative = or i1 %a.negative, %b.negative
  ret i1 %negative
}

; Both all ones: the `and` is all ones.
define i1 @both_ones(i16 %a, i16 %b) {
  %a.ones = icmp eq i16 %a, -1
  %b.ones = icmp eq i16 %b, -1
  %ones = and i1 %a.ones, %b.ones
  ret i1 %ones
}

; Three tests become one.
define i1 @any_of_three(i64 %a, i64 %b, i64 %c) {
  %a.set = icmp ne i64 %a, 0
  %b.set = icmp ne i64 %b, 0
  %c.set = icmp ne i64 %c, 0
  %ab = or i1 %a.set, %b.set
  %abc = or i1 %ab, %c.set
  ret i1 %abc
}

; One mask for both: `(x & m) == 0 && (y & m) == 0` is `((x | y) & m) == 0`,
; one `bt` for a single bit.
define i1 @both_free(i64 %a, i64 %b, i64 %n) {
  %m = shl i64 1, %n
  %a.bit = and i64 %a, %m
  %b.bit = and i64 %m, %b
  %a.free = icmp eq i64 %a.bit, 0
  %b.free = icmp eq i64 %b.bit, 0
  %free = select i1 %a.free, i1 %b.free, i1 false
  ret i1 %free
}

; A constant mask: one `test`.
define i1 @any_low(i32 %a, i32 %b) {
  %a.low = and i32 %a, 255
  %b.low = and i32 %b, 255
  %a.set = icmp ne i32 %a.low, 0
  %b.set = icmp ne i32 %b.low, 0
  %set = or i1 %a.set, %b.set
  ret i1 %set
}

; The select read the load only when `%a` was zero; the `or` reads it
; always, frozen, and the load still folds into the `or`.
define i1 @any_loaded(i64 %a, ptr %q) {
  %b = load i64, ptr %q, align 8
  %a.set = icmp ne i64 %a, 0
  %b.set = icmp ne i64 %b, 0
  %set = select i1 %a.set, i1 true, i1 %b.set
  ret i1 %set
}

; A `noundef` second value is never poison and needs no freeze.
define i1 @both_clear_noundef(i32 %a, i32 noundef %b) {
  %a.clear = icmp eq i32 %a, 0
  %b.clear = icmp eq i32 %b, 0
  %clear = select i1 %a.clear, i1 %b.clear, i1 false
  ret i1 %clear
}

; Not merged: different predicates, a comparison with another user, and
; `x == 0 || y == 0`, which no bitwise join of the two decides.
define i1 @kept(i32 %a, i32 %b, i32 %c, i32 %d, ptr %out) {
  %a.set = icmp ne i32 %a, 0
  %b.clear = icmp eq i32 %b, 0
  %mixed = or i1 %a.set, %b.clear
  %c.set = icmp ne i32 %c, 0
  %d.set = icmp ne i32 %d, 0
  store i1 %d.set, ptr %out, align 1
  %shared = or i1 %c.set, %d.set
  %c.clear = icmp eq i32 %c, 0
  %d.clear = icmp eq i32 %d, 0
  %either.clear = or i1 %c.clear, %d.clear
  %first = xor i1 %mixed, %shared
  %all = xor i1 %first, %either.clear
  ret i1 %all
}
