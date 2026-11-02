target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define i32 @divisible_u32_eq_3(i32 %x) {
  %r = urem i32 %x, 3
  %c = icmp eq i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u32_eq_6(i32 %x) {
  %r = urem i32 %x, 6
  %c = icmp eq i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u32_eq_7(i32 %x) {
  %r = urem i32 %x, 7
  %c = icmp eq i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u32_eq_31(i32 %x) {
  %r = urem i32 %x, 31
  %c = icmp eq i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u32_eq_2147483649(i32 %x) {
  %r = urem i32 %x, 2147483649
  %c = icmp eq i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u32_eq_4294967295(i32 %x) {
  %r = urem i32 %x, 4294967295
  %c = icmp eq i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u32_ne_3(i32 %x) {
  %r = urem i32 %x, 3
  %c = icmp ne i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u32_ne_6(i32 %x) {
  %r = urem i32 %x, 6
  %c = icmp ne i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u32_ne_7(i32 %x) {
  %r = urem i32 %x, 7
  %c = icmp ne i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u32_ne_31(i32 %x) {
  %r = urem i32 %x, 31
  %c = icmp ne i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u32_ne_2147483649(i32 %x) {
  %r = urem i32 %x, 2147483649
  %c = icmp ne i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u32_ne_4294967295(i32 %x) {
  %r = urem i32 %x, 4294967295
  %c = icmp ne i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s32_eq_3(i32 %x) {
  %r = srem i32 %x, 3
  %c = icmp eq i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s32_eq_neg3(i32 %x) {
  %r = srem i32 %x, -3
  %c = icmp eq i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s32_eq_6(i32 %x) {
  %r = srem i32 %x, 6
  %c = icmp eq i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s32_eq_neg10(i32 %x) {
  %r = srem i32 %x, -10
  %c = icmp eq i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s32_eq_2147483647(i32 %x) {
  %r = srem i32 %x, 2147483647
  %c = icmp eq i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s32_ne_3(i32 %x) {
  %r = srem i32 %x, 3
  %c = icmp ne i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s32_ne_neg3(i32 %x) {
  %r = srem i32 %x, -3
  %c = icmp ne i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s32_ne_6(i32 %x) {
  %r = srem i32 %x, 6
  %c = icmp ne i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s32_ne_neg10(i32 %x) {
  %r = srem i32 %x, -10
  %c = icmp ne i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s32_ne_2147483647(i32 %x) {
  %r = srem i32 %x, 2147483647
  %c = icmp ne i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u64_eq_3(i64 %x) {
  %r = urem i64 %x, 3
  %c = icmp eq i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u64_eq_6(i64 %x) {
  %r = urem i64 %x, 6
  %c = icmp eq i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u64_eq_7(i64 %x) {
  %r = urem i64 %x, 7
  %c = icmp eq i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u64_eq_31(i64 %x) {
  %r = urem i64 %x, 31
  %c = icmp eq i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u64_eq_9223372036854775809(i64 %x) {
  %r = urem i64 %x, 9223372036854775809
  %c = icmp eq i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u64_eq_18446744073709551615(i64 %x) {
  %r = urem i64 %x, 18446744073709551615
  %c = icmp eq i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u64_ne_3(i64 %x) {
  %r = urem i64 %x, 3
  %c = icmp ne i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u64_ne_6(i64 %x) {
  %r = urem i64 %x, 6
  %c = icmp ne i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u64_ne_7(i64 %x) {
  %r = urem i64 %x, 7
  %c = icmp ne i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u64_ne_31(i64 %x) {
  %r = urem i64 %x, 31
  %c = icmp ne i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u64_ne_9223372036854775809(i64 %x) {
  %r = urem i64 %x, 9223372036854775809
  %c = icmp ne i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_u64_ne_18446744073709551615(i64 %x) {
  %r = urem i64 %x, 18446744073709551615
  %c = icmp ne i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s64_eq_3(i64 %x) {
  %r = srem i64 %x, 3
  %c = icmp eq i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s64_eq_neg3(i64 %x) {
  %r = srem i64 %x, -3
  %c = icmp eq i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s64_eq_6(i64 %x) {
  %r = srem i64 %x, 6
  %c = icmp eq i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s64_eq_neg10(i64 %x) {
  %r = srem i64 %x, -10
  %c = icmp eq i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s64_eq_9223372036854775807(i64 %x) {
  %r = srem i64 %x, 9223372036854775807
  %c = icmp eq i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s64_ne_3(i64 %x) {
  %r = srem i64 %x, 3
  %c = icmp ne i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s64_ne_neg3(i64 %x) {
  %r = srem i64 %x, -3
  %c = icmp ne i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s64_ne_6(i64 %x) {
  %r = srem i64 %x, 6
  %c = icmp ne i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s64_ne_neg10(i64 %x) {
  %r = srem i64 %x, -10
  %c = icmp ne i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

define i32 @divisible_s64_ne_9223372036854775807(i64 %x) {
  %r = srem i64 %x, 9223372036854775807
  %c = icmp ne i64 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}

; Shared values and freeze retain the original remainder.
define i32 @divisible_shared(i32 %x, ptr %p) {
  %r = urem i32 %x, 7
  store i32 %r, ptr %p
  %c = icmp eq i32 %r, 0
  %v = zext i1 %c to i32
  ret i32 %v
}
define i1 @divisible_freeze(i64 %x) {
  %r = srem i64 %x, 10
  %f = freeze i64 %r
  %c = icmp eq i64 %f, 0
  ret i1 %c
}
define i1 @divisible_variable(i32 %x, i32 %d) {
  %r = urem i32 %x, %d
  %c = icmp eq i32 %r, 0
  ret i1 %c
}
define i1 @divisible_narrow(i16 %x) {
  %r = urem i16 %x, 7
  %c = icmp eq i16 %r, 0
  ret i1 %c
}

; Reversed operands, branch consumers, and declined special divisors.
define i32 @divisible_reversed(i32 %x) {
  %r = urem i32 %x, 3
  %c = icmp eq i32 0, %r
  %v = zext i1 %c to i32
  ret i32 %v
}
define i32 @divisible_branch(i64 %x) {
  %r = srem i64 %x, -6
  %c = icmp ne i64 %r, 0
  br i1 %c, label %no, label %yes
yes:
  ret i32 17
no:
  ret i32 23
}
define i1 @divisible_cross_block(i32 %x, i1 %take) {
  %r = urem i32 %x, 7
  br i1 %take, label %test, label %exit
test:
  %c = icmp eq i32 %r, 0
  ret i1 %c
exit:
  ret i1 false
}
define i1 @divisible_power_two(i64 %x) {
  %r = srem i64 %x, -8
  %c = icmp eq i64 %r, 0
  ret i1 %c
}
define i1 @divisible_one(i32 %x) {
  %r = urem i32 %x, 1
  %c = icmp eq i32 %r, 0
  ret i1 %c
}
define i1 @divisible_zero(i32 %x) {
  %r = urem i32 %x, 0
  %c = icmp eq i32 %r, 0
  ret i1 %c
}
