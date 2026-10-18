; The branch consumes poison from twice. Only strict descendants may reuse it.
define i8 @guarded(i8 %n, i1 %enter) {
entry:
  br i1 %enter, label %guard, label %bypass
guard:
  %twice = mul nsw i8 %n, 2
  %empty = icmp eq i8 %twice, 0
  br i1 %empty, label %skip, label %preheader
preheader:
  br label %loop
loop:
  %i = phi i8 [0, %preheader], [%next, %loop]
  %answer = add i8 %twice, %i
  %next = add i8 %i, 1
  %stop = icmp eq i8 %next, 2
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %answer
skip:
  ret i8 0
bypass:
  ret i8 0
}

; Freezing the comparison hides operand poison from the consuming branch.
define i8 @frozen_guard(i8 %n, i1 %enter) {
entry:
  %twice = mul nsw i8 %n, 2
  %empty = icmp eq i8 %twice, 0
  %safe = freeze i1 %empty
  br i1 %safe, label %skip, label %preheader
preheader:
  br label %loop
loop:
  %i = phi i8 [0, %preheader], [%next, %loop]
  %plain = mul i8 %n, 2
  %answer = add i8 %plain, %i
  %next = add i8 %i, 1
  %stop = icmp eq i8 %next, 2
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %answer
skip:
  ret i8 0
}

; Computing a comparison is insufficient when the branch uses another value.
define i8 @unconsumed(i8 %n, i1 %enter) {
entry:
  %twice = mul nsw i8 %n, 2
  %empty = icmp eq i8 %twice, 0
  br i1 %enter, label %preheader, label %skip
preheader:
  br label %loop
loop:
  %i = phi i8 [0, %preheader], [%next, %loop]
  %plain = mul i8 %n, 2
  %answer = add i8 %plain, %i
  %next = add i8 %i, 1
  %stop = icmp eq i8 %next, 2
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %answer
skip:
  ret i8 0
}

; The guard directly enters the loop but has a second successor. Without a
; dedicated preheader, loop expansion stays after the branch; guard expansion
; itself must still decline reuse.
define i8 @same_block(i8 %n, i1 %enter) {
entry:
  %twice = mul nsw i8 %n, 2
  %empty = icmp eq i8 %twice, 0
  br i1 %empty, label %skip, label %loop
loop:
  %i = phi i8 [0, %entry], [%next, %loop]
  %answer = add i8 %twice, %i
  %next = add i8 %i, 1
  %stop = icmp eq i8 %next, 2
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %answer
skip:
  ret i8 0
}

; One entering path bypasses the consuming branch.
define i8 @bypass_guard(i8 %n, i1 %enter) {
entry:
  %twice = mul nsw i8 %n, 2
  br i1 %enter, label %guard, label %preheader
guard:
  %empty = icmp eq i8 %twice, 0
  br i1 %empty, label %skip, label %preheader
preheader:
  br label %loop
loop:
  %i = phi i8 [0, %preheader], [%next, %loop]
  %plain = mul i8 %n, 2
  %answer = add i8 %plain, %i
  %next = add i8 %i, 1
  %stop = icmp eq i8 %next, 2
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %answer
skip:
  ret i8 0
}

; A nested invariant can contain an enclosing recurrence. Its phase matters.
define i8 @nested(i8 %n, i1 %enter) {
entry:
  br label %outer
outer:
  %twice = phi i8 [0, %entry], [%outer.next, %latch]
  %empty = icmp eq i8 %twice, 3
  br i1 %empty, label %exit, label %preheader
preheader:
  br label %loop
loop:
  %i = phi i8 [0, %preheader], [%next, %loop]
  %answer = add i8 %twice, %i
  %next = add i8 %i, 1
  %stop = icmp eq i8 %next, 2
  br i1 %stop, label %latch, label %loop
latch:
  %outer.next = add nsw i8 %twice, 1
  br label %outer
exit:
  ret i8 %twice
}
