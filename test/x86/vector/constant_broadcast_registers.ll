target triple = "x86_64-unknown-linux-gnu"

define void @ymm1_period_32(ptr %out) "target-cpu"="znver5" {
  call void asm sideeffect "vmovups $0, ($1)", "{ymm1},r,~{memory}"(<4 x i64> <i64 12884901891, i64 12884901891, i64 12884901891, i64 12884901891>, ptr %out)
  ret void
}

define void @ymm1_period_64(ptr %out) "target-cpu"="znver5" {
  call void asm sideeffect "vmovups $0, ($1)", "{ymm1},r,~{memory}"(<4 x i64> <i64 4294967299, i64 4294967299, i64 4294967299, i64 4294967299>, ptr %out)
  ret void
}

define void @ymm1_period_128(ptr %out) "target-cpu"="znver5" {
  call void asm sideeffect "vmovups $0, ($1)", "{ymm1},r,~{memory}"(<4 x i64> <i64 1, i64 0, i64 1, i64 0>, ptr %out)
  ret void
}

define void @ymm17_period_32(ptr %out) "target-cpu"="znver5" {
  call void asm sideeffect "vmovups $0, ($1)", "{ymm17},r,~{memory}"(<4 x i64> <i64 12884901891, i64 12884901891, i64 12884901891, i64 12884901891>, ptr %out)
  ret void
}

define void @ymm17_period_64(ptr %out) "target-cpu"="znver5" {
  call void asm sideeffect "vmovups $0, ($1)", "{ymm17},r,~{memory}"(<4 x i64> <i64 4294967299, i64 4294967299, i64 4294967299, i64 4294967299>, ptr %out)
  ret void
}

define void @ymm17_period_128(ptr %out) "target-cpu"="znver5" {
  call void asm sideeffect "vmovups $0, ($1)", "{ymm17},r,~{memory}"(<4 x i64> <i64 1, i64 0, i64 1, i64 0>, ptr %out)
  ret void
}

define void @zmm1_period_32(ptr %out) "target-cpu"="znver5" "min-legal-vector-width"="512" {
  call void asm sideeffect "vmovups $0, ($1)", "{zmm1},r,~{memory}"(<8 x i64> <i64 12884901891, i64 12884901891, i64 12884901891, i64 12884901891, i64 12884901891, i64 12884901891, i64 12884901891, i64 12884901891>, ptr %out)
  ret void
}

define void @zmm1_period_64(ptr %out) "target-cpu"="znver5" "min-legal-vector-width"="512" {
  call void asm sideeffect "vmovups $0, ($1)", "{zmm1},r,~{memory}"(<8 x i64> <i64 4294967299, i64 4294967299, i64 4294967299, i64 4294967299, i64 4294967299, i64 4294967299, i64 4294967299, i64 4294967299>, ptr %out)
  ret void
}

define void @zmm1_period_128(ptr %out) "target-cpu"="znver5" "min-legal-vector-width"="512" {
  call void asm sideeffect "vmovups $0, ($1)", "{zmm1},r,~{memory}"(<8 x i64> <i64 1, i64 0, i64 1, i64 0, i64 1, i64 0, i64 1, i64 0>, ptr %out)
  ret void
}

define void @zmm17_period_32(ptr %out) "target-cpu"="znver5" "min-legal-vector-width"="512" {
  call void asm sideeffect "vmovups $0, ($1)", "{zmm17},r,~{memory}"(<8 x i64> <i64 12884901891, i64 12884901891, i64 12884901891, i64 12884901891, i64 12884901891, i64 12884901891, i64 12884901891, i64 12884901891>, ptr %out)
  ret void
}

define void @zmm17_period_64(ptr %out) "target-cpu"="znver5" "min-legal-vector-width"="512" {
  call void asm sideeffect "vmovups $0, ($1)", "{zmm17},r,~{memory}"(<8 x i64> <i64 4294967299, i64 4294967299, i64 4294967299, i64 4294967299, i64 4294967299, i64 4294967299, i64 4294967299, i64 4294967299>, ptr %out)
  ret void
}

define void @zmm17_period_128(ptr %out) "target-cpu"="znver5" "min-legal-vector-width"="512" {
  call void asm sideeffect "vmovups $0, ($1)", "{zmm17},r,~{memory}"(<8 x i64> <i64 1, i64 0, i64 1, i64 0, i64 1, i64 0, i64 1, i64 0>, ptr %out)
  ret void
}
