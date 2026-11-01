; Check stored values and carries against wider arithmetic, including flag repair.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@values = private constant [8 x i64] [i64 0, i64 1, i64 -1, i64 -2, i64 255, i64 4294967296, i64 9223372036854775807, i64 -9223372036854775808]
@cell = internal global i64 0
@failures = internal global i32 0
@name = private constant [10 x i8] c"rmw carry\00"
declare i32 @puts(ptr)
declare i64 @rmw_carry(ptr, i64)
declare i64 @rmw_no_carry(ptr, i64)
declare i64 @rmw_mirrored(ptr, i64)
declare i64 @rmw_mirrored_no_carry(ptr, i64)
declare i64 @rmw_carry32(ptr, i64)
declare i64 @rmw_both_flags(ptr, i64)
declare i64 @rmw_clobber(ptr, i64)
declare i64 @rmw_old_used(ptr, i64)
declare i64 @rmw_sum_used(ptr, i64)
declare i64 @rmw_barrier(ptr, i64)
declare i64 @rmw_volatile(ptr, i64)
declare i64 @rmw_byte(ptr, i64)

define internal void @check(i1 %ok) {
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr @name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define internal void @run(ptr %fn, i64 %a, i64 %b, i64 %expected, i64 %stored) {
  store i64 %a, ptr @cell
  %actual = call i64 %fn(ptr @cell, i64 %b)
  %out_ok = icmp eq i64 %actual, %expected
  call void @check(i1 %out_ok)
  %cell_value = load volatile i64, ptr @cell
  %cell_ok = icmp eq i64 %cell_value, %stored
  call void @check(i1 %cell_ok)
  ret void
}

define internal void @pair(i64 %a, i64 %b) {
  %aa = zext i64 %a to i128
  %bb = zext i64 %b to i128
  %wide = add i128 %aa, %bb
  %high = lshr i128 %wide, 64
  %carry = trunc i128 %high to i64
  %sum = trunc i128 %wide to i64
  %no_carry = xor i64 %carry, 1
  call void @run(ptr @rmw_carry, i64 %a, i64 %b, i64 %carry, i64 %sum)
  call void @run(ptr @rmw_no_carry, i64 %a, i64 %b, i64 %no_carry, i64 %sum)
  call void @run(ptr @rmw_mirrored, i64 %a, i64 %b, i64 %carry, i64 %sum)
  call void @run(ptr @rmw_mirrored_no_carry, i64 %a, i64 %b, i64 %no_carry, i64 %sum)
  %is_zero = icmp eq i64 %sum, 0
  %zero = zext i1 %is_zero to i64
  %zero_bit = shl i64 %zero, 1
  %both = or i64 %carry, %zero_bit
  call void @run(ptr @rmw_both_flags, i64 %a, i64 %b, i64 %both, i64 %sum)
  call void @run(ptr @rmw_clobber, i64 %a, i64 %b, i64 %carry, i64 %sum)
  call void @run(ptr @rmw_barrier, i64 %a, i64 %b, i64 %carry, i64 %sum)
  call void @run(ptr @rmw_volatile, i64 %a, i64 %b, i64 %carry, i64 %sum)
  %old_out = xor i64 %a, %carry
  call void @run(ptr @rmw_old_used, i64 %a, i64 %b, i64 %old_out, i64 %sum)
  %sum_out = xor i64 %sum, %carry
  call void @run(ptr @rmw_sum_used, i64 %a, i64 %b, i64 %sum_out, i64 %sum)
  %a32 = and i64 %a, 4294967295
  %b32 = and i64 %b, 4294967295
  %wide32 = add i64 %a32, %b32
  %carry32 = lshr i64 %wide32, 32
  %lo32 = and i64 %wide32, 4294967295
  %hi32 = and i64 %a, -4294967296
  %stored32 = or i64 %hi32, %lo32
  call void @run(ptr @rmw_carry32, i64 %a, i64 %b, i64 %carry32, i64 %stored32)
  %a8 = and i64 %a, 255
  %b8 = and i64 %b, 255
  %wide8 = add i64 %a8, %b8
  %carry8 = lshr i64 %wide8, 8
  %lo8 = and i64 %wide8, 255
  %hi8 = and i64 %a, -256
  %stored8 = or i64 %hi8, %lo8
  call void @run(ptr @rmw_byte, i64 %a, i64 %b, i64 %carry8, i64 %stored8)
  ret void
}

define i32 @main() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %ai = lshr i64 %i, 3
  %bi = and i64 %i, 7
  %ap = getelementptr i64, ptr @values, i64 %ai
  %bp = getelementptr i64, ptr @values, i64 %bi
  %a = load volatile i64, ptr %ap
  %b = load volatile i64, ptr %bp
  call void @pair(i64 %a, i64 %b)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  %n = load i32, ptr @failures
  ret i32 %n
}
