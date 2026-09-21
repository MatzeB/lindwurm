@table = dso_local global [16 x i32] zeroinitializer

; %x is computed in the entry block but wanted on one side only.
define i32 @sink(i32 %a, i32 %b) {
entry:
  %x = mul i32 %a, 3
  %c = icmp eq i32 %b, 0
  br i1 %c, label %then, label %else
then:
  ret i32 %x
else:
  ret i32 %b
}

; Both sides compute %a + %b. Hoisted they meet in the entry block, where they
; are one; that one has to stay there, above both of its uses.
define i32 @common(i32 %a, i32 %b, i1 %c) {
entry:
  br i1 %c, label %then, label %else
then:
  %s1 = add i32 %a, %b
  %t = xor i32 %s1, 5
  br label %join
else:
  %s2 = add i32 %a, %b
  %e = xor i32 %s2, 9
  br label %join
join:
  %r = phi i32 [ %t, %then ], [ %e, %else ]
  ret i32 %r
}

; The address of @table is made in the entry block and used in the loop. It
; belongs in front of the loop: not in it, and not on the path around it.
define i32 @loop(i32 %n) {
entry:
  %empty = icmp sle i32 %n, 0
  br i1 %empty, label %exit, label %preheader
preheader:
  br label %body
body:
  %i = phi i32 [ 0, %preheader ], [ %next, %body ]
  %sum = phi i32 [ 0, %preheader ], [ %sum.next, %body ]
  %masked = and i32 %i, 15
  %index = zext i32 %masked to i64
  %slot = getelementptr [16 x i32], ptr @table, i64 0, i64 %index
  %value = load i32, ptr %slot
  %sum.next = add i32 %sum, %value
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, %n
  br i1 %done, label %exit, label %body
exit:
  %result = phi i32 [ 0, %entry ], [ %sum.next, %body ]
  ret i32 %result
}

; A remainder is a division, which may trap, so it must not run where it did not before. It orders
; against the state like a load, which keeps it and what it feeds in place.
define i32 @guarded(i32 %a, i32 %b) {
entry:
  %zero = icmp eq i32 %b, 0
  br i1 %zero, label %skip, label %divide
divide:
  %q = srem i32 %a, %b
  ret i32 %q
skip:
  ret i32 0
}
