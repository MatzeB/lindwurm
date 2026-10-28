target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare i1 @stack_empty()
declare x86_fp80 @llvm.sin.f80(x86_fp80)
declare x86_fp80 @llvm.fma.f80(x86_fp80, x86_fp80, x86_fp80)

define x86_fp80 @identity80(x86_fp80 %x) {
  ret x86_fp80 %x
}
define x86_fp80 @sum80(x86_fp80 %x, x86_fp80 %y) {
  %sum = fadd x86_fp80 %x, %y
  ret x86_fp80 %sum
}
define x86_fp80 @calls80(x86_fp80 %x) {
  %empty = call i1 @stack_empty()
  %value = call x86_fp80 @identity80(x86_fp80 %x)
  %one = select i1 %empty, x86_fp80 0xK3FFF8000000000000000, x86_fp80 0xK00000000000000000000
  %sum = fadd x86_fp80 %value, %one
  ret x86_fp80 %sum
}
define {x86_fp80, x86_fp80} @pair80(x86_fp80 %x, x86_fp80 %y) {
  %a = insertvalue {x86_fp80, x86_fp80} poison, x86_fp80 %x, 0
  %b = insertvalue {x86_fp80, x86_fp80} %a, x86_fp80 %y, 1
  ret {x86_fp80, x86_fp80} %b
}
define {double, double, double, double} @quad80(double %a, double %b, double %c, double %d) {
  %x = insertvalue {double, double, double, double} poison, double %a, 0
  %y = insertvalue {double, double, double, double} %x, double %b, 1
  %z = insertvalue {double, double, double, double} %y, double %c, 2
  %w = insertvalue {double, double, double, double} %z, double %d, 3
  ret {double, double, double, double} %w
}
define {x86_fp80, x86_fp80, x86_fp80} @memory80(x86_fp80 %x) {
  %one = fadd x86_fp80 %x, 0xK3FFF8000000000000000
  %two = fadd x86_fp80 %one, 0xK3FFF8000000000000000
  %a = insertvalue {x86_fp80, x86_fp80, x86_fp80} poison, x86_fp80 %x, 0
  %b = insertvalue {x86_fp80, x86_fp80, x86_fp80} %a, x86_fp80 %one, 1
  %c = insertvalue {x86_fp80, x86_fp80, x86_fp80} %b, x86_fp80 %two, 2
  ret {x86_fp80, x86_fp80, x86_fp80} %c
}
define double @sine80(double %x) {
  %extended = fpext double %x to x86_fp80
  %result = call x86_fp80 @llvm.sin.f80(x86_fp80 %extended)
  %double = fptrunc x86_fp80 %result to double
  ret double %double
}
define x86_fp80 @fused80(x86_fp80 %a, x86_fp80 %b, x86_fp80 %c) {
  %result = call x86_fp80 @llvm.fma.f80(x86_fp80 %a, x86_fp80 %b, x86_fp80 %c)
  ret x86_fp80 %result
}
define x86_fp80 @remainder80(x86_fp80 %a, x86_fp80 %b) {
  %result = frem x86_fp80 %a, %b
  ret x86_fp80 %result
}
define x86_fp80 @mixed80(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, x86_fp80 %x, i32 %tag, x86_fp80 %y) {
  %integer = sitofp i64 %g to x86_fp80
  %tagfp = sitofp i32 %tag to x86_fp80
  %sum = fadd x86_fp80 %x, %y
  %sum2 = fadd x86_fp80 %sum, %integer
  %sum3 = fadd x86_fp80 %sum2, %tagfp
  ret x86_fp80 %sum3
}

declare void @llvm.va_start(ptr)
declare void @llvm.va_end(ptr)
define weak x86_fp80 @variadic80(i32 %marker, ...) {
  %va = alloca [24 x i8], align 8
  call void @llvm.va_start(ptr %va)
  %x = va_arg ptr %va, x86_fp80
  %y = va_arg ptr %va, x86_fp80
  call void @llvm.va_end(ptr %va)
  %sum = fadd x86_fp80 %x, %y
  ret x86_fp80 %sum
}

