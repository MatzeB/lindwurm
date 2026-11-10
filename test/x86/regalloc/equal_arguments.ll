; %a and %b start alike and are passed on alike around the loop, as are %a2
; and %b2: each pair is one value at every read, which no pass before
; register allocation finds out. test/unit/test_regalloc_check.py reads the
; value flow check's view of them.
declare i64 @next(i64)

define i64 @equal(i64 %x, i64 %n) {
entry:
  br label %head

head:
  %a = phi i64 [ %x, %entry ], [ %a2, %latch ]
  %b = phi i64 [ %x, %entry ], [ %b2, %latch ]
  %i = phi i64 [ 0, %entry ], [ %i2, %latch ]
  %odd = and i64 %i, 1
  %even = icmp eq i64 %odd, 0
  br i1 %even, label %then, label %latch

then:
  %t = call i64 @next(i64 %i)
  br label %latch

latch:
  %a2 = phi i64 [ %t, %then ], [ %a, %head ]
  %b2 = phi i64 [ %t, %then ], [ %b, %head ]
  %i2 = add i64 %i, 1
  %more = icmp ult i64 %i2, %n
  br i1 %more, label %head, label %exit

exit:
  %d = sub i64 %a2, %b2
  %e = sub i64 %a2, %i2
  %r = xor i64 %d, %e
  ret i64 %r
}
