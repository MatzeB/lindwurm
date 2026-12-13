; Arguments narrower than 32 bits with `signext` or `zeroext` arrive extended,
; whatever makes the call and wherever they go: constants, constants that only
; folding gives, and values with other bits above them. The callees are in
; narrow_extensions_callee.ll, compiled by llc.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @short(i16 signext)
declare i32 @char(i8 signext)
declare i32 @unsigned(i16 zeroext)
declare i32 @bool(i1 zeroext)
declare i32 @variadic(i16 signext, ...)
declare i32 @stack(i64, i64, i64, i64, i64, i64, i7 signext)
declare i32 @mixed(i128, i8 signext, ptr byval({ i64, i64, i64 }), <4 x i32>, i8 zeroext)
declare preserve_nonecc i32 @preserve_none(ptr byval({ i64, i64, i64 }), i8 signext, i32)
declare i32 @__gxx_personality_v0(...)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
declare i32 @puts(ptr)

@short_pointer = global ptr @short
@failures = internal global i32 0

define i32 @constant() noinline {
  %r = call i32 @short(i16 signext -5)
  ret i32 %r
}

define i32 @constant_unsigned() noinline {
  %r = call i32 @unsigned(i16 zeroext -5)
  ret i32 %r
}

define i32 @folded() noinline {
  %d = sub i16 2, 7
  %r = call i32 @short(i16 signext %d)
  ret i32 %r
}

define i32 @constant_stack() noinline {
  %r = call i32 @stack(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i7 signext -5)
  ret i32 %r
}

define i32 @chosen(i32 %v) noinline {
  %c = icmp slt i32 %v, 0
  %s = select i1 %c, i16 -5, i16 -6
  %r = call i32 @short(i16 signext %s)
  ret i32 %r
}

define i32 @value(i32 %v) noinline {
  %t = trunc i32 %v to i16
  %r = call i32 @short(i16 signext %t)
  ret i32 %r
}

define i32 @value_stack(i32 %v) noinline {
  %t = trunc i32 %v to i7
  %r = call i32 @stack(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i7 signext %t)
  ret i32 %r
}

define i32 @value_variadic(i32 %v) noinline {
  %t = trunc i32 %v to i16
  %r = call i32 (i16, ...) @variadic(i16 signext %t, double 1.0)
  ret i32 %r
}

define i32 @value_pointer(i32 %v) noinline {
  %t = trunc i32 %v to i16
  %f = load ptr, ptr @short_pointer
  %r = call i32 %f(i16 signext %t)
  ret i32 %r
}

define i32 @value_mixed(i32 %v) noinline {
  %t = trunc i32 %v to i8
  %m = alloca { i64, i64, i64 }
  call void @llvm.memset.p0.i64(ptr %m, i8 0, i64 24, i1 false)
  %r = call i32 @mixed(i128 1, i8 signext %t, ptr byval({ i64, i64, i64 }) %m, <4 x i32> zeroinitializer, i8 zeroext %t)
  ret i32 %r
}

define i32 @value_preserve_none(i32 %v) noinline {
  %t = trunc i32 %v to i8
  %m = alloca { i64, i64, i64 }
  call void @llvm.memset.p0.i64(ptr %m, i8 0, i64 24, i1 false)
  %r = call preserve_nonecc i32 @preserve_none(ptr byval({ i64, i64, i64 }) %m, i8 signext %t, i32 1)
  ret i32 %r
}

define i32 @invoke_short(i32 %v) noinline personality ptr @__gxx_personality_v0 {
  %t = trunc i32 %v to i16
  %r = invoke i32 @short(i16 signext %t)
          to label %normal unwind label %pad

normal:
  ret i32 %r

pad:
  %l = landingpad { ptr, i32 }
          cleanup
  ret i32 99
}

define i32 @invoke_unsigned(i32 %v) noinline personality ptr @__gxx_personality_v0 {
  %t = trunc i32 %v to i16
  %r = invoke i32 @unsigned(i16 zeroext %t)
          to label %normal unwind label %pad

normal:
  ret i32 %r

pad:
  %l = landingpad { ptr, i32 }
          cleanup
  ret i32 99
}

