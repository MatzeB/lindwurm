; The frame record is pushed before any callee saves or local allocation.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

define void @record_only() "frame-pointer"="all" uwtable {
  ret void
}

define i64 @record_call(ptr %callback) "frame-pointer"="all" uwtable {
  %r = notail call i64 %callback()
  %next = add i64 %r, 1
  ret i64 %next
}

; Fixed spill slots remain below the record and use RBP-relative addresses.
define i64 @record_saved(i64 %a, i64 %b, ptr %callback)
    "frame-pointer"="all" uwtable {
  %r = notail call i64 %callback()
  %s = add i64 %r, %a
  %t = add i64 %s, %b
  ret i64 %t
}

; More fixed spill slots exercise the larger local allocation.
define i64 @record_three(i64 %a, i64 %b, i64 %c, ptr %callback)
    "frame-pointer"="all" uwtable {
  %r = notail call i64 %callback()
  %s = add i64 %r, %a
  %t = add i64 %s, %b
  %u = add i64 %t, %c
  ret i64 %u
}

declare i64 @record_step(i64)

; Repeated loop uses keep two or three values in callee-saved registers.
define i64 @record_loop_two(i64 %a) "frame-pointer"="all" uwtable {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %x = notail call i64 @record_step(i64 %a)
  %next = add i64 %i, %x
  %again = icmp ult i64 %next, 3
  br i1 %again, label %loop, label %done
done:
  ret i64 %next
}

define i64 @record_loop_three(i64 %a, i64 %limit)
    "frame-pointer"="all" uwtable {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %x = notail call i64 @record_step(i64 %a)
  %next = add i64 %i, %x
  %again = icmp ult i64 %next, %limit
  br i1 %again, label %loop, label %done
done:
  ret i64 %next
}

; The epilogue skips the variable area and locals to reach the saved registers.
define i64 @record_dynamic(i64 %n, i64 %a, i64 %b, ptr %callback)
    "frame-pointer"="all" uwtable {
  %size = and i64 %n, 63
  %count = add i64 %size, 16
  %buffer = alloca i8, i64 %count, align 16
  store volatile i64 47, ptr %buffer, align 16
  %r = notail call i64 %callback()
  %v = load volatile i64, ptr %buffer, align 16
  %s = add i64 %r, %a
  %t = add i64 %s, %b
  %u = add i64 %t, %v
  ret i64 %u
}

; The tail jump consumes restored RSP/RBP, without a record adjustment pop.
define i64 @record_tail(ptr %callback) "frame-pointer"="all" uwtable {
  %r = tail call i64 %callback()
  ret i64 %r
}

declare i64 @record_sum(i64, i64)

; Restore saved registers and RBP before passing arguments to a tail callee.
define i64 @record_saved_tail(i64 %a, ptr %callback)
    "frame-pointer"="all" uwtable {
  %r = notail call i64 %callback()
  %s = add i64 %r, %a
  %t = tail call i64 @record_sum(i64 %s, i64 5)
  ret i64 %t
}

define i64 @record_dynamic_tail(i64 %n, i64 %a, ptr %callback)
    "frame-pointer"="all" uwtable {
  %size = and i64 %n, 63
  %count = add i64 %size, 16
  %buffer = alloca i8, i64 %count, align 16
  store volatile i64 %a, ptr %buffer, align 16
  %r = notail call i64 %callback()
  %v = load volatile i64, ptr %buffer, align 16
  %s = add i64 %r, %v
  %t = tail call i64 @record_sum(i64 %s, i64 5)
  ret i64 %t
}

; Ordinary shrink-wrapping still establishes its frame only in the slow block.
define i64 @record_wrapped(i1 %take, ptr %callback) uwtable {
  br i1 %take, label %slow, label %fast, !prof !0
slow:
  %r = notail call i64 %callback()
  %next = add i64 %r, 1
  ret i64 %next
fast:
  ret i64 7
}

; The record is shrink-wrapped as any frame: only the slow block pushes it,
; and the fast return touches neither the stack nor RBP.
define i64 @record_cold(i1 %take, ptr %callback)
    "frame-pointer"="all" uwtable {
  br i1 %take, label %slow, label %fast, !prof !0
slow:
  %r = notail call i64 %callback()
  %next = add i64 %r, 1
  ret i64 %next
fast:
  ret i64 7
}

; The slow path pops the record on its edge into the join, where RBP holds
; the caller's value on both paths again.
define i64 @record_cold_join(i1 %take, i64 %a, ptr %callback)
    "frame-pointer"="all" uwtable {
entry:
  br i1 %take, label %slow, label %join, !prof !0
slow:
  %r = notail call i64 %callback()
  %s = add i64 %r, %a
  br label %join
join:
  %v = phi i64 [%s, %slow], [%a, %entry]
  %w = mul i64 %v, 3
  ret i64 %w
}

!0 = !{!"branch_weights", i32 1, i32 1000}
