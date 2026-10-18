; Imported from Python llparse af583f58 test/x86/loops/lsr_tested_remainder.ll.
; Omit the target triple so execution uses the host target.
; Reuse the already tested remainder instead of rebuilding an i3 difference
; for the loop's countdown. The values are extended before subtraction.
@buffer = global [16 x i64] zeroinitializer, align 8

define i64 @f(ptr %p, i32 %start, i32 %end) {
entry:
  %start64 = sext i32 %start to i64
  %end64 = sext i32 %end to i64
  %distance = sub nsw i64 %end64, %start64
  %count = and i64 %distance, 7
  %empty = icmp eq i64 %count, 0
  br i1 %empty, label %exit, label %loop
loop:
  %i = phi i64 [ %start64, %entry ], [ %i.next, %loop ]
  %j = phi i64 [ 0, %entry ], [ %j.next, %loop ]
  %a = getelementptr i64, ptr %p, i64 %i
  store i64 %i, ptr %a
  %i.next = add i64 %i, 1
  %j.next = add i64 %j, 1
  %stop = icmp eq i64 %j.next, %count
  br i1 %stop, label %exit, label %loop
exit:
  %result = phi i64 [ %start64, %entry ], [ %i.next, %loop ]
  ret i64 %result
}

define i32 @main() {
entry:
  %empty = call i64 @f(ptr @buffer, i32 3, i32 11)
  %full = call i64 @f(ptr @buffer, i32 3, i32 8)
  %p7 = getelementptr i64, ptr @buffer, i64 7
  %last = load i64, ptr %p7
  %c0 = icmp eq i64 %empty, 3
  %c1 = icmp eq i64 %full, 8
  %c2 = icmp eq i64 %last, 7
  %a0 = and i1 %c0, %c1
  %a1 = and i1 %a0, %c2
  %status = select i1 %a1, i32 0, i32 1
  ret i32 %status
}

; A flagged value is reusable below its consuming branch, but not before
; that branch or on the bypass path, where its poison was never consumed.
define i64 @guarded(i64 %n, i1 %enter) {
entry:
  br i1 %enter, label %guard, label %bypass
guard:
  %twice = mul nuw i64 %n, 2
  %empty = icmp eq i64 %twice, 0
  br i1 %empty, label %yes, label %no
yes:
  ret i64 %twice
no:
  ret i64 %twice
bypass:
  ret i64 0
}
