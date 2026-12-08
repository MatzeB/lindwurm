target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @touch(ptr, ptr)
declare void @may_throw()
declare i32 @__gxx_personality_v0(...)

@data = internal global i32 0, align 4

define void @cleanup_stack_addresses(i32 %iterations) personality ptr @__gxx_personality_v0 {
entry:
  %slot = alloca i32, align 4
  %loop_slot = alloca i32, align 4
  call void @touch(ptr %slot, ptr %loop_slot)
  call void @touch(ptr @data, ptr @data)
  invoke void @may_throw() to label %normal unwind label %pad

normal:
  call void @touch(ptr %slot, ptr %slot)
  call void @touch(ptr @data, ptr @data)
  br label %loop

loop:
  %i = phi i32 [ 0, %normal ], [ %next, %loop ]
  call void @touch(ptr %loop_slot, ptr %loop_slot)
  %next = add i32 %i, 1
  %again = icmp ult i32 %next, %iterations
  br i1 %again, label %loop, label %exit

exit:
  ret void

pad:
  %exception = landingpad { ptr, i32 } cleanup
  call void @touch(ptr %slot, ptr %slot)
  call void @touch(ptr @data, ptr @data)
  resume { ptr, i32 } %exception
}
