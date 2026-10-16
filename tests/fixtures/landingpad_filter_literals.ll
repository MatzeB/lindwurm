@typeinfo = external global i8
declare void @callee()
declare i32 @personality(...)
define void @f() personality ptr @personality {
entry:
  invoke void @callee() to label %normal unwind label %exception
normal:
  ret void
exception:
  %lp = landingpad { i1, i32 }
      filter [0 x i1] zeroinitializer
      filter [1 x i128] [i128 1]
      filter [1 x { i32 }] [{ i32 } { i32 3 }]
      filter [2 x ptr] [ptr undef, ptr poison]
      filter [1 x ptr] [ptr @typeinfo]
  resume { i1, i32 } %lp
}
