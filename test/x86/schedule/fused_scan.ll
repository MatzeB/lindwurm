target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

; huffbench's decoder: scan a sorted table for the first entry not below the
; code. The compare reads the old index in its address before the increment;
; rebased onto the incremented index, with the displacement 8 lower, it goes
; after the increment and next to its branch, so the two fuse.
define i64 @scan_table(ptr %table, i64 %code, i64 %start) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ %start, %entry ], [ %next, %loop ]
  %entry.p = getelementptr inbounds nuw i64, ptr %table, i64 %i
  %v = load i64, ptr %entry.p, align 8
  %below = icmp ult i64 %v, %code
  %next = add i64 %i, 1
  br i1 %below, label %loop, label %exit
exit:
  %equal = icmp eq i64 %v, %code
  %result = select i1 %equal, i64 %i, i64 -1
  ret i64 %result
}

; The same scan over a table on the stack: the compare's address is relative
; to the stack object, and its offset may go below the object's start.
define i64 @scan_stack(i64 %code, i64 %start) #0 {
entry:
  %table = alloca [16 x i64], align 16
  br label %fill
fill:
  %k = phi i64 [ 0, %entry ], [ %k.next, %fill ]
  %slot = getelementptr inbounds nuw i64, ptr %table, i64 %k
  %square = mul i64 %k, %k
  store i64 %square, ptr %slot, align 8
  %k.next = add nuw nsw i64 %k, 1
  %filled = icmp eq i64 %k.next, 16
  br i1 %filled, label %loop, label %fill
loop:
  %i = phi i64 [ %start, %fill ], [ %next, %loop ]
  %entry.p = getelementptr inbounds nuw i64, ptr %table, i64 %i
  %v = load i64, ptr %entry.p, align 8
  %below = icmp ult i64 %v, %code
  %next = add i64 %i, 1
  br i1 %below, label %loop, label %exit
exit:
  %equal = icmp eq i64 %v, %code
  %result = select i1 %equal, i64 %i, i64 -1
  ret i64 %result
}

; Without macro fusion in the tuning nothing is rebased: the compare stays
; in front of the increment, which reads the old index after it.
define i64 @scan_no_fusion(ptr %table, i64 %code, i64 %start) #1 {
entry:
  br label %loop
loop:
  %i = phi i64 [ %start, %entry ], [ %next, %loop ]
  %entry.p = getelementptr inbounds nuw i64, ptr %table, i64 %i
  %v = load i64, ptr %entry.p, align 8
  %below = icmp ult i64 %v, %code
  %next = add i64 %i, 1
  br i1 %below, label %loop, label %exit
exit:
  %equal = icmp eq i64 %v, %code
  %result = select i1 %equal, i64 %i, i64 -1
  ret i64 %result
}

attributes #0 = { nounwind "target-cpu"="x86-64" "target-features"="+macrofusion" }
attributes #1 = { nounwind "target-cpu"="x86-64" "target-features"="-macrofusion" }
