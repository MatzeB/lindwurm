define <2 x ptr> @vector_gep(ptr %p, <2 x ptr> %ps, <2 x i64> %is) {
entry:
  %from_indices = getelementptr i32, ptr %p, <2 x i64> %is
  %from_base = getelementptr i8, <2 x ptr> %from_indices, i64 1
  %both = getelementptr inbounds i16, <2 x ptr> %ps, <2 x i64> <i64 1, i64 2>
  ret <2 x ptr> %both
}