define i32 @invoke_bool(i32 %v) noinline personality ptr @__gxx_personality_v0 {
  %t = trunc i32 %v to i1
  %r = invoke i32 @bool(i1 zeroext %t)
          to label %normal unwind label %pad

normal:
  ret i32 %r

pad:
  %l = landingpad { ptr, i32 }
          cleanup
  ret i32 99
}

define i32 @musttail_char(i8 signext %x) noinline {
  %t = add i8 %x, 100
  %r = musttail call i32 @char(i8 signext %t)
  ret i32 %r
}

define internal void @check(i32 %got, i32 %want, ptr %name) {
  %ok = icmp eq i32 %got, %want
  br i1 %ok, label %done, label %failed

failed:
  %printed = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done

done:
  ret void
}

@name_constant = private constant [9 x i8] c"constant\00"
@name_constant_unsigned = private constant [18 x i8] c"constant_unsigned\00"
@name_folded = private constant [7 x i8] c"folded\00"
@name_constant_stack = private constant [15 x i8] c"constant_stack\00"
@name_chosen = private constant [7 x i8] c"chosen\00"
@name_value = private constant [6 x i8] c"value\00"
@name_value_stack = private constant [12 x i8] c"value_stack\00"
@name_value_variadic = private constant [15 x i8] c"value_variadic\00"
@name_value_pointer = private constant [14 x i8] c"value_pointer\00"
@name_value_mixed = private constant [12 x i8] c"value_mixed\00"
@name_value_preserve_none = private constant [20 x i8] c"value_preserve_none\00"
@name_invoke_short = private constant [13 x i8] c"invoke_short\00"
@name_invoke_unsigned = private constant [16 x i8] c"invoke_unsigned\00"
@name_invoke_bool = private constant [12 x i8] c"invoke_bool\00"
@name_musttail_char = private constant [14 x i8] c"musttail_char\00"

define i32 @main() {
  %r0 = call i32 @constant()
  call void @check(i32 %r0, i32 -5, ptr @name_constant)
  %r1 = call i32 @constant_unsigned()
  call void @check(i32 %r1, i32 65531, ptr @name_constant_unsigned)
  %r2 = call i32 @folded()
  call void @check(i32 %r2, i32 -5, ptr @name_folded)
  %r3 = call i32 @constant_stack()
  call void @check(i32 %r3, i32 -5, ptr @name_constant_stack)
  %r4 = call i32 @chosen(i32 -5)
  call void @check(i32 %r4, i32 -5, ptr @name_chosen)
  %r5 = call i32 @value(i32 65531)
  call void @check(i32 %r5, i32 -5, ptr @name_value)
  %r6 = call i32 @value_stack(i32 123)
  call void @check(i32 %r6, i32 -5, ptr @name_value_stack)
  %r7 = call i32 @value_variadic(i32 65531)
  call void @check(i32 %r7, i32 -5, ptr @name_value_variadic)
  %r8 = call i32 @value_pointer(i32 65531)
  call void @check(i32 %r8, i32 -5, ptr @name_value_pointer)
  %r9 = call i32 @value_mixed(i32 251)
  call void @check(i32 %r9, i32 246, ptr @name_value_mixed)
  %r10 = call i32 @invoke_short(i32 65531)
  call void @check(i32 %r10, i32 -5, ptr @name_invoke_short)
  %r11 = call i32 @invoke_unsigned(i32 -5)
  call void @check(i32 %r11, i32 65531, ptr @name_invoke_unsigned)
  %r12 = call i32 @invoke_bool(i32 2)
  call void @check(i32 %r12, i32 0, ptr @name_invoke_bool)
  %r13 = call i32 @musttail_char(i8 signext 100)
  call void @check(i32 %r13, i32 -56, ptr @name_musttail_char)
  %rn = call i32 @value_preserve_none(i32 251)
  call void @check(i32 %rn, i32 -4, ptr @name_value_preserve_none)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
