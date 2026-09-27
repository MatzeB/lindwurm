; cvtsi2sd and sqrtsd write the low half of their XMM register and keep the
; rest, so they wait for the register's last value. Where that was written
; less than 64 instructions before, on any path, `xorps` zeroes it first:
; in a loop, the last write is the conversion of the previous iteration.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare double @llvm.sqrt.f64(double)

; The sum of i/2 for i below n, converting the counter in every iteration.
define double @convert_counter(i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %sum = phi double [ 0.0, %entry ], [ %add, %loop ]
  %d = sitofp i64 %i to double
  %half = fmul double %d, 0.5
  %add = fadd double %sum, %half
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret double %add
}

; A conversion right after a multiplication into the same register.
define double @convert_after_multiply(double %x, i32 %n) {
  %square = fmul double %x, %x
  %d = sitofp i32 %n to double
  %sum = fadd double %square, %d
  ret double %sum
}

; A square root of its own register depends on it anyway.
define double @square_root(double %x) {
  %r = call double @llvm.sqrt.f64(double %x)
  ret double %r
}

; At the start, registers no argument arrives in were written long ago.
define double @convert_at_entry(i64 %n) {
  %d = sitofp i64 %n to double
  ret double %d
}
