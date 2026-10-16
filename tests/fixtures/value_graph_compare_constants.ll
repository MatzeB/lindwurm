@left = external global i8
@right = external global i8
@integer = global i1 icmp ult (ptr @left, ptr @right)
@float = global i1 fcmp oge (double 1.000000e+00, double 2.000000e+00)
@vector = global <2 x i1> icmp eq (<2 x i32> <i32 1, i32 2>, <2 x i32> <i32 3, i32 4>)
@product = global <2 x i32> mul nsw (<2 x i32> <i32 1, i32 2>, <2 x i32> <i32 3, i32 4>)
@shift = global i32 shl nuw (i32 1, i32 2)
@cast = global i64 ptrtoint (ptr @left to i64)
