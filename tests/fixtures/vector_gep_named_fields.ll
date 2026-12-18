; The offset of each selected i32 is 20 plus eight times the cell index.
%Cell = type { i16, i32 }
%Row = type { i64, [7 x %Cell] }
%Grid = type { i32, %Row }

define <4 x ptr> @vector_base(<4 x ptr> %bases) #0 {
  %p = getelementptr %Grid, <4 x ptr> %bases, i64 0, i32 1, i32 1, i64 2, i32 1
  ret <4 x ptr> %p
}

define <4 x ptr> @vector_index(ptr %base, <4 x i64> %indices) #0 {
  %p = getelementptr %Grid, ptr %base, i64 0, i32 1, i32 1, <4 x i64> %indices, i32 1
  ret <4 x ptr> %p
}

declare <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr>, <4 x i1>, <4 x i32>)

define <4 x i32> @read_cells(ptr %base, <4 x i64> %indices, <4 x i1> %mask) #1 {
  %p = getelementptr %Grid, ptr %base, i64 0, i32 1, i32 1, <4 x i64> %indices, i32 1
  %v = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> align 4 %p, <4 x i1> %mask, <4 x i32> zeroinitializer)
  ret <4 x i32> %v
}

define ptr @scalar_index(ptr %base, i64 %index) #0 {
  %p = getelementptr %Grid, ptr %base, i64 0, i32 1, i32 1, i64 %index, i32 1
  ret ptr %p
}

@table = external global %Grid

define ptr @constant_index() #0 {
  ret ptr getelementptr (%Grid, ptr @table, i64 0, i32 1, i32 1, i64 3, i32 1)
}

attributes #0 = { "target-cpu"="haswell" "tune-cpu"="znver4" }
attributes #1 = { "target-cpu"="znver4" }
