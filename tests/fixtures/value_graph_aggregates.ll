@zero = global [4 x i32] zeroinitializer
@ints = global [3 x i32] [i32 1, i32 2, i32 3]
@ptrs = global [2 x ptr] [ptr @target, ptr null]
@nested = global [2 x [2 x i8]] [[2 x i8] [i8 97, i8 98], [2 x i8] zeroinitializer]
@record = global { i32, ptr } { i32 7, ptr @target }
@empty = global {} {}
declare void @target()
declare void @other()
