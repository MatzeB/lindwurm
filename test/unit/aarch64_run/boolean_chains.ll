; Branches and selects on an AND or OR of a compare with a boolean of
; another block: an argument of the join that is 0 or 1, one whose upper
; bits may be anything, a compare of another block, and in a loop;
; a compare that the chain and another block read.
; Each function takes three i64 and returns one.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

define i64 @clean_and(i64 %x, i64 %y, i64 %z) {
entry:
  %t = trunc i64 %z to i1
  br i1 %t, label %a, label %b
a:
  %c1 = icmp ne i64 %x, 0
  br label %j
b:
  br label %j
j:
  %p = phi i1 [ %c1, %a ], [ true, %b ]
  %c2 = icmp ult i64 %y, 63
  %s = select i1 %p, i1 %c2, i1 false
  br i1 %s, label %yes, label %no
yes:
  ret i64 1
no:
  ret i64 2
}

define i64 @clean_or(i64 %x, i64 %y, i64 %z) {
entry:
  %t = trunc i64 %z to i1
  br i1 %t, label %a, label %b
a:
  %c1 = icmp ne i64 %x, 0
  br label %j
b:
  br label %j
j:
  %p = phi i1 [ %c1, %a ], [ false, %b ]
  %c2 = icmp ugt i64 %y, 40
  %s = select i1 %p, i1 true, i1 %c2
  br i1 %s, label %yes, label %no
yes:
  ret i64 1
no:
  ret i64 2
}

define i64 @clean_and_small(i64 %x, i64 %y, i64 %z) {
entry:
  %t = trunc i64 %z to i1
  br i1 %t, label %a, label %b
a:
  %c1 = icmp ne i64 %x, 0
  br label %j
b:
  br label %j
j:
  %p = phi i1 [ %c1, %a ], [ true, %b ]
  %c2 = icmp slt i64 %y, 7
  %s = and i1 %p, %c2
  br i1 %s, label %yes, label %no
yes:
  ret i64 1
no:
  ret i64 2
}

define i64 @clean_not(i64 %x, i64 %y, i64 %z) {
entry:
  %t = trunc i64 %z to i1
  br i1 %t, label %a, label %b
a:
  %c1 = icmp ne i64 %x, 0
  br label %j
b:
  br label %j
j:
  %p = phi i1 [ %c1, %a ], [ true, %b ]
  %n = xor i1 %p, true
  %c2 = icmp eq i64 %y, 63
  %s = and i1 %n, %c2
  br i1 %s, label %yes, label %no
yes:
  ret i64 1
no:
  ret i64 2
}

define i64 @clean_three(i64 %x, i64 %y, i64 %z) {
entry:
  %t = trunc i64 %z to i1
  br i1 %t, label %a, label %b
a:
  %c1 = icmp ne i64 %x, 0
  br label %j
b:
  br label %j
j:
  %p = phi i1 [ %c1, %a ], [ true, %b ]
  %c2 = icmp ult i64 %y, 100
  %c3 = icmp sgt i64 %x, -5
  %s1 = and i1 %p, %c2
  %s = and i1 %s1, %c3
  br i1 %s, label %yes, label %no
yes:
  ret i64 1
no:
  ret i64 2
}

define i64 @clean_mixed(i64 %x, i64 %y, i64 %z) {
entry:
  %t = trunc i64 %z to i1
  br i1 %t, label %a, label %b
a:
  %c1 = icmp ne i64 %x, 0
  br label %j
b:
  br label %j
j:
  %p = phi i1 [ %c1, %a ], [ false, %b ]
  %c2 = icmp ult i64 %y, 100
  %c3 = icmp sgt i64 %x, -5
  %s1 = or i1 %p, %c2
  %s = and i1 %s1, %c3
  br i1 %s, label %yes, label %no
yes:
  ret i64 1
no:
  ret i64 2
}

define i64 @clean_select(i64 %x, i64 %y, i64 %z) {
entry:
  %t = trunc i64 %z to i1
  br i1 %t, label %a, label %b
a:
  %c1 = icmp ne i64 %x, 0
  br label %j
b:
  br label %j
j:
  %p = phi i1 [ %c1, %a ], [ true, %b ]
  %c2 = icmp sle i64 %y, 33
  %s = and i1 %p, %c2
  %r = select i1 %s, i64 %x, i64 %y
  ret i64 %r
}

