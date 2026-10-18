; An exit-value rewrite must leave a recurrence alone if its phi or update
; is still used inside the loop. The independent countdown controls its exit.

target triple = "x86_64-unknown-linux-gnu"
@buffer = global [8 x i64] zeroinitializer, align 8

define i64 @live_phi(ptr %p, i64 %start, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ %start, %entry ], [ %i.next, %loop ]
  %j = phi i64 [ 0, %entry ], [ %j.next, %loop ]
  %a = getelementptr i64, ptr %p, i64 %i
  store i64 %i, ptr %a
  %i.next = add i64 %i, 1
  %j.next = add i64 %j, 1
  %stop = icmp eq i64 %j.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %i.next
}

define i64 @live_update(ptr %p, i64 %start, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ %start, %entry ], [ %i.next, %loop ]
  %j = phi i64 [ 0, %entry ], [ %j.next, %loop ]
  %a = getelementptr i64, ptr %p, i64 %j
  %i.next = add i64 %i, 1
  store i64 %i.next, ptr %a
  %j.next = add i64 %j, 1
  %stop = icmp eq i64 %j.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %i
}

define i32 @main() {
entry:
  %after = call i64 @live_phi(ptr @buffer, i64 3, i64 4)
  %p3 = getelementptr i64, ptr @buffer, i64 3
  %first = load i64, ptr %p3
  %p6 = getelementptr i64, ptr @buffer, i64 6
  %last = load i64, ptr %p6
  %c0 = icmp eq i64 %after, 7
  %c1 = icmp eq i64 %first, 3
  %c2 = icmp eq i64 %last, 6
  %before = call i64 @live_update(ptr @buffer, i64 3, i64 4)
  %written = load i64, ptr %p3
  %c3 = icmp eq i64 %before, 6
  %c4 = icmp eq i64 %written, 7
  %a0 = and i1 %c0, %c1
  %a1 = and i1 %a0, %c2
  %a2 = and i1 %a1, %c3
  %a3 = and i1 %a2, %c4
  %status = select i1 %a3, i32 0, i32 1
  ret i32 %status
}
