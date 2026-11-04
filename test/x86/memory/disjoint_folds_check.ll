; Runs disjoint_folds.ll's functions on buffers, including the pointers
; that alias, and checks every word they leave behind.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"

@counter = external global i32
@other = external global i32
@failures = internal global i32 0
@buffer = internal global [6 x i32] zeroinitializer
@wide = internal global [2 x i64] zeroinitializer

@l_offset = private constant [11 x i8] c"rmw_offset\00"
@l_offset7 = private constant [13 x i8] c"rmw_offset 7\00"
@l_globals = private constant [12 x i8] c"rmw_globals\00"
@l_globals7 = private constant [14 x i8] c"rmw_globals 7\00"
@l_restrict = private constant [13 x i8] c"rmw_restrict\00"
@l_restrict0 = private constant [15 x i8] c"rmw_restrict 0\00"
@l_local = private constant [10 x i8] c"rmw_local\00"
@l_local3 = private constant [12 x i8] c"rmw_local 3\00"
@l_sub = private constant [11 x i8] c"sub_offset\00"
@l_sub7 = private constant [13 x i8] c"sub_offset 7\00"
@l_same = private constant [9 x i8] c"rmw_same\00"
@l_overlap = private constant [12 x i8] c"rmw_overlap\00"
@l_args = private constant [14 x i8] c"rmw_arguments\00"
@l_args_alias = private constant [20 x i8] c"rmw_arguments alias\00"
@l_global_arg = private constant [20 x i8] c"rmw_global_argument\00"
@l_call = private constant [9 x i8] c"rmw_call\00"
@l_call_touch = private constant [15 x i8] c"rmw_call touch\00"
@l_sub_same = private constant [9 x i8] c"sub_same\00"
@l_sub_same7 = private constant [11 x i8] c"sub_same 7\00"
@l_call_other = private constant [15 x i8] c"rmw_call_other\00"
@l_call_other99 = private constant [18 x i8] c"rmw_call_other 99\00"
@l_call_errno = private constant [15 x i8] c"rmw_call_errno\00"
@l_call_selected = private constant [18 x i8] c"rmw_call_selected\00"
@l_call_selected_r = private constant [20 x i8] c"rmw_call_selected r\00"
@l_call_same = private constant [14 x i8] c"rmw_call_same\00"
@l_call_same99 = private constant [17 x i8] c"rmw_call_same 99\00"
@result = internal global double 0.0
@floats = internal global [2 x float] zeroinitializer
@l_tbaa = private constant [9 x i8] c"rmw_tbaa\00"
@l_tbaa_f = private constant [11 x i8] c"rmw_tbaa f\00"
@l_scoped = private constant [11 x i8] c"rmw_scoped\00"
@l_scoped7 = private constant [13 x i8] c"rmw_scoped 7\00"
@l_char = private constant [14 x i8] c"rmw_tbaa_char\00"
@l_char_alias = private constant [20 x i8] c"rmw_tbaa_char alias\00"

declare i32 @puts(ptr)
declare void @rmw_offset(ptr, i32)
declare void @rmw_globals(i32)
declare void @rmw_restrict(ptr, ptr, i64)
declare i32 @rmw_local(ptr, i32)
declare void @sub_offset(ptr, i32)
declare void @rmw_same(ptr, i32)
declare void @rmw_overlap(ptr, i32)
declare void @rmw_arguments(ptr, ptr, i32)
declare void @rmw_global_argument(ptr, i32)
declare void @rmw_call(ptr, i32)
declare void @sub_same(ptr, i32)
declare void @rmw_call_other(ptr, i32)
declare void @rmw_call_errno(ptr, i64, double)
declare void @rmw_call_selected(ptr, i64, double, ptr)
declare void @rmw_call_same(ptr, i32)
declare void @rmw_tbaa(ptr, ptr, i32)
declare void @rmw_scoped(ptr, ptr, i32)
declare void @rmw_tbaa_char(ptr, ptr, i32)

define void @fill_word(ptr %p) {
  store i32 99, ptr %p, align 4
  ret void
}

define double @scale(double %d) {
  %r = fmul double %d, 2.0
  ret double %r
}

; Called by rmw_local and rmw_call: writes 99 to the word it is given.
define void @touch(ptr %p) {
  store i32 99, ptr %p, align 4
  ret void
}

define internal void @check(i1 %ok, ptr %label) {
  br i1 %ok, label %done, label %bad
bad:
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  %unused = call i32 @puts(ptr %label)
  br label %done
done:
  ret void
}

define internal void @expect(ptr %p, i32 %value, ptr %label) {
  %actual = load i32, ptr %p, align 4
  %ok = icmp eq i32 %actual, %value
  call void @check(i1 %ok, ptr %label)
  ret void
}

define internal void @fill() {
  store i32 10, ptr @buffer, align 4
  %b1 = getelementptr i32, ptr @buffer, i64 1
  store i32 11, ptr %b1, align 4
  %b2 = getelementptr i32, ptr @buffer, i64 2
  store i32 12, ptr %b2, align 4
  %b3 = getelementptr i32, ptr @buffer, i64 3
  store i32 13, ptr %b3, align 4
  %b4 = getelementptr i32, ptr @buffer, i64 4
  store i32 14, ptr %b4, align 4
  ret void
}

