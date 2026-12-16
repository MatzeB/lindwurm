; Calls tail_target.ll and compares with direct calls of the callees.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%va_list = type { i32, i32, ptr, ptr }

@slot = internal global ptr @two
@touched = internal global i64 0
declare i32 @puts(ptr)
declare void @llvm.va_start.p0(ptr)
declare void @llvm.va_end.p0(ptr)

declare i64 @kept(ptr, ptr)
declare i64 @swapped(ptr, ptr)
declare i64 @doubled(ptr, ptr)
declare i64 @not_passed(ptr, ptr, ptr)
declare i64 @across_call(ptr, ptr)
declare i64 @from_rbx(ptr, ptr)
declare i64 @only_rbx(ptr, ptr)
declare i64 @loaded(ptr)
declare i64 @variadic(ptr, i64)
declare i64 @forwarded(ptr, ...)
declare i64 @chained(ptr nest, ptr)
declare i64 @sixth(i64, i64, i64, i64, i64, ptr)
declare i64 @zeroed(ptr, ptr)
declare i64 @tested(ptr, i64)

define void @touch() {
  %old = load volatile i64, ptr @touched
  %new = add i64 %old, 1
  store volatile i64 %new, ptr @touched
  ret void
}

define i64 @two(ptr %a, ptr %f) noinline {
  %x = ptrtoint ptr %a to i64
  %y = ptrtoint ptr %f to i64
  %x3 = mul i64 %x, 3
  %r = add i64 %x3, %y
  ret i64 %r
}

define i64 @six(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, ptr %f) noinline {
  %b3 = mul i64 %b, 3
  %c5 = mul i64 %c, 5
  %d7 = mul i64 %d, 7
  %e9 = mul i64 %e, 9
  %y = ptrtoint ptr %f to i64
  %s1 = add i64 %a, %b3
  %s2 = add i64 %s1, %c5
  %s3 = add i64 %s2, %d7
  %s4 = add i64 %s3, %e9
  %r = add i64 %s4, %y
  ret i64 %r
}

; 43 if it is called with itself, 41 and 2.0.
define i64 @rest(ptr %f, ...) noinline {
  %list = alloca %va_list, align 16
  call void @llvm.va_start.p0(ptr %list)
  %n = va_arg ptr %list, i64
  %d = va_arg ptr %list, double
  call void @llvm.va_end.p0(ptr %list)
  %i = fptosi double %d to i64
  %s = add i64 %n, %i
  %self = icmp eq ptr %f, @rest
  %r = select i1 %self, i64 %s, i64 0
  ret i64 %r
}

; 1 if it is called with the chain @slot and itself.
define i64 @chain(ptr nest %chain, ptr %f) noinline {
  %c = icmp eq ptr %chain, @slot
  %self = icmp eq ptr %f, @chain
  %both = and i1 %c, %self
  %r = zext i1 %both to i64
  ret i64 %r
}

define internal i32 @check(i64 %got, i64 %want, ptr %name) {
  %ok = icmp eq i64 %got, %want
  br i1 %ok, label %good, label %bad
bad:
  %r = call i32 @puts(ptr %name)
  ret i32 1
good:
  ret i32 0
}

@n.kept = private constant [5 x i8] c"kept\00"
@n.swapped = private constant [8 x i8] c"swapped\00"
@n.doubled = private constant [8 x i8] c"doubled\00"
@n.not_passed = private constant [11 x i8] c"not_passed\00"
@n.across_call = private constant [12 x i8] c"across_call\00"
@n.from_rbx = private constant [9 x i8] c"from_rbx\00"
@n.only_rbx = private constant [9 x i8] c"only_rbx\00"
@n.loaded = private constant [7 x i8] c"loaded\00"
@n.variadic = private constant [9 x i8] c"variadic\00"
@n.forwarded = private constant [10 x i8] c"forwarded\00"
@n.chained = private constant [8 x i8] c"chained\00"
@n.sixth = private constant [6 x i8] c"sixth\00"
@n.zeroed = private constant [7 x i8] c"zeroed\00"
@n.tested = private constant [7 x i8] c"tested\00"

