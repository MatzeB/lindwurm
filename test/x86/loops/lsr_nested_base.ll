; Strength reduction of an inner loop whose address is a row pointer loaded
; in the third of three enclosing loops plus an offset that recurs in all
; three: {row + 8 * (i + j + k),+,8}. Collecting the parts of that start
; stops at its third recurrence, and the row used to go missing there, so
; both rows read and written became one address without either. Reduced
; from McCat/05-eks' Jacobi. lsr_nested_base_check.ll runs it.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; For i, j, k below n, and l below 4:
;   rows[k][i + j + k + l] += rows[k + 1][i + j + k + l]
define void @nest(ptr %rows, i64 %n) {
entry:
  br label %i.loop

i.loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %i.latch ]
  br label %j.loop

j.loop:
  %j = phi i64 [ 0, %i.loop ], [ %j.next, %j.latch ]
  %ij = add i64 %i, %j
  br label %k.loop

k.loop:
  %k = phi i64 [ 0, %j.loop ], [ %k.next, %k.latch ]
  %row.p = getelementptr inbounds ptr, ptr %rows, i64 %k
  %row = load ptr, ptr %row.p, align 8
  %k1 = add i64 %k, 1
  %other.p = getelementptr inbounds ptr, ptr %rows, i64 %k1
  %other = load ptr, ptr %other.p, align 8
  %ijk = add i64 %ij, %k
  br label %l.loop

l.loop:
  %l = phi i64 [ 0, %k.loop ], [ %l.next, %l.loop ]
  %x = add i64 %ijk, %l
  %a.p = getelementptr inbounds double, ptr %row, i64 %x
  %b.p = getelementptr inbounds double, ptr %other, i64 %x
  %a = load double, ptr %a.p, align 8
  %b = load double, ptr %b.p, align 8
  %s = fadd double %a, %b
  store double %s, ptr %a.p, align 8
  %l.next = add nuw nsw i64 %l, 1
  %l.done = icmp eq i64 %l.next, 4
  br i1 %l.done, label %k.latch, label %l.loop

k.latch:
  %k.next = add nuw nsw i64 %k, 1
  %k.done = icmp eq i64 %k.next, %n
  br i1 %k.done, label %j.latch, label %k.loop

j.latch:
  %j.next = add nuw nsw i64 %j, 1
  %j.done = icmp eq i64 %j.next, %n
  br i1 %j.done, label %i.latch, label %j.loop

i.latch:
  %i.next = add nuw nsw i64 %i, 1
  %i.done = icmp eq i64 %i.next, %n
  br i1 %i.done, label %exit, label %i.loop

exit:
  ret void
}
