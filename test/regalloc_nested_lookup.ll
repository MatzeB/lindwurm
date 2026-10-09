; Two nested loops over linked records, each with a rare error call that keeps
; the outer record live in the inner loop. The inner loop's arguments arrive
; in the registers of values that stay live: they must take other registers
; rather than rotate those values through a third register on every entry
; and back on every exit.
target triple = "x86_64-unknown-linux-gnu"

@msg1 = private constant [4 x i8] c"bad\00"
@msg2 = private constant [5 x i8] c"bad2\00"

declare ptr @err(ptr, ptr)

define ptr @nested_lookup(ptr %key, ptr %env) {
entry:
  %empty = icmp eq ptr %env, null
  br i1 %empty, label %none, label %outer

outer:
  %e = phi ptr [ %env, %entry ], [ %e.next, %next ]
  %tagp = getelementptr i8, ptr %e, i64 2
  %tag = load i16, ptr %tagp
  %ok = icmp eq i16 %tag, 1
  br i1 %ok, label %frame, label %bad

bad:
  %r = call ptr @err(ptr @msg1, ptr %e)
  br label %frame

frame:
  %fp = getelementptr i8, ptr %e, i64 8
  %f = load ptr, ptr %fp
  %vp = getelementptr i8, ptr %f, i64 8
  %v0 = load ptr, ptr %vp
  %novars = icmp eq ptr %v0, null
  br i1 %novars, label %next, label %inner

inner:
  %a = phi ptr [ %f, %frame ], [ %a.next, %cont ]
  %v = phi ptr [ %v0, %frame ], [ %v.next, %cont ]
  %ap = getelementptr i8, ptr %a, i64 16
  %a.next = load ptr, ptr %ap
  %vtagp = getelementptr i8, ptr %v, i64 2
  %vtag = load i16, ptr %vtagp
  %vok = icmp eq i16 %vtag, 1
  br i1 %vok, label %check, label %bad2

bad2:
  %r2 = call ptr @err(ptr @msg2, ptr %f)
  br label %check

check:
  %xp = getelementptr i8, ptr %v, i64 8
  %x = load ptr, ptr %xp
  %hit = icmp eq ptr %x, %key
  br i1 %hit, label %found, label %cont

cont:
  %vnp = getelementptr i8, ptr %v, i64 16
  %v.next = load ptr, ptr %vnp
  %vend = icmp eq ptr %v.next, null
  br i1 %vend, label %next, label %inner

found:
  ret ptr %a.next

next:
  %enp = getelementptr i8, ptr %e, i64 16
  %e.next = load ptr, ptr %enp
  %eend = icmp eq ptr %e.next, null
  br i1 %eend, label %none, label %outer

none:
  ret ptr null
}
