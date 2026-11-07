target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"

define i32 @direct_undef32(i32 %a, i32 %b) #0 {
  %difference = xor i32 %a, %b
  %masked = and i32 %difference, undef
  %result = xor i32 %masked, %b
  ret i32 %result
}

define i32 @shared_freeze32(i32 %a, i32 %b, ptr %out) #0 {
  %mask = freeze i32 undef
  %difference = xor i32 %a, %b
  %masked = and i32 %difference, %mask
  %result = xor i32 %masked, %b
  store i32 %mask, ptr %out, align 1
  ret i32 %result
}

define i64 @direct_undef64(i64 %a, i64 %b) #0 {
  %difference = xor i64 %a, %b
  %masked = and i64 %difference, undef
  %result = xor i64 %masked, %b
  ret i64 %result
}

define i64 @shared_freeze64(i64 %a, i64 %b, ptr %out) #0 {
  %mask = freeze i64 undef
  %difference = xor i64 %a, %b
  %masked = and i64 %difference, %mask
  %result = xor i64 %masked, %b
  store i64 %mask, ptr %out, align 1
  ret i64 %result
}

attributes #0 = { "target-features"="+bmi" }
