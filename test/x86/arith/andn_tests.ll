; ANDN's flags for zero tests: (x & ~y) against zero, and the subset test
; (x & y) == y, which LLVM rewrites to ~x & y == 0. andn_tests_asm.mi holds
; the assembly, andn_tests_check.ll checks the results.
target triple = "x86_64-unknown-linux-gnu"

define i1 @clear_of32(i32 %x, i32 %y) #0 {
  %n = xor i32 %y, -1
  %a = and i32 %x, %n
  %c = icmp eq i32 %a, 0
  ret i1 %c
}

define i1 @some_of64(i64 %x, i64 %y) #0 {
  %n = xor i64 %y, -1
  %a = and i64 %n, %x
  %c = icmp ne i64 %a, 0
  ret i1 %c
}

define i1 @sign_of32(i32 %x, i32 %y) #0 {
  %n = xor i32 %y, -1
  %a = and i32 %x, %n
  %c = icmp slt i32 %a, 0
  ret i1 %c
}

define i32 @branch32(i32 %x, i32 %y, i32 %a, i32 %b) #0 {
  %n = xor i32 %y, -1
  %m = and i32 %x, %n
  %c = icmp ne i32 %m, 0
  br i1 %c, label %t, label %f
t:
  ret i32 %a
f:
  ret i32 %b
}

; The complement has another user: a TEST of it serves as well.
define i1 @shared_not32(i32 %x, i32 %y, ptr %out) #0 {
  %n = xor i32 %y, -1
  store i32 %n, ptr %out
  %a = and i32 %x, %n
  %c = icmp eq i32 %a, 0
  ret i1 %c
}

define i1 @subset32(i32 %x, i32 %y) #0 {
  %a = and i32 %x, %y
  %c = icmp eq i32 %a, %y
  ret i1 %c
}

define i1 @not_subset64(i64 %x, i64 %y) #0 {
  %a = and i64 %y, %x
  %c = icmp ne i64 %a, %y
  ret i1 %c
}

define i1 @subset_commuted32(i32 %x, i32 %y) #0 {
  %a = and i32 %x, %y
  %c = icmp eq i32 %y, %a
  ret i1 %c
}

; The AND has another user: and and cmp.
define i1 @subset_shared32(i32 %x, i32 %y, ptr %out) #0 {
  %a = and i32 %x, %y
  store i32 %a, ptr %out
  %c = icmp eq i32 %a, %y
  ret i1 %c
}

; An ordered comparison is no subset test.
define i1 @subset_ordered32(i32 %x, i32 %y) #0 {
  %a = and i32 %x, %y
  %c = icmp ult i32 %a, %y
  ret i1 %c
}

define i1 @subset_base32(i32 %x, i32 %y) #1 {
  %a = and i32 %x, %y
  %c = icmp eq i32 %a, %y
  ret i1 %c
}

attributes #0 = { "target-features"="+bmi" }
attributes #1 = { "target-features"="-bmi" }
