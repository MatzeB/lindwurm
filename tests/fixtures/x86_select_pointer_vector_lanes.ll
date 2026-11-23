@table = global [4096 x i8] zeroinitializer

define ptr @lane() {
  %p = extractelement <4 x ptr> <ptr getelementptr inbounds nuw (i8, ptr @table, i64 1024), ptr @table, ptr getelementptr inbounds nuw (i8, ptr @table, i64 2048), ptr getelementptr inbounds nuw (i8, ptr @table, i64 3072)>, i32 2
  ret ptr %p
}

define void @store_lanes(ptr %p) {
  store <2 x ptr> <ptr getelementptr (i8, ptr @table, i64 8), ptr getelementptr (i8, ptr @table, i64 16)>, ptr %p, align 16
  ret void
}
