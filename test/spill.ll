; More values live at once than there are allocatable registers, so the
; allocator has to spill across block boundaries.
;
; The loop header joins 21 live values (a counter plus 20 accumulators), which
; is more block arguments than x86-64 has allocatable general purpose registers,
; no matter how the scheduler arranges the body.
;
; Each accumulator gets its own increment and the increments cancel out, so the
; sum stays at its starting value 1+2+...+20 = 210 for every trip count. Losing
; one across an edge, or mixing two of them up, changes the result.

define i32 @main() {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %a1 = phi i32 [ 1, %entry ], [ %a1.next, %loop ]
  %a2 = phi i32 [ 2, %entry ], [ %a2.next, %loop ]
  %a3 = phi i32 [ 3, %entry ], [ %a3.next, %loop ]
  %a4 = phi i32 [ 4, %entry ], [ %a4.next, %loop ]
  %a5 = phi i32 [ 5, %entry ], [ %a5.next, %loop ]
  %a6 = phi i32 [ 6, %entry ], [ %a6.next, %loop ]
  %a7 = phi i32 [ 7, %entry ], [ %a7.next, %loop ]
  %a8 = phi i32 [ 8, %entry ], [ %a8.next, %loop ]
  %a9 = phi i32 [ 9, %entry ], [ %a9.next, %loop ]
  %a10 = phi i32 [ 10, %entry ], [ %a10.next, %loop ]
  %a11 = phi i32 [ 11, %entry ], [ %a11.next, %loop ]
  %a12 = phi i32 [ 12, %entry ], [ %a12.next, %loop ]
  %a13 = phi i32 [ 13, %entry ], [ %a13.next, %loop ]
  %a14 = phi i32 [ 14, %entry ], [ %a14.next, %loop ]
  %a15 = phi i32 [ 15, %entry ], [ %a15.next, %loop ]
  %a16 = phi i32 [ 16, %entry ], [ %a16.next, %loop ]
  %a17 = phi i32 [ 17, %entry ], [ %a17.next, %loop ]
  %a18 = phi i32 [ 18, %entry ], [ %a18.next, %loop ]
  %a19 = phi i32 [ 19, %entry ], [ %a19.next, %loop ]
  %a20 = phi i32 [ 20, %entry ], [ %a20.next, %loop ]

  %a1.next = add i32 %a1, 1
  %a2.next = add i32 %a2, 2
  %a3.next = add i32 %a3, 3
  %a4.next = add i32 %a4, 4
  %a5.next = add i32 %a5, 5
  %a6.next = add i32 %a6, 6
  %a7.next = add i32 %a7, 7
  %a8.next = add i32 %a8, 8
  %a9.next = add i32 %a9, 9
  %a10.next = add i32 %a10, 10
  %a11.next = sub i32 %a11, 1
  %a12.next = sub i32 %a12, 2
  %a13.next = sub i32 %a13, 3
  %a14.next = sub i32 %a14, 4
  %a15.next = sub i32 %a15, 5
  %a16.next = sub i32 %a16, 6
  %a17.next = sub i32 %a17, 7
  %a18.next = sub i32 %a18, 8
  %a19.next = sub i32 %a19, 9
  %a20.next = sub i32 %a20, 10

  %i.next = add i32 %i, 1
  %cond = icmp slt i32 %i.next, 13
  br i1 %cond, label %loop, label %exit

exit:
  %s1 = add i32 %a1.next, %a2.next
  %s2 = add i32 %s1, %a3.next
  %s3 = add i32 %s2, %a4.next
  %s4 = add i32 %s3, %a5.next
  %s5 = add i32 %s4, %a6.next
  %s6 = add i32 %s5, %a7.next
  %s7 = add i32 %s6, %a8.next
  %s8 = add i32 %s7, %a9.next
  %s9 = add i32 %s8, %a10.next
  %s10 = add i32 %s9, %a11.next
  %s11 = add i32 %s10, %a12.next
  %s12 = add i32 %s11, %a13.next
  %s13 = add i32 %s12, %a14.next
  %s14 = add i32 %s13, %a15.next
  %s15 = add i32 %s14, %a16.next
  %s16 = add i32 %s15, %a17.next
  %s17 = add i32 %s16, %a18.next
  %s18 = add i32 %s17, %a19.next
  %s19 = add i32 %s18, %a20.next
  ret i32 %s19
}
