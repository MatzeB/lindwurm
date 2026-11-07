target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"

; The newly duplicated mask needs one shared freeze, with its other use intact.
define i64 @observed_mask(i64 %a, i64 %b, i64 %mask, ptr %out) #0 {
  %d = xor i64 %a, %b
  %n = and i64 %d, %mask
  %r = xor i64 %n, %b
  store i64 %mask, ptr %out
  ret i64 %r
}

; A noundef mask needs no new freeze.
define i64 @defined_mask(i64 %a, i64 %b, i64 noundef %mask) #0 {
  %d = xor i64 %a, %b
  %n = and i64 %d, %mask
  %r = xor i64 %n, %b
  ret i64 %r
}

; Keep the existing observation, including another reader, at its definition.
define i32 @frozen_mask(i32 %a, i32 %b, i32 %mask, ptr %out) #0 {
  %f = freeze i32 %mask
  store i32 %f, ptr %out
  %d = xor i32 %a, %b
  %n = and i32 %d, %f
  %r = xor i32 %n, %b
  ret i32 %r
}

; Undef and poison are immediate candidates, not parallel bit choices.
define i64 @poison_mask(i64 %a, i64 %b) #0 {
  %d = xor i64 %a, %b
  %n = and i64 %d, poison
  %r = xor i64 %n, %b
  ret i64 %r
}

attributes #0 = { "target-features"="+bmi" }
