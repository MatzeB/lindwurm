%S = type { i32, i64 }
@g = global %S zeroinitializer
@a = global <2 x ptr> getelementptr (%S, ptr @g, i64 0, <2 x i32> add (<2 x i32> zeroinitializer, <2 x i32> <i32 1, i32 1>))
@b = global <2 x ptr> getelementptr (%S, ptr @g, i64 0, <2 x i32> trunc (<2 x i65> <i65 4294967297, i65 4294967297> to <2 x i32>))
@c = global <2 x ptr> getelementptr (%S, ptr @g, i64 0, <2 x i32> shufflevector (<2 x i32> <i32 0, i32 1>, <2 x i32> poison, <2 x i32> <i32 1, i32 1>))
define <2 x ptr> @f(ptr %p) {
entry:
  %r = getelementptr %S, ptr %p, i64 0, <2 x i32> insertelement (<2 x i32> <i32 1, i32 0>, i32 1, i8 1)
  ret <2 x ptr> %r
}
