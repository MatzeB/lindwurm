define ptr @element(ptr %base, i64 %index) {
entry:
  %row = getelementptr inbounds [4 x i32], ptr %base, i64 0, i64 %index
  %same = getelementptr i32, ptr %row, i32 0
  ret ptr %same
}
