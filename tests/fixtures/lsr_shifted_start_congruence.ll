; Reduced from MallocBench cfrac pcmp. A promised original counter coexists
; with a plain address counter whose initial scale is emitted as a shift.
define i64 @compare_words(ptr %a, ptr %b, i16 %n) {
entry:
  %base = getelementptr i8, ptr %a, i64 8
  %wide = zext i16 %n to i64
  %end = getelementptr i16, ptr %base, i64 %wide
  %scale = shl nuw nsw i64 %wide, 1
  %start = add nuw nsw i64 %scale, 8
  br label %loop
loop:
  %p = phi ptr [%end, %entry], [%previous, %loop]
  %offset = phi i64 [%start, %entry], [%next, %loop]
  %previous = getelementptr i8, ptr %p, i64 -2
  %x = load i16, ptr %previous, align 2
  %next = add nsw i64 %offset, -2
  %other = getelementptr i8, ptr %b, i64 %next
  %y = load i16, ptr %other, align 2
  %equal = icmp eq i16 %x, %y
  %more = icmp samesign ugt i64 %offset, 10
  %again = and i1 %more, %equal
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %offset
}
