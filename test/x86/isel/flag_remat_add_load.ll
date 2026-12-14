target triple = "x86_64-unknown-linux-gnu"

define fastcc i1 @carry_if_nonnegative(ptr %p) {
  %.sroa.666.0.copyload = load i64, ptr %p, align 8
  %1 = load i64, ptr %p, align 8
  %2 = add i64 %1, %.sroa.666.0.copyload
  %3 = icmp slt i64 %2, 0
  br i1 %3, label %5, label %4

4:                                                ; preds = %0
  br label %exit26

5:                                                ; preds = %0
  ret i1 false

exit26: ; preds = %4
  %6 = icmp ugt i64 %.sroa.666.0.copyload, %2
  ret i1 %6
}

@wrap = global i64 -9223372036854775807, align 8
@negative = global i64 4611686018427387904, align 8
@normal = global i64 3, align 8
@failure = private constant [23 x i8] c"carry after memory add\00"

declare i32 @puts(ptr)

define i32 @main() {
  %carry = call fastcc i1 @carry_if_nonnegative(ptr @wrap)
  %neg = call fastcc i1 @carry_if_nonnegative(ptr @negative)
  %ordinary = call fastcc i1 @carry_if_nonnegative(ptr @normal)
  %bad = or i1 %neg, %ordinary
  %no_bad = xor i1 %bad, true
  %ok = and i1 %carry, %no_bad
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr @failure)
  ret i32 1
}
