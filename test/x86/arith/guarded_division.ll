; For guarded_division_asm.mi: 64-bit divides whose operands are not known
; to fit 32 bits test at run time whether they do and divide with DIV32
; then, as LLVM's BypassSlowDivision does on CPUs with slow 64-bit divides
; (doc/x86_isel.md, "Division").
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Both operands are tested.
define i64 @urem_any(i64 %a, i64 %b) {
  %r = urem i64 %a, %b
  ret i64 %r
}

; The dividend fits: a larger divisor gives quotient 0 without a divide,
; any other divisor fits as well.
define i64 @udiv_short_dividend(i32 %a, i64 %b) {
  %x = zext i32 %a to i64
  %q = udiv i64 %x, %b
  ret i64 %q
}

; Non-negative operands below 2^32 divide unsigned; the wide path keeps
; CQO and IDIV.
define i64 @srem_any(i64 %a, i64 %b) {
  %r = srem i64 %a, %b
  ret i64 %r
}

; A hash seldom fits 32 bits: no test.
define i64 @urem_hash(i64 %a, i64 %b) {
  %h = mul i64 %a, -7046029254386353131
  %r = urem i64 %h, %b
  ret i64 %r
}

; Nor does a value carried around a loop that starts from a hash and only
; hashes. A loop that starts from a plain value is tested, as with LLVM.
define i64 @urem_hash_loop(i64 %a, i64 %b, i64 %n) {
entry:
  %start = mul i64 %a, -7046029254386353131
  br label %loop

loop:
  %h = phi i64 [ %start, %entry ], [ %next, %loop ]
  %i = phi i64 [ 0, %entry ], [ %j, %loop ]
  %r = urem i64 %h, %b
  %next = xor i64 %h, %r
  %j = add i64 %i, 1
  %done = icmp eq i64 %j, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i64 %next
}

; Optimized for size: no test.
define i64 @urem_optsize(i64 %a, i64 %b) optsize {
  %r = urem i64 %a, %b
  ret i64 %r
}

; Goldmont divides 64 bits as fast as 32: no test.
define i64 @urem_goldmont(i64 %a, i64 %b) "tune-cpu"="goldmont" {
  %r = urem i64 %a, %b
  ret i64 %r
}

; The branch into the divide bounds the divisor: only the dividend is
; tested.
define i64 @udiv_branch_bound(i64 %a, i64 %b) {
entry:
  %small = icmp ult i64 %b, 4097
  br i1 %small, label %divide, label %exit

divide:
  %q = udiv i64 %a, %b
  ret i64 %q

exit:
  ret i64 0
}
