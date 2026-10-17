%Leaf = type { i8, [4 x <3 x i16>] }
%Outer = type { i32, %Leaf }
%Opaque = type opaque
@storage = global [2 x %Outer] zeroinitializer
@field = global ptr getelementptr ([2 x %Outer], ptr @storage, i64 -1, i64 1, i32 1, i32 1, i64 11, i64 2)
@empty = global ptr getelementptr (%Outer, ptr null)
define ptr @f(ptr %base, i64 %index) {
entry:
  %result = getelementptr [2 x %Outer], ptr %base, i64 %index, i64 1, i32 1, i32 1, i64 -3, i64 2
  ret ptr %result
}