define i32 @main() {
  %g.kept = call i64 @kept(ptr @slot, ptr @two)
  %w.kept = call i64 @two(ptr @slot, ptr @two)
  %f.kept = call i32 @check(i64 %g.kept, i64 %w.kept, ptr @n.kept)
  %s.kept = add i32 0, %f.kept
  %g.swapped = call i64 @swapped(ptr @two, ptr @slot)
  %w.swapped = call i64 @two(ptr @slot, ptr @two)
  %f.swapped = call i32 @check(i64 %g.swapped, i64 %w.swapped, ptr @n.swapped)
  %s.swapped = add i32 %s.kept, %f.swapped
  %g.doubled = call i64 @doubled(ptr @slot, ptr @two)
  %w.doubled = call i64 @two(ptr @two, ptr @two)
  %f.doubled = call i32 @check(i64 %g.doubled, i64 %w.doubled, ptr @n.doubled)
  %s.doubled = add i32 %s.swapped, %f.doubled
  %g.not_passed = call i64 @not_passed(ptr @slot, ptr @two, ptr @touched)
  %w.not_passed = call i64 @two(ptr @touched, ptr @slot)
  %f.not_passed = call i32 @check(i64 %g.not_passed, i64 %w.not_passed, ptr @n.not_passed)
  %s.not_passed = add i32 %s.doubled, %f.not_passed
  %g.across_call = call i64 @across_call(ptr @slot, ptr @two)
  %w.across_call = call i64 @two(ptr @slot, ptr @two)
  %f.across_call = call i32 @check(i64 %g.across_call, i64 %w.across_call, ptr @n.across_call)
  %s.across_call = add i32 %s.not_passed, %f.across_call
  %g.from_rbx = call i64 @from_rbx(ptr @slot, ptr @two)
  %w.from_rbx = call i64 @two(ptr @slot, ptr @two)
  %f.from_rbx = call i32 @check(i64 %g.from_rbx, i64 %w.from_rbx, ptr @n.from_rbx)
  %s.from_rbx = add i32 %s.across_call, %f.from_rbx
  %g.only_rbx = call i64 @only_rbx(ptr @slot, ptr @two)
  %w.only_rbx = call i64 @two(ptr @slot, ptr @slot)
  %f.only_rbx = call i32 @check(i64 %g.only_rbx, i64 %w.only_rbx, ptr @n.only_rbx)
  %s.only_rbx = add i32 %s.from_rbx, %f.only_rbx
  %g.loaded = call i64 @loaded(ptr @slot)
  %w.loaded = call i64 @two(ptr @slot, ptr @two)
  %f.loaded = call i32 @check(i64 %g.loaded, i64 %w.loaded, ptr @n.loaded)
  %s.loaded = add i32 %s.only_rbx, %f.loaded
  %g.variadic = call i64 @variadic(ptr @rest, i64 41)
  %f.variadic = call i32 @check(i64 %g.variadic, i64 43, ptr @n.variadic)
  %s.variadic = add i32 %s.loaded, %f.variadic
  %g.forwarded = call i64 (ptr, ...) @forwarded(ptr @rest, i64 41, double 2.0)
  %f.forwarded = call i32 @check(i64 %g.forwarded, i64 43, ptr @n.forwarded)
  %s.forwarded = add i32 %s.variadic, %f.forwarded
  %g.chained = call i64 @chained(ptr nest @slot, ptr @chain)
  %f.chained = call i32 @check(i64 %g.chained, i64 1, ptr @n.chained)
  %s.chained = add i32 %s.forwarded, %f.chained
  %g.sixth = call i64 @sixth(i64 1, i64 2, i64 3, i64 4, i64 5, ptr @six)
  %w.sixth = call i64 @six(i64 1, i64 2, i64 3, i64 4, i64 5, ptr @six)
  %f.sixth = call i32 @check(i64 %g.sixth, i64 %w.sixth, ptr @n.sixth)
  %s.sixth = add i32 %s.chained, %f.sixth
  %g.zeroed = call i64 @zeroed(ptr @slot, ptr @two)
  %w.zeroed = call i64 @two(ptr @slot, ptr @two)
  %f.zeroed = call i32 @check(i64 %g.zeroed, i64 %w.zeroed, ptr @n.zeroed)
  %s.zeroed = add i32 %s.sixth, %f.zeroed
  %g.tested = call i64 @tested(ptr @slot, i64 ptrtoint (ptr @two to i64))
  %w.tested = call i64 @two(ptr @slot, ptr @two)
  %f.tested = call i32 @check(i64 %g.tested, i64 %w.tested, ptr @n.tested)
  %s.tested = add i32 %s.zeroed, %f.tested
  ret i32 %s.tested
}
