; Values of which only the low bits are read, and narrow results.

; Returned as a signext i8, which the x86-64 ABI does not extend outside
; Darwin (LLVM's getTypeForExtReturn): the load may zero-extend.
define signext i8 @byte_at(ptr %p, i64 %i) {
  %a = getelementptr i8, ptr %p, i64 %i
  %v = load i8, ptr %a
  ret i8 %v
}

; The caller extends a signext i8 result itself.
define i32 @widened(ptr %p, i64 %i) {
  %v = call signext i8 @byte_at(ptr %p, i64 %i)
  %w = sext i8 %v to i32
  ret i32 %w
}

; x % 255 as a byte is x + x / 255: 255 is -1 in 8 bits.
define void @remainders(ptr %p, i32 %n) {
entry:
  %enter = icmp ugt i32 %n, 0
  br i1 %enter, label %loop, label %done

loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %r = urem i32 %i, 255
  %b = trunc i32 %r to i8
  %i.64 = zext i32 %i to i64
  %a = getelementptr i8, ptr %p, i64 %i.64
  store i8 %b, ptr %a
  %i.next = add i32 %i, 1
  %more = icmp ult i32 %i.next, %n
  br i1 %more, label %loop, label %done

done:
  ret void
}

; Multiplications whose products are read as bytes.
define i8 @times_255(i32 %x, i32 %q) {
  %m = mul nuw i32 %q, 255
  %s = sub i32 %x, %m
  %t = trunc i32 %s to i8
  ret i8 %t
}

define i8 @times_254(i32 %x, i32 %q) {
  %m = mul i32 %q, 254
  %s = add i32 %x, %m
  %t = trunc i32 %s to i8
  ret i8 %t
}

; All 16 bits are read: 255 stays.
define i16 @times_255_wide(i32 %x, i32 %q) {
  %m = mul i32 %q, 255
  %s = sub i32 %x, %m
  %t = trunc i32 %s to i16
  ret i16 %t
}
