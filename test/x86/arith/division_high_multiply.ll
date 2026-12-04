target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; 32-bit divisions by constants whose magic number needs 33 bits (7), or a
; shift in front (14). Tuned for Zen 3 on, with BMI2, the quotient is the
; high half of a `mulx` by the 33-bit magic number at the top of a 64-bit
; constant, one operation deep (`high_multiply_division`). Skylake and
; generic tuning keep `x + 1` (or `x >> 1`), `imul` and a shift, which Skylake's
; slower, two micro-op `mulx` would not beat; so do Zen functions optimized
; for size, and a divisor whose magic number fits 32 bits (3).

define i32 @udiv7_zen5(i32 %x) #0 {
  %q = udiv i32 %x, 7
  ret i32 %q
}

define i32 @urem7_zen5(i32 %x) #0 {
  %r = urem i32 %x, 7
  ret i32 %r
}

define i32 @udiv14_zen3(i32 %x) #1 {
  %q = udiv i32 %x, 14
  ret i32 %q
}

define i32 @udiv3_zen5(i32 %x) #0 {
  %q = udiv i32 %x, 3
  ret i32 %q
}

define i32 @udiv7_zen5_size(i32 %x) #2 {
  %q = udiv i32 %x, 7
  ret i32 %q
}

define i32 @udiv7_skylake(i32 %x) #3 {
  %q = udiv i32 %x, 7
  ret i32 %q
}

define i32 @udiv14_skylake(i32 %x) #3 {
  %q = udiv i32 %x, 14
  ret i32 %q
}

define i32 @udiv7_generic(i32 %x) #4 {
  %q = udiv i32 %x, 7
  ret i32 %q
}

; A latency chain as folly's `literal_laty_rem_u32`.
define i32 @remainder_chain(ptr %p, i64 %n, i32 %start) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %x = phi i32 [ %start, %entry ], [ %next, %loop ]
  %r = urem i32 %x, 7
  %slot = getelementptr inbounds i32, ptr %p, i64 %i
  %v = load i32, ptr %slot, align 4
  %next = add i32 %v, %r
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %done
done:
  ret i32 %next
}

attributes #0 = { nounwind "target-cpu"="znver5" }
attributes #1 = { nounwind "target-cpu"="znver3" }
attributes #2 = { nounwind optsize "target-cpu"="znver5" }
attributes #3 = { nounwind "target-cpu"="skylake" }
attributes #4 = { nounwind }
