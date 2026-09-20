; nuw and nsw on the instructions that take them, in either order, and the
; getelementptr flags. `inbounds` says `nusw` too, so it is printed alone.
define i32 @arithmetic(i32 %a, i32 %b) {
  %add = add nuw nsw i32 %a, %b
  %sub = sub nsw nuw i32 %add, %b
  %mul = mul nsw i32 %sub, %a
  %shl = shl nuw i32 %mul, 3
  %plain = add i32 %shl, 1
  ret i32 %plain
}

define i32 @truncate(i64 %a) {
  %both = trunc nuw nsw i64 %a to i32
  %signed = trunc nsw i64 %a to i32
  %unsigned = trunc nuw i64 %a to i32
  %plain = trunc i64 %a to i32
  %x = add i32 %both, %signed
  %y = add i32 %unsigned, %plain
  %z = add i32 %x, %y
  ret i32 %z
}

define ptr @address(ptr %p) {
  %a = getelementptr inbounds nuw i8, ptr %p, i64 1
  %b = getelementptr nusw nuw i8, ptr %a, i64 1
  %c = getelementptr nuw i8, ptr %b, i64 1
  %d = getelementptr nusw i8, ptr %c, i64 1
  %e = getelementptr nusw inbounds i8, ptr %d, i64 1
  ret ptr %e
}
