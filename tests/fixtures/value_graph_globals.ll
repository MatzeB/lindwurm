@count = global i32 7, align 4
@flag = constant i1 true
@forward = global ptr @target
@copy = global ptr @later_global
@later_global = global ptr null
@external = external global i32
declare void @target()
define i32 @read() {
entry:
  %value = load i32, ptr @count, align 4
  ret i32 %value
}
