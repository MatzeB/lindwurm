target triple = "x86_64-unknown-linux-gnu"

define i64 @scale_skylake(i64 %base, i64 %index) #0 {
  %scaled = shl i64 %index, 2
  %sum = add i64 %base, %scaled
  %result = add i64 %sum, 42
  ret i64 %result
}

define i32 @scale_haswell(i32 %base, i32 %index) #1 {
  %scaled = shl i32 %index, 2
  %sum = add i32 %base, %scaled
  %result = add i32 %sum, -17
  ret i32 %result
}

define i64 @scale_v3(i64 %base, i64 %index) #2 {
  %scaled = shl i64 %index, 2
  %sum = add i64 %base, %scaled
  %result = add i64 %sum, 7
  ret i64 %result
}

define i64 @scale_zen4(i64 %base, i64 %index) #3 {
  %scaled = shl i64 %index, 2
  %sum = add i64 %base, %scaled
  %result = add i64 %sum, 42
  ret i64 %result
}

define i64 @scale_zen5(i64 %base, i64 %index) #4 {
  %scaled = shl i64 %index, 2
  %sum = add i64 %base, %scaled
  %result = add i64 %sum, 42
  ret i64 %result
}

attributes #0 = { "target-cpu"="haswell" "tune-cpu"="skylake" }
attributes #1 = { "target-cpu"="haswell" }
attributes #2 = { "target-cpu"="x86-64-v3" }
attributes #3 = { "target-cpu"="haswell" "tune-cpu"="znver4" }
attributes #4 = { "target-cpu"="haswell" "tune-cpu"="znver5" }
