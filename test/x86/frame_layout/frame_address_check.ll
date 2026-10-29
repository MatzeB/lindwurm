; Named checks of frame_address.ll: the frame address is aligned, above the
; function's locals and below its caller's, its record links to the
; caller's frame, and unwinding counts one frame for it.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

declare i32 @puts(ptr)
declare i32 @_Unwind_Backtrace(ptr, ptr)
declare ptr @current_frame()
declare ptr @frame_above_local(ptr)
declare ptr @caller_frame(ptr)
declare i32 @through_frame(ptr)

@aligned_name = private constant [8 x i8] c"aligned\00"
@above_local_name = private constant [12 x i8] c"above_local\00"
@below_caller_name = private constant [13 x i8] c"below_caller\00"
@link_name = private constant [5 x i8] c"link\00"
@unwind_name = private constant [7 x i8] c"unwind\00"

define i32 @check(ptr %name, i1 %ok, i32 %failures) uwtable {
  br i1 %ok, label %pass, label %fail
fail:
  %unused = call i32 @puts(ptr %name)
  %next = add i32 %failures, 1
  ret i32 %next
pass:
  ret i32 %failures
}

define i32 @count_frame(ptr %context, ptr %count) uwtable {
  %old = load i32, ptr %count, align 4
  %new = add i32 %old, 1
  store i32 %new, ptr %count, align 4
  ret i32 0
}

define i32 @depth() uwtable {
  %count = alloca i32, align 4
  store i32 0, ptr %count, align 4
  %reason = call i32 @_Unwind_Backtrace(ptr @count_frame, ptr %count)
  %frames = load i32, ptr %count, align 4
  ret i32 %frames
}

define i32 @main() uwtable {
  %mine = alloca i32, align 4
  store volatile i32 0, ptr %mine, align 4
  %frame = call ptr @current_frame()
  %bits = ptrtoint ptr %frame to i64
  %low = and i64 %bits, 15
  %c0 = icmp eq i64 %low, 0
  %f0 = call i32 @check(ptr @aligned_name, i1 %c0, i32 0)

  %local_slot = alloca ptr, align 8
  %own = call ptr @frame_above_local(ptr %local_slot)
  %local = load ptr, ptr %local_slot, align 8
  %c1 = icmp ult ptr %local, %own
  %f1 = call i32 @check(ptr @above_local_name, i1 %c1, i32 %f0)
  %c2 = icmp ult ptr %own, %mine
  %f2 = call i32 @check(ptr @below_caller_name, i1 %c2, i32 %f1)

  %link_slot = alloca ptr, align 8
  %outer = call ptr @caller_frame(ptr %link_slot)
  %link = load ptr, ptr %link_slot, align 8
  %c3 = icmp eq ptr %link, %outer
  %f3 = call i32 @check(ptr @link_name, i1 %c3, i32 %f2)

  %direct = call i32 @depth()
  %through = call i32 @through_frame(ptr @depth)
  %expected = add i32 %direct, 1
  %c4 = icmp eq i32 %through, %expected
  %f4 = call i32 @check(ptr @unwind_name, i1 %c4, i32 %f3)
  ret i32 %f4
}
