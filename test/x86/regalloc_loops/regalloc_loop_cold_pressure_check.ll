; Runs loop_cold_pressure over an array that takes the rare path once, and
; checks the sum and what the rare path stored.

target triple = "x86_64-unknown-linux-gnu"

@ok = private constant [24 x i8] c"loop cold pressure: OK\0A\00"
@failed = private constant [29 x i8] c"loop cold pressure: %ld %ld\0A\00"

declare i32 @printf(ptr, ...)
declare i64 @loop_cold_pressure(ptr, i64)

define i32 @main() {
  %array = alloca [120 x i64]
  br label %fill

fill:
  %i = phi i64 [ 0, %0 ], [ %i.next, %fill ]
  %slot = getelementptr i64, ptr %array, i64 %i
  %value = mul i64 %i, 3
  store i64 %value, ptr %slot
  %i.next = add i64 %i, 1
  %filled = icmp eq i64 %i.next, 120
  br i1 %filled, label %prepare, label %fill

prepare:
  ; Element 7 takes the rare path, elements 0 to 2 pass its checks.
  %p0 = getelementptr i64, ptr %array, i64 0
  store i64 1, ptr %p0
  %p1 = getelementptr i64, ptr %array, i64 1
  store i64 2, ptr %p1
  %p2 = getelementptr i64, ptr %array, i64 2
  store i64 3, ptr %p2
  %p7 = getelementptr i64, ptr %array, i64 7
  store i64 12345, ptr %p7
  %sum = call i64 @loop_cold_pressure(ptr %array, i64 20)
  ; 1+2+3 + 3*(3+4+5+6) + 12345 + 3*(8+...+19) = 6 + 54 + 12345 + 486
  %sum.ok = icmp eq i64 %sum, 12891
  ; The rare path stored elements 11 down to 0 at 100 to 111, so slot 100
  ; holds element 11 and slot 104 element 7.
  %s100 = getelementptr i64, ptr %array, i64 100
  %v100 = load i64, ptr %s100
  %s104 = getelementptr i64, ptr %array, i64 104
  %v104 = load i64, ptr %s104
  %s111 = getelementptr i64, ptr %array, i64 111
  %v111 = load i64, ptr %s111
  %a = icmp eq i64 %v100, 33
  %b = icmp eq i64 %v104, 12345
  %c = icmp eq i64 %v111, 1
  %ab = and i1 %a, %b
  %abc = and i1 %ab, %c
  %all = and i1 %sum.ok, %abc
  br i1 %all, label %good, label %bad

good:
  %r = call i32 (ptr, ...) @printf(ptr @ok)
  ret i32 0

bad:
  %r2 = call i32 (ptr, ...) @printf(ptr @failed, i64 %sum, i64 %v104)
  ret i32 1
}
