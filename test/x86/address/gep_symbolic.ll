; Symbolic indices remain constants until MIR can expose casts and scales.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64"

@address_object = dso_local global [64 x i8] zeroinitializer

define ptr @symbolic_scaled() {
  ret ptr getelementptr (i32, ptr null, i64 ptrtoint (ptr @address_object to i64))
}

define ptr @symbolic_narrow() {
  ret ptr getelementptr (i32, ptr null, i32 trunc (i64 ptrtoint (ptr @address_object to i64) to i32))
}

define ptr @symbolic_nested() {
  ret ptr getelementptr (i8, ptr getelementptr (i8, ptr null, i64 ptrtoint (ptr @address_object to i64)), i64 12)
}

define ptr @symbolic_phi(i1 %choose) {
entry:
  br i1 %choose, label %a, label %b
a:
  br label %join
b:
  br label %join
join:
  %p = phi ptr [getelementptr (i8, ptr null, i64 ptrtoint (ptr @address_object to i64)), %a], [getelementptr (i32, ptr null, i64 ptrtoint (ptr @address_object to i64)), %b]
  ret ptr %p
}

define ptr @symbolic_loop(i32 %count) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %loop]
  %p = phi ptr [getelementptr (i8, ptr null, i64 ptrtoint (ptr @address_object to i64)), %entry], [%q, %loop]
  %q = getelementptr i8, ptr %p, i64 1
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, %count
  br i1 %more, label %loop, label %exit
exit:
  ret ptr %q
}

define ptr @symbolic_segment_cast() {
  ret ptr getelementptr (i8, ptr null, i64 ptrtoint (ptr addrspacecast (ptr addrspace(256) inttoptr (i64 1234 to ptr addrspace(256)) to ptr) to i64))
}
