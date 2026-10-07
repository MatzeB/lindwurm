; Comparison results read wider than a byte go into a register zeroed in
; front of the comparison (x86/setcc.py), and a narrow load that its users
; sign-extend loads sign-extended.

define i64 @shifted(i64 %x, i64 %y) {
  %c = icmp eq i64 %x, %y
  %z = zext i1 %c to i64
  %s = shl i64 %z, 6
  ret i64 %s
}
define i32 @negated(i32 %x) {
  %c = icmp ne i32 %x, 0
  %z = zext i1 %c to i32
  %n = sub i32 0, %z
  ret i32 %n
}
define i32 @two(i32 %a, i32 %b, i32 %c) {
  %p = icmp slt i32 %a, %b
  %q = icmp sgt i32 %b, %c
  %zp = zext i1 %p to i32
  %zq = zext i1 %q to i32
  %r = add i32 %zp, %zq
  ret i32 %r
}
define i32 @in_loop(ptr %p, i32 %n) {
entry:
  br label %l
l:
  %i = phi i32 [ 0, %entry ], [ %i1, %l ]
  %s = phi i32 [ 0, %entry ], [ %s1, %l ]
  %a = getelementptr i32, ptr %p, i32 %i
  %v = load i32, ptr %a
  %c = icmp sgt i32 %v, 5
  %z = zext i1 %c to i32
  %s1 = add i32 %s, %z
  %i1 = add i32 %i, 1
  %d = icmp eq i32 %i1, %n
  br i1 %d, label %e, label %l
e:
  ret i32 %s1
}
; %limit is compared sign-extended in the loop and stored as it is: it
; loads sign-extended once rather than being extended each iteration.
define i32 @count_below_wide(ptr %p, ptr %q, i32 %n) {
entry:
  %limit = load i16, ptr %q
  %wide = sext i16 %limit to i32
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %c = phi i32 [ 0, %entry ], [ %c.next, %loop ]
  %a = getelementptr i32, ptr %p, i32 %i
  %v = load i32, ptr %a
  %less = icmp slt i32 %v, %wide
  %z = zext i1 %less to i32
  %c.next = add i32 %c, %z
  %i.next = add i32 %i, 1
  %more = icmp ult i32 %i.next, %n
  br i1 %more, label %loop, label %done
done:
  store i16 %limit, ptr %p
  ret i32 %c.next
}
