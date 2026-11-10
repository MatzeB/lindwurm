; Block arguments that hold what another value holds.
;
; equal: %a and %b start alike and are passed on alike around the loop, as
; are %a2 and %b2: each pair is one value at every read.
; test/unit/test_regalloc_check.py reads the value flow check's view of
; them.
;
; after_cse: %p joins two addresses computed apart, which placement's CSE
; makes one operation; from then on every edge passes %p the same value.
; test/x86/loops/merge_equal_arguments.mi replaces both kinds.
;
; kept_address: the same, but the address is also passed to a call, which
; needs it in a register.
declare i64 @next(i64)
declare void @effect()
declare void @take(ptr)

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

define void @after_cse(ptr %s, i1 %c, i32 %v) {
entry:
  br i1 %c, label %left, label %right

left:
  %pl = getelementptr i8, ptr %s, i64 64036
  call void @effect()
  br label %join

right:
  %pr = getelementptr i8, ptr %s, i64 64036
  br label %join

join:
  %p = phi ptr [ %pl, %left ], [ %pr, %right ]
  call void @effect()
  store i32 %v, ptr %p
  ret void
}

define void @kept_address(ptr %s, i1 %c, i32 %v) {
entry:
  br i1 %c, label %left, label %right

left:
  %pl = getelementptr i8, ptr %s, i64 64036
  call void @effect()
  br label %join

right:
  %pr = getelementptr i8, ptr %s, i64 64036
  br label %join

join:
  %p = phi ptr [ %pl, %left ], [ %pr, %right ]
  store i32 %v, ptr %p
  call void @take(ptr %p)
  ret void
}
