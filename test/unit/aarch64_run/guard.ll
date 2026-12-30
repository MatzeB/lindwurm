target triple = "aarch64-unknown-linux-gnu"

declare void @visit(ptr, i32)

; Exercise the slot at a far offset and a variable allocation.
define void @protected(i64 %n, i32 %change) sspstrong {
  %a = alloca [40000 x i8], align 8
  %b = alloca i8, i64 %n, align 16
  call void @visit(ptr %a, i32 0)
  call void @visit(ptr %b, i32 %change)
  ret void
}
