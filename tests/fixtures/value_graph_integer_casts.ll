define i32 @integer_casts(i64 %a, i8 %small, <2 x i64> %wide) {
entry:
  %both = trunc nuw nsw i64 %a to i32
  %signed = trunc nsw i64 %a to i32
  %extended = zext nneg i8 %small to i32
  %negative = sext i8 %small to i32
  %vector = trunc <2 x i64> %wide to <2 x i32>
  %sum = add i32 %both, %extended
  %result = add i32 %sum, %negative
  ret i32 %result
}
define ptr addrspace(1) @pointer_cast(ptr %p) {
entry:
  %cast = addrspacecast nonnull ptr %p to ptr addrspace(1)
  ret ptr addrspace(1) %cast
}
