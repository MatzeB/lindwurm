target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define i64 @shared_address(ptr %base, i64 %index) {
entry:
  %offset = shl i64 %index, 3
  %address = getelementptr i8, ptr %base, i64 %offset
  %first = getelementptr i8, ptr %address, i64 8
  %second = getelementptr i8, ptr %address, i64 24
  %last = getelementptr i8, ptr %address, i64 40
  %a = load i64, ptr %first, align 1
  %b = load i64, ptr %second, align 1
  %sum = add i64 %a, %b
  store i64 %sum, ptr %address, align 1
  %mixed = xor i64 %sum, -81985529216486896
  store i64 %mixed, ptr %last, align 1
  ret i64 %mixed
}
