declare void @llvm.assume(i1)
declare void @other(i1)
define void @f(ptr %p, ptr %q, i64 %alignment, i32 %offset, i1 %condition) {
entry:
  call void @llvm.assume(i1 %condition) [ "align"(ptr %p, i64 %alignment, i32 %offset), "separate_storage"(ptr %p, ptr %q), "nonnull"(ptr %p), "dereferenceable"(ptr %p, i128 1208925819614629174706176), "nofree"(ptr %q), "cold"(), "memory"(ptr %p, i64 0), "captures"(ptr %p, i8 0), "range"(i32 %offset), "byval"(ptr %p), "no-nans-fp-math"(), "ignore"(i64 %alignment, i1 %condition), "align"(ptr %q, i8 3) ], !annotation !0
  ret void
}
!0 = !{!"keep"}
