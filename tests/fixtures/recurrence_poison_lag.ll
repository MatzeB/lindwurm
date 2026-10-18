; On iteration one, t reads q's defined initial zero even when x is poison.
; s has the same modular formula, but keeps propagating poison forever.
define i64 @poison_lag(i64 %x) {
entry:
  br label %loop
loop:
  %s = phi i64 [%x, %entry], [%s.next, %loop]
  %q = phi i64 [0, %entry], [%q.next, %loop]
  %t = phi i64 [%x, %entry], [%t.next, %loop]
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %s.next = sub i64 %s, %x
  %q.next = sub i64 %q, %x
  %t.next = add i64 %q, 0
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, 2
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %t
}

define i64 @nested_poison_lag(i64 %x, i1 %again) {
entry:
  br label %outer
outer:
  %outer.q = phi i64 [0, %entry], [%outer.next, %latch]
  %initial = add i64 %outer.q, %x
  br label %inner
inner:
  %current = phi i64 [%outer.q, %outer], [%current.next, %inner]
  %late = phi i64 [%initial, %outer], [%current, %inner]
  %i = phi i8 [0, %outer], [%i.next, %inner]
  %current.next = sub i64 %current, %x
  %i.next = add i8 %i, 1
  %done = icmp eq i8 %i.next, 2
  br i1 %done, label %latch, label %inner
latch:
  %outer.next = sub i64 %outer.q, %x
  br i1 %again, label %outer, label %exit
exit:
  ret i64 %late
}
