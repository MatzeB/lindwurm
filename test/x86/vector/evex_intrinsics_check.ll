target triple = "x86_64-unknown-linux-gnu"

@min_input = private constant <16 x float> <float 0x7FF8000000000000, float 4.0, float 8.0, float -1.0, float 2.0, float 3.0, float 1.0, float 5.0, float 8.0, float 2.0, float -8.0, float 2.0, float 6.0, float 7.0, float 3.0, float -5.0>
@half_input = private constant <8 x half> <half 0xH0001, half 0xH8000, half 0xH3C00, half 0xH7E00, half 0xHFC00, half 0xHBC00, half 0xH0000, half 0xH4000>
@a = private constant <16 x float> splat (float 1.75), align 64
@b = private constant <16 x float> splat (float -2.0), align 64
@half_old = private constant <16 x i16> splat (i16 17)
@large = private constant <16 x i32> splat (i32 2147483647)
@bytes = private constant <16 x i32> splat (i32 2139062143)
@bits_message = private constant [17 x i8] c"half bit pattern\00"
@min_message = private constant [11 x i8] c"packed min\00"
@round_message = private constant [14 x i8] c"rounding mask\00"
@half_message = private constant [14 x i8] c"half truncate\00"
@dot_message = private constant [15 x i8] c"saturating dot\00"
@scale_message = private constant [13 x i8] c"scale result\00"
@shift_message = private constant [17 x i8] c"wide shift count\00"

declare i32 @puts(ptr)
declare void @half_to_wide(<8 x half>, ptr)
declare void @min_round(ptr, ptr, ptr)
declare void @round_merge(ptr, ptr, i16, ptr)
declare void @to_half(ptr, ptr, i16, ptr)
declare void @dot_product(ptr, ptr, ptr, ptr)
declare void @scale_down(ptr, ptr, ptr)
declare void @shift_count(ptr, i32, ptr)
declare float @reduce_min(ptr)

define internal i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %message)
  ret i32 1
}

define i32 @main() {
  %buffer = alloca [64 x i8], align 16
  %end = getelementptr i8, ptr %buffer, i64 60
  call void @min_round(ptr @a, ptr @b, ptr %buffer)
  %min = load float, ptr %end
  %min_ok = fcmp oeq float %min, -2.0
  %one = call i32 @check(i1 %min_ok, ptr @min_message)

  call void @round_merge(ptr @a, ptr @b, i16 1, ptr %buffer)
  %down = load float, ptr %buffer
  %kept = load float, ptr %end
  %down_ok = fcmp oeq float %down, 1.0
  %kept_ok = fcmp oeq float %kept, -2.0
  %round_ok = and i1 %down_ok, %kept_ok
  %two = call i32 @check(i1 %round_ok, ptr @round_message)

  call void @to_half(ptr @a, ptr @half_old, i16 1, ptr %buffer)
  %half_written = load i16, ptr %buffer
  %half_end = getelementptr i8, ptr %buffer, i64 30
  %half_kept = load i16, ptr %half_end
  %written_ok = icmp eq i16 %half_written, 16128
  %half_kept_ok = icmp eq i16 %half_kept, 17
  %half_ok = and i1 %written_ok, %half_kept_ok
  %three = call i32 @check(i1 %half_ok, ptr @half_message)

  call void @dot_product(ptr @bytes, ptr @bytes, ptr @large, ptr %buffer)
  %dot = load i32, ptr %end
  %dot_ok = icmp eq i32 %dot, 2147483647
  %four = call i32 @check(i1 %dot_ok, ptr @dot_message)

  call void @scale_down(ptr @a, ptr @b, ptr %buffer)
  %scale = load float, ptr %end
  %scale_ok = fcmp oeq float %scale, 0.4375
  %five = call i32 @check(i1 %scale_ok, ptr @scale_message)

  call void @shift_count(ptr @bytes, i32 256, ptr %buffer)
  %shift = load i32, ptr %end
  %shift_ok = icmp eq i32 %shift, 0
  %six = call i32 @check(i1 %shift_ok, ptr @shift_message)

  %x = add i32 %one, %two
  %y = add i32 %three, %four
  %z = add i32 %five, %six
  %xy = add i32 %x, %y
  %reduced = call float @reduce_min(ptr @min_input)
  %reduced_ok = fcmp oeq float %reduced, -8.0
  %last = call i32 @check(i1 %reduced_ok, ptr @min_message)
  %result = add i32 %xy, %z
  %h = load <8 x half>, ptr @half_input
  call void @half_to_wide(<8 x half> %h, ptr %buffer)
  %pattern = load i128, ptr %buffer
  %expected = load i128, ptr @half_input
  %bits_ok = icmp eq i128 %pattern, %expected
  %bits = call i32 @check(i1 %bits_ok, ptr @bits_message)
  %more = add i32 %result, %last
  %total = add i32 %more, %bits
  ret i32 %total
}
