target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"

define i32 @choose32_0(i32 %a, i32 %b, i32 %mask) #0 {
  %difference = xor i32 %a, %b
  %masked = and i32 %difference, %mask
  %result = xor i32 %masked, %b
  ret i32 %result
}

define i32 @choose32_1(i32 %a, i32 %b, i32 %mask) #0 {
  %difference = xor i32 %b, %a
  %masked = and i32 %difference, %mask
  %result = xor i32 %masked, %b
  ret i32 %result
}

define i32 @choose32_2(i32 %a, i32 %b, i32 %mask) #0 {
  %difference = xor i32 %a, %b
  %masked = and i32 %mask, %difference
  %result = xor i32 %masked, %b
  ret i32 %result
}

define i32 @choose32_3(i32 %a, i32 %b, i32 %mask) #0 {
  %difference = xor i32 %b, %a
  %masked = and i32 %mask, %difference
  %result = xor i32 %masked, %b
  ret i32 %result
}

define i32 @choose32_4(i32 %a, i32 %b, i32 %mask) #0 {
  %difference = xor i32 %a, %b
  %masked = and i32 %difference, %mask
  %result = xor i32 %b, %masked
  ret i32 %result
}

define i32 @choose32_5(i32 %a, i32 %b, i32 %mask) #0 {
  %difference = xor i32 %b, %a
  %masked = and i32 %difference, %mask
  %result = xor i32 %b, %masked
  ret i32 %result
}

define i32 @choose32_6(i32 %a, i32 %b, i32 %mask) #0 {
  %difference = xor i32 %a, %b
  %masked = and i32 %mask, %difference
  %result = xor i32 %b, %masked
  ret i32 %result
}

define i32 @choose32_7(i32 %a, i32 %b, i32 %mask) #0 {
  %difference = xor i32 %b, %a
  %masked = and i32 %mask, %difference
  %result = xor i32 %b, %masked
  ret i32 %result
}

define i64 @choose64_0(i64 %a, i64 %b, i64 %mask) #0 {
  %difference = xor i64 %a, %b
  %masked = and i64 %difference, %mask
  %result = xor i64 %masked, %b
  ret i64 %result
}

define i64 @choose64_1(i64 %a, i64 %b, i64 %mask) #0 {
  %difference = xor i64 %b, %a
  %masked = and i64 %difference, %mask
  %result = xor i64 %masked, %b
  ret i64 %result
}

define i64 @choose64_2(i64 %a, i64 %b, i64 %mask) #0 {
  %difference = xor i64 %a, %b
  %masked = and i64 %mask, %difference
  %result = xor i64 %masked, %b
  ret i64 %result
}

define i64 @choose64_3(i64 %a, i64 %b, i64 %mask) #0 {
  %difference = xor i64 %b, %a
  %masked = and i64 %mask, %difference
  %result = xor i64 %masked, %b
  ret i64 %result
}

define i64 @choose64_4(i64 %a, i64 %b, i64 %mask) #0 {
  %difference = xor i64 %a, %b
  %masked = and i64 %difference, %mask
  %result = xor i64 %b, %masked
  ret i64 %result
}

define i64 @choose64_5(i64 %a, i64 %b, i64 %mask) #0 {
  %difference = xor i64 %b, %a
  %masked = and i64 %difference, %mask
  %result = xor i64 %b, %masked
  ret i64 %result
}

define i64 @choose64_6(i64 %a, i64 %b, i64 %mask) #0 {
  %difference = xor i64 %a, %b
  %masked = and i64 %mask, %difference
  %result = xor i64 %b, %masked
  ret i64 %result
}

define i64 @choose64_7(i64 %a, i64 %b, i64 %mask) #0 {
  %difference = xor i64 %b, %a
  %masked = and i64 %mask, %difference
  %result = xor i64 %b, %masked
  ret i64 %result
}

define i64 @no_bmi(i64 %a, i64 %b, i64 %mask, ptr %out) #1 {
  %difference = xor i64 %a, %b
  %masked = and i64 %difference, %mask
  %result = xor i64 %masked, %b
  ret i64 %result
}

define i64 @shared_difference(i64 %a, i64 %b, i64 %mask, ptr %out) #0 {
  %difference = xor i64 %a, %b
  %masked = and i64 %difference, %mask
  %result = xor i64 %masked, %b
  store i64 %difference, ptr %out, align 1
  ret i64 %result
}

define i64 @shared_masked(i64 %a, i64 %b, i64 %mask, ptr %out) #0 {
  %difference = xor i64 %a, %b
  %masked = and i64 %difference, %mask
  %result = xor i64 %masked, %b
  store i64 %masked, ptr %out, align 1
  ret i64 %result
}

define i64 @constant_mask(i64 %a, i64 %b) #0 {
  %difference = xor i64 %a, %b
  %masked = and i64 %difference, 255
  %result = xor i64 %masked, %b
  ret i64 %result
}

attributes #0 = { "target-features"="+bmi" }
attributes #1 = { "target-features"="-bmi" }
