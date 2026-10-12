define void @s32(ptr %p, i32 %v) {
  store i32 %v, ptr %p, align 4
  ret void
}

define void @s64(ptr %p, i64 %v) {
  store i64 %v, ptr %p, align 8
  ret void
}

define void @si32(ptr %p) {
  store i32 42, ptr %p, align 4
  ret void
}

; An integer narrower than its store size is stored zero-extended: a byte of
; 0 or 1 for an i1, the low 12 bits of a word for an i12.
define void @si1_compare(ptr %p, i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  store i1 %c, ptr %p, align 1
  ret void
}

define void @si1_trunc(ptr %p, i32 %a) {
  %c = trunc i32 %a to i1
  store i1 %c, ptr %p, align 1
  ret void
}

define void @si1_true(ptr %p) {
  store i1 true, ptr %p, align 1
  ret void
}

define void @si12(ptr %p, i12 %v) {
  store i12 %v, ptr %p, align 2
  ret void
}

define void @si12_minus_one(ptr %p) {
  store i12 -1, ptr %p, align 2
  ret void
}
