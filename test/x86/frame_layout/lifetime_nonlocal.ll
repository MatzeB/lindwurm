target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"

@context = internal global [512 x i8] zeroinitializer, align 16

declare i32 @_setjmp(ptr) #0
declare void @longjmp(ptr, i32) noreturn
declare void @llvm.lifetime.start.p0(ptr)
declare void @llvm.lifetime.end.p0(ptr)
declare i64 @fill_and_read(ptr, i64)
declare void @throw_if(ptr, i1)
declare i32 @__gxx_personality_v0(...)
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()

; The callee's declaration makes the call return twice: its abnormal edges
; tell frame coloring what the second return reaches.
define i32 @resume_direct() {
entry:
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  %r = call i32 @_setjmp(ptr @context)
  %first = icmp eq i32 %r, 0
  br i1 %first, label %initial, label %resumed
initial:
  call void @llvm.lifetime.start.p0(ptr %a)
  %av = call i64 @fill_and_read(ptr %a, i64 23)
  call void @llvm.lifetime.end.p0(ptr %a)
  call void @llvm.lifetime.start.p0(ptr %b)
  %bv = call i64 @fill_and_read(ptr %b, i64 42)
  call void @llvm.lifetime.end.p0(ptr %b)
  %sum = add i64 %av, %bv
  %code = trunc i64 %sum to i32
  call void @longjmp(ptr @context, i32 %code)
  unreachable
resumed:
  ret i32 %r
}

; An indirect callee gets its returns_twice promise from the call site.
define i32 @resume_indirect(ptr %fn) {
entry:
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  %r = call i32 %fn(ptr @context) returns_twice
  %first = icmp eq i32 %r, 0
  br i1 %first, label %initial, label %resumed
initial:
  call void @llvm.lifetime.start.p0(ptr %a)
  %av = call i64 @fill_and_read(ptr %a, i64 51)
  call void @llvm.lifetime.end.p0(ptr %a)
  call void @llvm.lifetime.start.p0(ptr %b)
  %bv = call i64 @fill_and_read(ptr %b, i64 13)
  call void @llvm.lifetime.end.p0(ptr %b)
  %sum = add i64 %av, %bv
  %code = trunc i64 %sum to i32
  call void @longjmp(ptr @context, i32 %code)
  unreachable
resumed:
  ret i32 %r
}

; a ends only on the normal edge. The landing pad still reads a after b
; has been written. The two slots cannot share even though their markers
; on the normal path are disjoint.
define i64 @one_sided_invoke(i1 %throws) personality ptr @__gxx_personality_v0 {
entry:
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(ptr %a)
  call i64 @fill_and_read(ptr %a, i64 47)
  invoke void @throw_if(ptr %a, i1 %throws) to label %normal unwind label %caught
normal:
  call void @llvm.lifetime.end.p0(ptr %a)
  call void @llvm.lifetime.start.p0(ptr %b)
  %bv = call i64 @fill_and_read(ptr %b, i64 11)
  call void @llvm.lifetime.end.p0(ptr %b)
  ret i64 %bv
caught:
  %pad = landingpad { ptr, i32 } catch ptr null
  %exception = extractvalue { ptr, i32 } %pad, 0
  call ptr @__cxa_begin_catch(ptr %exception)
  call void @llvm.lifetime.start.p0(ptr %b)
  %other = call i64 @fill_and_read(ptr %b, i64 13)
  %saved = load volatile i64, ptr %a, align 16
  call void @llvm.lifetime.end.p0(ptr %b)
  call void @__cxa_end_catch()
  %sum = add i64 %saved, %other
  ret i64 %sum
}

attributes #0 = { returns_twice }
