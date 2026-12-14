target triple = "x86_64-unknown-linux-gnu"

@input = private constant [12 x i8] c"named input\00"
@output = private constant [13 x i8] c"named output\00"
@tied = private constant [15 x i8] c"named tied i/o\00"
@load = private constant [19 x i8] c"named pointer load\00"
@word = private constant [11 x i8] c"named word\00"
@high = private constant [16 x i8] c"named high byte\00"
@widen = private constant [18 x i8] c"named widened tie\00"
@xmm = private constant [10 x i8] c"named XMM\00"

declare i32 @puts(ptr)
declare i64 @named_input(i64, i64)
declare i64 @named_output(i64)
declare i64 @named_tie(i64)
declare ptr @named_load(ptr)
declare i16 @named_word(i16)
declare i8 @named_high_byte(i8)
declare i64 @named_widened_tie(i32)
declare i64 @named_xmm(i64)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %a = call i64 @named_input(i64 0, i64 81985529216486895)
  %ac = icmp eq i64 %a, 81985529216486895
  %af = call i32 @check(i1 %ac, ptr @input)
  %b = call i64 @named_output(i64 81985529216486895)
  %bc = icmp eq i64 %b, 81985529216486895
  %bf = call i32 @check(i1 %bc, ptr @output)
  %c = call i64 @named_tie(i64 81985529216486895)
  %cc = icmp eq i64 %c, 81985529216486896
  %cf = call i32 @check(i1 %cc, ptr @tied)
  %slot = alloca ptr, align 8
  store ptr @load, ptr %slot, align 8
  %d = call ptr @named_load(ptr %slot)
  %dc = icmp eq ptr %d, @load
  %df = call i32 @check(i1 %dc, ptr @load)
  %e = call i16 @named_word(i16 4660)
  %ec = icmp eq i16 %e, 4660
  %ef = call i32 @check(i1 %ec, ptr @word)
  %f = call i8 @named_high_byte(i8 90)
  %fc = icmp eq i8 %f, 91
  %ff = call i32 @check(i1 %fc, ptr @high)
  %g = call i64 @named_widened_tie(i32 -1)
  %gc = icmp eq i64 %g, 4294967296
  %gf = call i32 @check(i1 %gc, ptr @widen)
  %h = call i64 @named_xmm(i64 81985529216486895)
  %hc = icmp eq i64 %h, 81985529216486895
  %hf = call i32 @check(i1 %hc, ptr @xmm)
  %ab = add i32 %af, %bf
  %abc = add i32 %ab, %cf
  %abcd = add i32 %abc, %df
  %abcde = add i32 %abcd, %ef
  %abcdef = add i32 %abcde, %ff
  %abcdefg = add i32 %abcdef, %gf
  %failures = add i32 %abcdefg, %hf
  ret i32 %failures
}
