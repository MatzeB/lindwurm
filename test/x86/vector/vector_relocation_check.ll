target triple = "x86_64-unknown-linux-gnu"

@first_failure = private constant [16 x i8] c"symbol_and_bits\00"
@second_failure = private constant [16 x i8] c"bits_and_symbol\00"

declare i32 @puts(ptr)
declare <2 x i64> @symbol_and_bits()
declare <2 x i64> @bits_and_symbol()

define void @callee() {
  ret void
}

define i32 @check(<2 x i64> %actual, <2 x i64> %expected, ptr %name) {
  %lanes = icmp eq <2 x i64> %actual, %expected
  %bits = bitcast <2 x i1> %lanes to i2
  %ok = icmp eq i2 %bits, -1
  br i1 %ok, label %pass, label %fail

pass:
  ret i32 0

fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %first = call <2 x i64> @symbol_and_bits()
  %first_expected = insertelement <2 x i64> <i64 poison, i64 42>, i64 ptrtoint (ptr @callee to i64), i64 0
  %first_failed = call i32 @check(<2 x i64> %first, <2 x i64> %first_expected, ptr @first_failure)
  %second = call <2 x i64> @bits_and_symbol()
  %second_expected = insertelement <2 x i64> <i64 -7, i64 poison>, i64 ptrtoint (ptr @callee to i64), i64 1
  %second_failed = call i32 @check(<2 x i64> %second, <2 x i64> %second_expected, ptr @second_failure)
  %failed = add i32 %first_failed, %second_failed
  ret i32 %failed
}