define i32 @main() {
  %b2 = getelementptr i32, ptr @buffer, i64 2
  %b4 = getelementptr i32, ptr @buffer, i64 4
  %b1 = getelementptr i32, ptr @buffer, i64 1

  call void @fill()
  call void @rmw_offset(ptr @buffer, i32 5)
  call void @expect(ptr @buffer, i32 15, ptr @l_offset)
  call void @expect(ptr %b2, i32 7, ptr @l_offset7)

  store i32 100, ptr @counter, align 4
  call void @rmw_globals(i32 1)
  call void @expect(ptr @counter, i32 99, ptr @l_globals)
  call void @expect(ptr @other, i32 7, ptr @l_globals7)

  store i64 1, ptr @wide, align 8
  %w1 = getelementptr i64, ptr @wide, i64 1
  store i64 5, ptr %w1, align 8
  call void @rmw_restrict(ptr @wide, ptr %w1, i64 6)
  %wv = load i64, ptr @wide, align 8
  %wok = icmp eq i64 %wv, 7
  call void @check(i1 %wok, ptr @l_restrict)
  %wv1 = load i64, ptr %w1, align 8
  %wok1 = icmp eq i64 %wv1, 0
  call void @check(i1 %wok1, ptr @l_restrict0)

  call void @fill()
  %local = call i32 @rmw_local(ptr @buffer, i32 3)
  call void @expect(ptr @buffer, i32 9, ptr @l_local)
  %lok = icmp eq i32 %local, 3
  call void @check(i1 %lok, ptr @l_local3)

  call void @fill()
  call void @sub_offset(ptr @buffer, i32 50)
  call void @expect(ptr %b4, i32 40, ptr @l_sub)
  call void @expect(ptr %b2, i32 7, ptr @l_sub7)

  call void @fill()
  call void @rmw_same(ptr @buffer, i32 5)
  call void @expect(ptr @buffer, i32 15, ptr @l_same)

  ; The byte store lands in the top byte; the word store writes it over.
  call void @fill()
  call void @rmw_overlap(ptr @buffer, i32 5)
  call void @expect(ptr @buffer, i32 15, ptr @l_overlap)

  call void @fill()
  call void @rmw_arguments(ptr @buffer, ptr %b1, i32 5)
  call void @expect(ptr @buffer, i32 15, ptr @l_args)
  call void @fill()
  call void @rmw_arguments(ptr @buffer, ptr @buffer, i32 5)
  call void @expect(ptr @buffer, i32 15, ptr @l_args_alias)

  store i32 100, ptr @counter, align 4
  call void @rmw_global_argument(ptr @counter, i32 5)
  call void @expect(ptr @counter, i32 105, ptr @l_global_arg)

  call void @fill()
  call void @rmw_call(ptr @buffer, i32 5)
  call void @expect(ptr @buffer, i32 15, ptr @l_call)
  call void @expect(ptr %b2, i32 99, ptr @l_call_touch)

  ; sub_same reads 10 before its store of 7: 50 - 10 at p+16.
  call void @fill()
  call void @sub_same(ptr @buffer, i32 50)
  call void @expect(ptr %b4, i32 40, ptr @l_sub_same)
  call void @expect(ptr @buffer, i32 7, ptr @l_sub_same7)

  call void @fill()
  call void @rmw_call_other(ptr @buffer, i32 5)
  call void @expect(ptr @buffer, i32 15, ptr @l_call_other)
  call void @expect(ptr @other, i32 99, ptr @l_call_other99)

  store i64 1, ptr @wide, align 8
  call void @rmw_call_errno(ptr @wide, i64 6, double 1.5)
  %ev = load i64, ptr @wide, align 8
  %eok = icmp eq i64 %ev, 7
  call void @check(i1 %eok, ptr @l_call_errno)

  store i64 1, ptr @wide, align 8
  call void @rmw_call_selected(ptr @wide, i64 6, double 1.5, ptr @result)
  %sv = load i64, ptr @wide, align 8
  %sok = icmp eq i64 %sv, 7
  call void @check(i1 %sok, ptr @l_call_selected)
  %rv = load double, ptr @result, align 8
  %rok = fcmp oeq double %rv, 3.0
  call void @check(i1 %rok, ptr @l_call_selected_r)

  call void @fill()
  call void @rmw_call_same(ptr @buffer, i32 5)
  call void @expect(ptr @buffer, i32 15, ptr @l_call_same)
  call void @expect(ptr %b2, i32 99, ptr @l_call_same99)

  call void @fill()
  store float 1.0, ptr @floats, align 4
  call void @rmw_tbaa(ptr @buffer, ptr @floats, i32 5)
  call void @expect(ptr @buffer, i32 15, ptr @l_tbaa)
  %fv = load float, ptr @floats, align 4
  %fok = fcmp oeq float %fv, 0.0
  call void @check(i1 %fok, ptr @l_tbaa_f)

  call void @fill()
  call void @rmw_scoped(ptr @buffer, ptr %b2, i32 5)
  call void @expect(ptr @buffer, i32 15, ptr @l_scoped)
  call void @expect(ptr %b2, i32 7, ptr @l_scoped7)

  ; The char store lands in the loaded word's low byte, which the word
  ; store then writes over: 10 + 5, read before the char store.
  call void @fill()
  %b3 = getelementptr i32, ptr @buffer, i64 3
  call void @rmw_tbaa_char(ptr %b3, ptr %b3, i32 5)
  call void @expect(ptr %b3, i32 18, ptr @l_char_alias)
  call void @fill()
  call void @rmw_tbaa_char(ptr @buffer, ptr %b2, i32 5)
  call void @expect(ptr @buffer, i32 15, ptr @l_char)

  %failures = load i32, ptr @failures
  ret i32 %failures
}
