declare void @take(ptr inalloca(i8))
declare void @plain(ptr)
declare ptr @id(ptr returned)
declare ptr @unknown(ptr)
define void @f(i64 %i) {
entry:
  %frame = alloca inalloca i8
  %ordinary = alloca i8
  %edge = getelementptr inbounds i8, ptr %frame, i64 %i
  %cast = bitcast ptr %edge to ptr
  %back = call ptr @id(ptr %cast)
  call void @take(ptr %back)
  %barrier = getelementptr i8, ptr %ordinary, i64 0
  call void @take(ptr %barrier)
  %unknown_return = call ptr @unknown(ptr %ordinary)
  call void @take(ptr %unknown_return)
  call void @plain(ptr %ordinary)
  ret void
  uselistorder ptr %ordinary, { 2, 1, 0 }
}
