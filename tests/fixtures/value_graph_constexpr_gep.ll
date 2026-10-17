@array = global [4 x i32] zeroinitializer
@other = global [4 x i32] zeroinitializer
@ptr = global ptr getelementptr inbounds ([4 x i32], ptr @array, i64 0, i64 2)
@nested = global ptr getelementptr nuw (i8, ptr getelementptr inbounds ([4 x i32], ptr @array, i64 0, i64 1), i64 3)
@range = global ptr getelementptr inbounds inrange(-8, 16) ([4 x i32], ptr @array, i64 0, i64 2)
@wrap = global ptr getelementptr nusw nuw (i8, ptr @array, i64 3)
