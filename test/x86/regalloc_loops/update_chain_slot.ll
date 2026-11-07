; A loop that fills a row through a chain of conditional appends, in the
; shape of HPCCG's generate_matrix: each set bit stores an entry, advances
; the two output pointers and counts. The loop calls out and carries more
; values than there are callee-saved registers; the header reads the others
; first, so it keeps the pointers and the count in their slots. Every join
; of the chain takes the old values from their slots on one edge and new
; ones on the other. Keeping the slots there would store at every append to
; save the stores on the back edge, so the joins keep the values in
; registers only.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @row_start(i32)
declare void @row_done(ptr, i32)

define i32 @fill(ptr %vals, ptr %cols, i32 %rows) {
entry:
  br label %head

head:
  %row = phi i32 [ 0, %entry ], [ %row.next, %latch ]
  %v0 = phi ptr [ %vals, %entry ], [ %v6, %latch ]
  %c0 = phi ptr [ %cols, %entry ], [ %c6, %latch ]
  %n0 = phi i32 [ 0, %entry ], [ %n6, %latch ]
  %k1 = phi i32 [ 1, %entry ], [ %k1.next, %latch ]
  %k2 = phi i32 [ 2, %entry ], [ %k2.next, %latch ]
  %k3 = phi i32 [ 3, %entry ], [ %k3.next, %latch ]
  %k4 = phi i32 [ 4, %entry ], [ %k4.next, %latch ]
  %k5 = phi i32 [ 5, %entry ], [ %k5.next, %latch ]
  %k6 = phi i32 [ 6, %entry ], [ %k6.next, %latch ]
  call void @row_start(i32 %row)
  %m1 = mul i32 %k1, 3
  %h1 = xor i32 %row, %m1
  %m2 = mul i32 %k2, 5
  %h2 = xor i32 %h1, %m2
  %m3 = mul i32 %k3, 7
  %h3 = xor i32 %h2, %m3
  %m4 = mul i32 %k4, 9
  %h4 = xor i32 %h3, %m4
  %m5 = mul i32 %k5, 11
  %h5 = xor i32 %h4, %m5
  %m6 = mul i32 %k6, 13
  %h6 = xor i32 %h5, %m6
  %k1.next = add i32 %k1, %h6
  %k2.next = add i32 %k2, %h6
  %k3.next = add i32 %k3, %h6
  %k4.next = add i32 %k4, %h6
  %k5.next = add i32 %k5, %h6
  %k6.next = add i32 %k6, %h6
  %h = and i32 %h6, 1023
  br label %t1

t1:
  %x1 = add i32 %row, 7
  %b1 = lshr i32 %h, 1
  %y1 = and i32 %b1, 1
  %in1 = icmp ne i32 %y1, 0
  br i1 %in1, label %a1, label %j1

a1:
  store double -1.0, ptr %v0, align 8
  store i32 %x1, ptr %c0, align 4
  %v1.a = getelementptr inbounds i8, ptr %v0, i64 8
  %c1.a = getelementptr inbounds i8, ptr %c0, i64 4
  %n1.a = add i32 %n0, 1
  br label %j1

j1:
  %v1 = phi ptr [ %v0, %t1 ], [ %v1.a, %a1 ]
  %c1 = phi ptr [ %c0, %t1 ], [ %c1.a, %a1 ]
  %n1 = phi i32 [ %n0, %t1 ], [ %n1.a, %a1 ]
  %x2 = add i32 %row, 14
  %b2 = lshr i32 %h, 2
  %y2 = and i32 %b2, 1
  %in2 = icmp ne i32 %y2, 0
  br i1 %in2, label %a2, label %j2

a2:
  store double -1.0, ptr %v1, align 8
  store i32 %x2, ptr %c1, align 4
  %v2.a = getelementptr inbounds i8, ptr %v1, i64 8
  %c2.a = getelementptr inbounds i8, ptr %c1, i64 4
  %n2.a = add i32 %n1, 1
  br label %j2

j2:
  %v2 = phi ptr [ %v1, %j1 ], [ %v2.a, %a2 ]
  %c2 = phi ptr [ %c1, %j1 ], [ %c2.a, %a2 ]
  %n2 = phi i32 [ %n1, %j1 ], [ %n2.a, %a2 ]
  %x3 = add i32 %row, 21
  %b3 = lshr i32 %h, 3
  %y3 = and i32 %b3, 1
  %in3 = icmp ne i32 %y3, 0
  br i1 %in3, label %a3, label %j3

a3:
  store double -1.0, ptr %v2, align 8
  store i32 %x3, ptr %c2, align 4
  %v3.a = getelementptr inbounds i8, ptr %v2, i64 8
  %c3.a = getelementptr inbounds i8, ptr %c2, i64 4
  %n3.a = add i32 %n2, 1
  br label %j3

j3:
  %v3 = phi ptr [ %v2, %j2 ], [ %v3.a, %a3 ]
  %c3 = phi ptr [ %c2, %j2 ], [ %c3.a, %a3 ]
  %n3 = phi i32 [ %n2, %j2 ], [ %n3.a, %a3 ]
  %x4 = add i32 %row, 28
  %b4 = lshr i32 %h, 4
  %y4 = and i32 %b4, 1
  %in4 = icmp ne i32 %y4, 0
  br i1 %in4, label %a4, label %j4

a4:
  store double -1.0, ptr %v3, align 8
  store i32 %x4, ptr %c3, align 4
  %v4.a = getelementptr inbounds i8, ptr %v3, i64 8
  %c4.a = getelementptr inbounds i8, ptr %c3, i64 4
  %n4.a = add i32 %n3, 1
  br label %j4

j4:
  %v4 = phi ptr [ %v3, %j3 ], [ %v4.a, %a4 ]
  %c4 = phi ptr [ %c3, %j3 ], [ %c4.a, %a4 ]
  %n4 = phi i32 [ %n3, %j3 ], [ %n4.a, %a4 ]
  %x5 = add i32 %row, 35
  %b5 = lshr i32 %h, 5
  %y5 = and i32 %b5, 1
  %in5 = icmp ne i32 %y5, 0
  br i1 %in5, label %a5, label %j5

a5:
  store double -1.0, ptr %v4, align 8
  store i32 %x5, ptr %c4, align 4
  %v5.a = getelementptr inbounds i8, ptr %v4, i64 8
  %c5.a = getelementptr inbounds i8, ptr %c4, i64 4
  %n5.a = add i32 %n4, 1
  br label %j5

j5:
  %v5 = phi ptr [ %v4, %j4 ], [ %v5.a, %a5 ]
  %c5 = phi ptr [ %c4, %j4 ], [ %c5.a, %a5 ]
  %n5 = phi i32 [ %n4, %j4 ], [ %n5.a, %a5 ]
  %x6 = add i32 %row, 42
  %b6 = lshr i32 %h, 6
  %y6 = and i32 %b6, 1
  %in6 = icmp ne i32 %y6, 0
  br i1 %in6, label %a6, label %latch

a6:
  store double -1.0, ptr %v5, align 8
  store i32 %x6, ptr %c5, align 4
  %v6.a = getelementptr inbounds i8, ptr %v5, i64 8
  %c6.a = getelementptr inbounds i8, ptr %c5, i64 4
  %n6.a = add i32 %n5, 1
  br label %latch

latch:
  %v6 = phi ptr [ %v5, %j5 ], [ %v6.a, %a6 ]
  %c6 = phi ptr [ %c5, %j5 ], [ %c6.a, %a6 ]
  %n6 = phi i32 [ %n5, %j5 ], [ %n6.a, %a6 ]
  call void @row_done(ptr %v6, i32 %n6)
  %row.next = add i32 %row, 1
  %more = icmp slt i32 %row.next, %rows
  br i1 %more, label %head, label %exit

exit:
  %r1 = add i32 %n6, %k1.next
  %r2 = add i32 %r1, %k6.next
  ret i32 %r2
}
