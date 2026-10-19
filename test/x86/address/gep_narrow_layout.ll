; The high pointer bits survive carry, borrow and scaled-index overflow.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64:64:32-p256:64:64:64:24-p257:64:64:64:8-p258:64:64:64:48-i64:64"

define ptr @index32(ptr %p, i64 %i) {
  %q = getelementptr i32, ptr %p, i64 %i
  ret ptr %q
}

define ptr @index32_signed(ptr %p, i8 %i) {
  %q = getelementptr i32, ptr %p, i8 %i
  ret ptr %q
}

define ptr @index32_constant(ptr %p) {
  %q = getelementptr i8, ptr %p, i64 4294967295
  ret ptr %q
}

define ptr @index32_chain(ptr %p, i32 %i, i32 %j) {
  %q = getelementptr [3 x i32], ptr %p, i32 %i, i32 %j
  ret ptr %q
}

define ptr @index32_loop(ptr %p, i32 %count) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %loop]
  %address = phi ptr [%p, %entry], [%q, %loop]
  %q = getelementptr i8, ptr %address, i64 1
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, %count
  br i1 %more, label %loop, label %exit
exit:
  ret ptr %q
}

define ptr @index32_symbolic() {
  ret ptr getelementptr (i32, ptr inttoptr (i64 1311768469162688511 to ptr), i64 ptrtoint (ptr inttoptr (i64 1 to ptr) to i64))
}

define ptr addrspace(256) @index24(ptr addrspace(256) %p, i64 %i) {
  %q = getelementptr i32, ptr addrspace(256) %p, i64 %i
  ret ptr addrspace(256) %q
}

define ptr addrspace(257) @index8(ptr addrspace(257) %p, i64 %i) {
  %q = getelementptr i32, ptr addrspace(257) %p, i64 %i
  ret ptr addrspace(257) %q
}

define ptr addrspace(258) @index48(ptr addrspace(258) %p, i64 %i) {
  %q = getelementptr i32, ptr addrspace(258) %p, i64 %i
  ret ptr addrspace(258) %q
}

define i32 @index32_memory(ptr %p, i64 %i, i32 %value) {
  %q = getelementptr i32, ptr %p, i64 %i
  store i32 %value, ptr %q
  %v = load i32, ptr %q
  ret i32 %v
}

; Segment prefixes must survive the integer reconstruction of the offset.
define i32 @index24_memory(ptr addrspace(256) %p, i64 %i) {
  %q = getelementptr i32, ptr addrspace(256) %p, i64 %i
  %v = load i32, ptr addrspace(256) %q
  ret i32 %v
}
define void @index8_memory(ptr addrspace(257) %p, i64 %i, i32 %v) {
  %q = getelementptr i32, ptr addrspace(257) %p, i64 %i
  store i32 %v, ptr addrspace(257) %q
  ret void
}
define i32 @index48_memory(ptr addrspace(258) %p, i64 %i) {
  %q = getelementptr i32, ptr addrspace(258) %p, i64 %i
  %v = load i32, ptr addrspace(258) %q
  ret i32 %v
}
