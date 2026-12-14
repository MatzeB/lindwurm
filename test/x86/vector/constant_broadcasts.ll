target triple = "x86_64-unknown-linux-gnu"

define void @ymm_splat(ptr %out) "target-cpu"="haswell" {
  store <8 x i32> <i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37>, ptr %out, align 1
  ret void
}

define void @ymm_period(ptr %out) "target-cpu"="haswell" {
  store <4 x i64> <i64 1, i64 0, i64 1, i64 0>, ptr %out, align 1
  ret void
}

define void @zmm_period(ptr %out) "target-cpu"="skylake-avx512" {
  store <8 x i64> <i64 1, i64 0, i64 1, i64 0, i64 1, i64 0, i64 1, i64 0>, ptr %out, align 1
  ret void
}

define void @zmm_splat64(ptr %out) "target-cpu"="znver5" {
  store <8 x i64> <i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807>, ptr %out, align 1
  ret void
}

define void @nonrepeating(ptr %out) "target-cpu"="znver5" {
  store <8 x i64> <i64 3, i64 0, i64 5, i64 0, i64 3, i64 1, i64 5, i64 0>, ptr %out, align 1
  ret void
}

define void @add_vex(ptr %in, ptr %out) "target-cpu"="haswell" "min-legal-vector-width"="512" {
  %x = load volatile <8 x i32>, ptr %in, align 1
  %y = add <8 x i32> %x, <i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37>
  store <8 x i32> %y, ptr %out, align 1
  ret void
}

define void @add_evex(ptr %in, ptr %out) "target-cpu"="znver5" "min-legal-vector-width"="512" {
  %x = load volatile <16 x i32>, ptr %in, align 1
  %y = add <16 x i32> %x, <i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37, i32 -37>
  store <16 x i32> %y, ptr %out, align 1
  ret void
}
