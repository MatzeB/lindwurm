; A pointer plus a constant used by several memory accesses becomes their
; displacement, 16(%rdi), rather than a LEA in a register of its own; the
; a pointer also passed as a value is protected and reused by its store.

declare void @use(ptr)

define void @load_multiply_store(ptr %p, i32 %x) {
  %a = getelementptr inbounds i8, ptr %p, i64 16
  %v = load i32, ptr %a
  %n = mul i32 %v, %x
  store i32 %n, ptr %a
  ret void
}

define void @also_passed(ptr %p) {
  %a = getelementptr inbounds i8, ptr %p, i64 16
  store i32 1, ptr %a
  call void @use(ptr %a)
  ret void
}
