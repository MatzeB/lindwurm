target triple = "x86_64-unknown-linux-gnu"

@product = private constant [18 x i8] c"byte product high\00"
@sum = private constant [20 x i8] c"byte sum high carry\00"
@wrapped = private constant [21 x i8] c"wrapped word product\00"
@constant = private constant [17 x i8] c"constant product\00"
@failures = private global i32 0

declare i32 @byte_mul_hi(i8, i8)
declare i32 @byte_mul_hi_add(i8, i8)
declare i32 @word_mul_hi(i16, i16)
declare i32 @byte_mul_constant_hi(i8)
declare i32 @puts(ptr)

define internal void @check(i1 %ok, ptr %message) {
  br i1 %ok, label %exit, label %fail

fail:
  %count = load i32, ptr @failures
  %next = add i32 %count, 1
  store i32 %next, ptr @failures
  call i32 @puts(ptr %message)
  br label %exit

exit:
  ret void
}

define i32 @main() {
  %high = call i32 @byte_mul_hi(i8 -1, i8 -1)
  %high_ok = icmp eq i32 %high, 254
  call void @check(i1 %high_ok, ptr @product)
  %carry = call i32 @byte_mul_hi_add(i8 -1, i8 -1)
  %carry_ok = icmp eq i32 %carry, 1
  call void @check(i1 %carry_ok, ptr @sum)
  %word = call i32 @word_mul_hi(i16 -1, i16 -1)
  %word_ok = icmp eq i32 %word, 0
  call void @check(i1 %word_ok, ptr @wrapped)
  %factor = call i32 @byte_mul_constant_hi(i8 -1)
  %factor_ok = icmp eq i32 %factor, 250
  call void @check(i1 %factor_ok, ptr @constant)
  %errors = load i32, ptr @failures
  ret i32 %errors
}
