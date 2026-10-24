; Binary and tree searches whose probe compares a loaded key with several
; users (miniFE's `std::lower_bound` and `std::set::find`). The comparison is
; selected once for all its users in the block, so it reads the key from
; memory, `cmp %key, (%p,%half,4)`, as llc does, rather than loading it into
; a register first. The probe address is folded into each user instead of
; shared through a LEA. lower_bound's selects become a branch (cmov
; conversion), and the next bounds, only needed when the probe is less,
; are computed on that side of it. A floating-point comparison's users
; share its `ucomisd` the same way.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; The first of the %n sorted keys at %first that is not less than %key.
define ptr @lower_bound(ptr %first, i64 %n, i32 %key) {
entry:
  %any = icmp sgt i64 %n, 0
  br i1 %any, label %loop, label %done

loop:
  %len = phi i64 [ %len.next, %loop ], [ %n, %entry ]
  %p = phi ptr [ %p.next, %loop ], [ %first, %entry ]
  %half = lshr i64 %len, 1
  %mid = getelementptr inbounds nuw i32, ptr %p, i64 %half
  %v = load i32, ptr %mid, align 4
  %lt = icmp slt i32 %v, %key
  %right = getelementptr inbounds nuw i8, ptr %mid, i64 4
  %nhalf = xor i64 %half, -1
  %rest = add nsw i64 %len, %nhalf
  %p.next = select i1 %lt, ptr %right, ptr %p
  %len.next = select i1 %lt, i64 %rest, i64 %half
  %more = icmp sgt i64 %len.next, 0
  br i1 %more, label %loop, label %done

done:
  %r = phi ptr [ %first, %entry ], [ %p.next, %loop ]
  ret ptr %r
}

; A red-black tree node as libstdc++ lays it out: the children at 16 and 24,
; the key at 32. Returns the node holding %key, or %end.
define ptr @tree_find(ptr %root, ptr %end, i32 %key) {
entry:
  %empty = icmp eq ptr %root, null
  br i1 %empty, label %done, label %walk

walk:
  %node = phi ptr [ %next, %walk ], [ %root, %entry ]
  %best = phi ptr [ %best.next, %walk ], [ %end, %entry ]
  %pk = getelementptr inbounds nuw i8, ptr %node, i64 32
  %k = load i32, ptr %pk, align 4
  %less = icmp slt i32 %k, %key
  %best.next = select i1 %less, ptr %best, ptr %node
  %offset = select i1 %less, i64 24, i64 16
  %pchild = getelementptr inbounds nuw i8, ptr %node, i64 %offset
  %next = load ptr, ptr %pchild, align 8
  %leaf = icmp eq ptr %next, null
  br i1 %leaf, label %found, label %walk

found:
  %at.end = icmp eq ptr %best.next, %end
  br i1 %at.end, label %done, label %check

check:
  %pbk = getelementptr inbounds nuw i8, ptr %best.next, i64 32
  %bk = load i32, ptr %pbk, align 4
  %greater = icmp slt i32 %key, %bk
  %r.check = select i1 %greater, ptr %end, ptr %best.next
  br label %done

done:
  %r = phi ptr [ %end, %entry ], [ %end, %found ], [ %r.check, %check ]
  ret ptr %r
}

; The flags of one memory comparison read before and after an `imul` that
; overwrites them: the scheduler loads the key into a register and compares
; again.
define i64 @twice(ptr %p, i32 %key, i64 %a, i64 %b, i64 %c) {
  %v = load i32, ptr %p, align 4
  %lt = icmp slt i32 %v, %key
  %x = select i1 %lt, i64 %a, i64 %b
  %y = mul i64 %x, %c
  %z = select i1 %lt, i64 %y, i64 %c
  %w = add i64 %z, %y
  ret i64 %w
}

; A floating-point comparison of a loaded value for two selects: one
; `ucomisd` from memory for both, not a second one of the value loaded
; again.
define i64 @pair_fp(ptr %p, double %x, i64 %a, i64 %b, i64 %c, i64 %d) {
  %v = load double, ptr %p, align 8
  %gt = fcmp ogt double %x, %v
  %s = select i1 %gt, i64 %a, i64 %b
  %t = select i1 %gt, i64 %c, i64 %d
  %r = mul i64 %s, %t
  ret i64 %r
}
