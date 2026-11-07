target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"

define i64 @mask33(i64 %x) #0 {
  %r = and i64 %x, 8589934591
  ret i64 %r
}

define i64 @mask51(i64 %x) #0 {
  %r = and i64 %x, 2251799813685247
  ret i64 %r
}

define i64 @mask63(i64 %x) #0 {
  %r = and i64 %x, 9223372036854775807
  ret i64 %r
}

define i64 @mask32(i64 %x) #0 {
  %r = and i64 %x, 4294967295
  ret i64 %r
}

define i64 @mask_gap(i64 %x) #0 {
  %r = and i64 %x, 2251799813685245
  ret i64 %r
}

define i64 @mask_no_bmi2(i64 %x) #1 {
  %r = and i64 %x, 2251799813685247
  ret i64 %r
}

define i64 @mask51_load(ptr %p) #0 {
  %x = load volatile i64, ptr %p, align 1
  %r = and i64 %x, 2251799813685247
  ret i64 %r
}

define i64 @mask51_shared(i64 %x, ptr %p) #0 {
  %r = and i64 %x, 2251799813685247
  store i64 2251799813685247, ptr %p, align 1
  ret i64 %r
}

define i1 @mask51_zero(i64 %x) #0 {
  %r = and i64 %x, 2251799813685247
  %zero = icmp eq i64 %r, 0
  ret i1 %zero
}

attributes #0 = { "target-features"="+bmi2" }
attributes #1 = { "target-features"="-bmi2" }