@_ZTIi = external constant ptr
declare i32 @__gxx_personality_v0(...)
declare ptr @__cxa_allocate_exception(i64)
declare void @__cxa_throw(ptr, ptr, ptr) noreturn
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()

define x86_fp80 @maybe80(i1 %throw, x86_fp80 %x) uwtable {
  br i1 %throw, label %bad, label %good
good:
  ret x86_fp80 %x
bad:
  %exception = call ptr @__cxa_allocate_exception(i64 4)
  store i32 42, ptr %exception
  call void @__cxa_throw(ptr %exception, ptr @_ZTIi, ptr null)
  unreachable
}
define i32 @invoke_check80(i1 %throw) uwtable personality ptr @__gxx_personality_v0 {
  %value = invoke x86_fp80 @maybe80(i1 %throw, x86_fp80 0xK403E8000000000000001)
      to label %normal unwind label %caught
normal:
  %ok = fcmp oeq x86_fp80 %value, 0xK403E8000000000000001
  %empty = call i1 @stack_empty()
  %both = and i1 %ok, %empty
  %result = select i1 %both, i32 0, i32 1
  ret i32 %result
caught:
  %pad = landingpad {ptr, i32} catch ptr @_ZTIi
  %exception = extractvalue {ptr, i32} %pad, 0
  %object = call ptr @__cxa_begin_catch(ptr %exception)
  %integer = load i32, ptr %object
  call void @__cxa_end_catch()
  %right = icmp eq i32 %integer, 42
  %stack = call i1 @stack_empty()
  %valid = and i1 %right, %stack
  %error = select i1 %valid, i32 0, i32 1
  ret i32 %error
}

define {x86_fp80, x86_fp80} @invoke_pair80(x86_fp80 %x, x86_fp80 %y) personality ptr @__gxx_personality_v0 {
  %pair = invoke {x86_fp80, x86_fp80} @pair80(x86_fp80 %x, x86_fp80 %y)
      to label %normal unwind label %caught
normal:
  ret {x86_fp80, x86_fp80} %pair
caught:
  %pad = landingpad {ptr, i32} cleanup
  ret {x86_fp80, x86_fp80} zeroinitializer
}
define x86_fp80 @invoke_phi80(i1 %call, x86_fp80 %x) personality ptr @__gxx_personality_v0 {
entry:
  br i1 %call, label %invoke, label %join
invoke:
  %result = invoke x86_fp80 @identity80(x86_fp80 %x)
      to label %join unwind label %caught
join:
  %value = phi x86_fp80 [%result, %invoke], [%x, %entry]
  ret x86_fp80 %value
caught:
  %pad = landingpad {ptr, i32} cleanup
  ret x86_fp80 0xK00000000000000000000
}

define i1 @discard80(x86_fp80 %x) {
  %ignored = call x86_fp80 @identity80(x86_fp80 %x)
  %empty = call i1 @stack_empty()
  ret i1 %empty
}

; Finish the integer conversion before filling the native return stack.
define {x86_fp80, i64} @mixed_return80(x86_fp80 %x) {
  %integer = fptosi x86_fp80 %x to i64
  %a = insertvalue {x86_fp80, i64} poison, x86_fp80 %x, 0
  %b = insertvalue {x86_fp80, i64} %a, i64 %integer, 1
  ret {x86_fp80, i64} %b
}
; Read-only calls may be reordered, but each must drain its native result.
declare x86_fp80 @sinl(x86_fp80) memory(none) nounwind
define x86_fp80 @independent_calls80(x86_fp80 %x) {
  %a = call x86_fp80 @sinl(x86_fp80 %x)
  %b = call x86_fp80 @sinl(x86_fp80 0xK00000000000000000000)
  %sum = fadd x86_fp80 %a, %b
  ret x86_fp80 %sum
}
