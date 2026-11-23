@vt = constant { [7 x ptr] } { [7 x ptr] [ptr null, ptr null, ptr null, ptr null, ptr null, ptr null, ptr null] }

define void @store_vtable(ptr %p) {
  store ptr getelementptr inbounds nuw inrange(-16, 40) (i8, ptr @vt, i64 16), ptr %p, align 8
  ret void
}

define ptr @typed(ptr %p) {
  store ptr getelementptr inbounds inrange(0, 16) ({ [7 x ptr] }, ptr @vt, i32 0, i32 0, i32 2), ptr %p, align 8
  ret ptr getelementptr inbounds (i8, ptr @vt, i64 8)
}