define i64 @clean_float(i64 %x, i64 %y, i64 %z) {
entry:
  %t = trunc i64 %z to i1
  br i1 %t, label %a, label %b
a:
  %c1 = icmp ne i64 %x, 0
  br label %j
b:
  br label %j
j:
  %p = phi i1 [ %c1, %a ], [ true, %b ]
  %f = sitofp i64 %y to double
  %c2 = fcmp olt double %f, 1.5e1
  %s = and i1 %p, %c2
  br i1 %s, label %yes, label %no
yes:
  ret i64 1
no:
  ret i64 2
}

define i64 @dirty_trunc(i64 %x, i64 %y, i64 %z) {
entry:
  %t = trunc i64 %z to i1
  %c2 = icmp slt i64 %x, %y
  %s = and i1 %t, %c2
  br i1 %s, label %yes, label %no
yes:
  ret i64 1
no:
  ret i64 2
}

define i64 @dirty_trunc_or(i64 %x, i64 %y, i64 %z) {
entry:
  %t = trunc i64 %z to i1
  %c2 = icmp uge i64 %x, 1000
  %s = or i1 %c2, %t
  br i1 %s, label %yes, label %no
yes:
  ret i64 1
no:
  ret i64 2
}

define i64 @dirty_phi(i64 %x, i64 %y, i64 %z) {
entry:
  %t = icmp sgt i64 %z, 3
  br i1 %t, label %a, label %b
a:
  %ta = trunc i64 %x to i1
  br label %j
b:
  %tb = trunc i64 %y to i1
  br label %j
j:
  %p = phi i1 [ %ta, %a ], [ %tb, %b ]
  %c2 = icmp ult i64 %z, 63
  %s = and i1 %p, %c2
  br i1 %s, label %yes, label %no
yes:
  ret i64 1
no:
  ret i64 2
}

define i64 @other_block(i64 %x, i64 %y, i64 %z) {
entry:
  %c1 = icmp sgt i64 %x, %y
  %t = trunc i64 %z to i1
  br i1 %t, label %a, label %b
a:
  %c2 = icmp eq i64 %y, 5
  %s = and i1 %c1, %c2
  br i1 %s, label %yes, label %b
b:
  %u = zext i1 %c1 to i64
  ret i64 %u
yes:
  ret i64 7
}

define i64 @scan_loop(i64 %x, i64 %y, i64 %z) {
entry:
  br label %loop
loop:
  %n = phi i64 [ 0, %entry ], [ %n1, %latch ]
  %w = phi i64 [ %x, %entry ], [ %w3, %latch ]
  %bit = and i64 %w, 1
  %set = icmp ne i64 %bit, 0
  br i1 %set, label %clear, label %keep
clear:
  %w1 = and i64 %w, %y
  %live = icmp ne i64 %w1, 0
  br label %latch
keep:
  br label %latch
latch:
  %w2 = phi i64 [ %w1, %clear ], [ %w, %keep ]
  %more = phi i1 [ %live, %clear ], [ true, %keep ]
  %n1 = add nuw nsw i64 %n, 1
  %small = icmp samesign ult i64 %n, 63
  %go = select i1 %more, i1 %small, i1 false
  %w3 = lshr i64 %w2, 1
  br i1 %go, label %loop, label %exit
exit:
  %r = add i64 %n1, %w2
  ret i64 %r
}

define i64 @shared_leaf(i64 %x, i64 %y, i64 %z) {
entry:
  %start = and i64 %y, 63
  br label %loop
loop:
  %n = phi i64 [ %start, %entry ], [ %n1, %loop ]
  %acc = phi i64 [ 0, %entry ], [ %acc1, %loop ]
  %acc1 = add i64 %acc, %x
  %n1 = sub i64 %n, 1
  %more = icmp ugt i64 %n, 1
  %small = icmp slt i64 %acc1, 1000
  %go = select i1 %more, i1 %small, i1 false
  br i1 %go, label %loop, label %exit
exit:
  %r = select i1 %more, i64 %acc1, i64 %z
  ret i64 %r
}
