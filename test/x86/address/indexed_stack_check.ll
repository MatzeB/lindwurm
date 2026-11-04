; Byte-pattern oracle, with no frame-based reference indexing.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@source = internal global [288 x i8] zeroinitializer, align 16
@failures = internal global i32 0
declare i32 @puts(ptr)
declare i64 @local_index(i64)
declare i64 @array_load1(ptr byval([256 x i8]) align 16, i64)
@name_array_load1 = private constant [12 x i8] c"array_load1\00"
declare i64 @array_store1(ptr byval([256 x i8]) align 16, i64, i64)
@name_array_store1 = private constant [13 x i8] c"array_store1\00"
declare i64 @array_load2(ptr byval([256 x i8]) align 16, i64)
@name_array_load2 = private constant [12 x i8] c"array_load2\00"
declare i64 @array_store2(ptr byval([256 x i8]) align 16, i64, i64)
@name_array_store2 = private constant [13 x i8] c"array_store2\00"
declare i64 @array_load4(ptr byval([256 x i8]) align 16, i64)
@name_array_load4 = private constant [12 x i8] c"array_load4\00"
declare i64 @array_store4(ptr byval([256 x i8]) align 16, i64, i64)
@name_array_store4 = private constant [13 x i8] c"array_store4\00"
declare i64 @array_load8(ptr byval([256 x i8]) align 16, i64)
@name_array_load8 = private constant [12 x i8] c"array_load8\00"
declare i64 @array_store8(ptr byval([256 x i8]) align 16, i64, i64)
@name_array_store8 = private constant [13 x i8] c"array_store8\00"
declare i64 @array_load16(ptr byval([256 x i8]) align 16, i64)
@name_array_load16 = private constant [13 x i8] c"array_load16\00"
declare i64 @array_store16(ptr byval([256 x i8]) align 16, i64, i64)
@name_array_store16 = private constant [14 x i8] c"array_store16\00"
declare i64 @array_load_fp(ptr byval([256 x i8]) align 16, i64)
@name_array_load_fp = private constant [14 x i8] c"array_load_fp\00"
declare i64 @array_store_fp(ptr byval([256 x i8]) align 16, i64, i64)
@name_array_store_fp = private constant [15 x i8] c"array_store_fp\00"
declare i64 @reversed_load(ptr byval([256 x i8]) align 16, i64)
@name_reversed_load = private constant [14 x i8] c"reversed_load\00"
declare i64 @reversed_store(ptr byval([256 x i8]) align 16, i64, i64)
@name_reversed_store = private constant [15 x i8] c"reversed_store\00"
declare i64 @dynamic_index(ptr byval([256 x i8]) align 16, i64)
@name_dynamic_index = private constant [14 x i8] c"dynamic_index\00"
declare i64 @wrapping_index(ptr byval([256 x i8]) align 16, i64)
@name_wrapping_index = private constant [15 x i8] c"wrapping_index\00"
@buffer_name = private constant [16 x i8] c"source canaries\00"
@local_name = private constant [12 x i8] c"local array\00"

define void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}
define i8 @byte(i64 %seed, i64 %i) {
  %a = mul i64 %seed, 29
  %b = mul i64 %i, 7
  %v = add i64 %a, %b
  %r = trunc i64 %v to i8
  ret i8 %r
}
define i64 @word(i64 %seed, i64 %offset) {
  br label %loop
loop:
  %j = phi i64 [ 0, %0 ], [ %next, %loop ]
  %sum = phi i64 [ 0, %0 ], [ %combined, %loop ]
  %at = add i64 %offset, %j
  %b = call i8 @byte(i64 %seed, i64 %at)
  %v = zext i8 %b to i64
  %shift = mul i64 %j, 8
  %part = shl i64 %v, %shift
  %combined = or i64 %sum, %part
  %next = add i64 %j, 1
  %more = icmp ult i64 %next, 8
  br i1 %more, label %loop, label %done
done:
  ret i64 %combined
}
define void @touch_scratch(ptr %a, i64 %n) {
  %offset = sub i64 %n, 1
  %last = getelementptr i8, ptr %a, i64 %offset
  store volatile i8 13, ptr %a
  store volatile i8 29, ptr %last
  ret void
}
define i32 @main() {
  %src = getelementptr i8, ptr @source, i64 16
  br label %seedloop
seedloop:
  %seed = phi i64 [ 0, %0 ], [ %nextseed, %advance ]
  br label %initialize
initialize:
  %j = phi i64 [ 0, %seedloop ], [ %nextj, %initialize ]
  %v = call i8 @byte(i64 %seed, i64 %j)
  %p = getelementptr i8, ptr @source, i64 %j
  store i8 %v, ptr %p
  %nextj = add i64 %j, 1
  %morej = icmp ult i64 %nextj, 288
  br i1 %morej, label %initialize, label %cases
cases:
  %case = phi i64 [ 0, %initialize ], [ %nextcase, %cases ]
  %i = sub i64 %case, 1
  %valuebase = mul i64 %seed, 4294967297
  %value = xor i64 %valuebase, -123456789
  %scaled_array_load1 = mul i64 %i, 1
  %at_array_load1 = add i64 %scaled_array_load1, 40
  %word_array_load1 = call i64 @word(i64 %seed, i64 %at_array_load1)
  %r_array_load1 = call i64 @array_load1(ptr byval([256 x i8]) align 16 %src, i64 %i)
  %ok_array_load1 = icmp eq i64 %r_array_load1, %word_array_load1
  call void @check(i1 %ok_array_load1, ptr @name_array_load1)
  %scaled_array_store1 = mul i64 %i, 1
  %at_array_store1 = add i64 %scaled_array_store1, 40
  %word_array_store1 = call i64 @word(i64 %seed, i64 %at_array_store1)
  %expected_array_store1 = xor i64 %word_array_store1, %value
  %r_array_store1 = call i64 @array_store1(ptr byval([256 x i8]) align 16 %src, i64 %i, i64 %value)
  %ok_array_store1 = icmp eq i64 %r_array_store1, %expected_array_store1
  call void @check(i1 %ok_array_store1, ptr @name_array_store1)
  %scaled_array_load2 = mul i64 %i, 2
  %at_array_load2 = add i64 %scaled_array_load2, 40
  %word_array_load2 = call i64 @word(i64 %seed, i64 %at_array_load2)
  %r_array_load2 = call i64 @array_load2(ptr byval([256 x i8]) align 16 %src, i64 %i)
  %ok_array_load2 = icmp eq i64 %r_array_load2, %word_array_load2
  call void @check(i1 %ok_array_load2, ptr @name_array_load2)
  %scaled_array_store2 = mul i64 %i, 2
  %at_array_store2 = add i64 %scaled_array_store2, 40
  %word_array_store2 = call i64 @word(i64 %seed, i64 %at_array_store2)
  %expected_array_store2 = xor i64 %word_array_store2, %value
  %r_array_store2 = call i64 @array_store2(ptr byval([256 x i8]) align 16 %src, i64 %i, i64 %value)
  %ok_array_store2 = icmp eq i64 %r_array_store2, %expected_array_store2
  call void @check(i1 %ok_array_store2, ptr @name_array_store2)
  %scaled_array_load4 = mul i64 %i, 4
  %at_array_load4 = add i64 %scaled_array_load4, 40
  %word_array_load4 = call i64 @word(i64 %seed, i64 %at_array_load4)
  %r_array_load4 = call i64 @array_load4(ptr byval([256 x i8]) align 16 %src, i64 %i)
  %ok_array_load4 = icmp eq i64 %r_array_load4, %word_array_load4
  call void @check(i1 %ok_array_load4, ptr @name_array_load4)
  %scaled_array_store4 = mul i64 %i, 4
  %at_array_store4 = add i64 %scaled_array_store4, 40
  %word_array_store4 = call i64 @word(i64 %seed, i64 %at_array_store4)
  %expected_array_store4 = xor i64 %word_array_store4, %value
  %r_array_store4 = call i64 @array_store4(ptr byval([256 x i8]) align 16 %src, i64 %i, i64 %value)
  %ok_array_store4 = icmp eq i64 %r_array_store4, %expected_array_store4
  call void @check(i1 %ok_array_store4, ptr @name_array_store4)
  %scaled_array_load8 = mul i64 %i, 8
  %at_array_load8 = add i64 %scaled_array_load8, 40
  %word_array_load8 = call i64 @word(i64 %seed, i64 %at_array_load8)
  %r_array_load8 = call i64 @array_load8(ptr byval([256 x i8]) align 16 %src, i64 %i)
  %ok_array_load8 = icmp eq i64 %r_array_load8, %word_array_load8
  call void @check(i1 %ok_array_load8, ptr @name_array_load8)
  %scaled_array_store8 = mul i64 %i, 8
  %at_array_store8 = add i64 %scaled_array_store8, 40
  %word_array_store8 = call i64 @word(i64 %seed, i64 %at_array_store8)
  %expected_array_store8 = xor i64 %word_array_store8, %value
  %r_array_store8 = call i64 @array_store8(ptr byval([256 x i8]) align 16 %src, i64 %i, i64 %value)
  %ok_array_store8 = icmp eq i64 %r_array_store8, %expected_array_store8
  call void @check(i1 %ok_array_store8, ptr @name_array_store8)
  %scaled_array_load16 = mul i64 %i, 16
  %at_array_load16 = add i64 %scaled_array_load16, 40
  %word_array_load16 = call i64 @word(i64 %seed, i64 %at_array_load16)
  %r_array_load16 = call i64 @array_load16(ptr byval([256 x i8]) align 16 %src, i64 %i)
  %ok_array_load16 = icmp eq i64 %r_array_load16, %word_array_load16
  call void @check(i1 %ok_array_load16, ptr @name_array_load16)
  %scaled_array_store16 = mul i64 %i, 16
  %at_array_store16 = add i64 %scaled_array_store16, 40
  %word_array_store16 = call i64 @word(i64 %seed, i64 %at_array_store16)
  %expected_array_store16 = xor i64 %word_array_store16, %value
  %r_array_store16 = call i64 @array_store16(ptr byval([256 x i8]) align 16 %src, i64 %i, i64 %value)
  %ok_array_store16 = icmp eq i64 %r_array_store16, %expected_array_store16
  call void @check(i1 %ok_array_store16, ptr @name_array_store16)
  %scaled_array_load_fp = mul i64 %i, 8
  %at_array_load_fp = add i64 %scaled_array_load_fp, 40
  %word_array_load_fp = call i64 @word(i64 %seed, i64 %at_array_load_fp)
  %r_array_load_fp = call i64 @array_load_fp(ptr byval([256 x i8]) align 16 %src, i64 %i)
  %ok_array_load_fp = icmp eq i64 %r_array_load_fp, %word_array_load_fp
  call void @check(i1 %ok_array_load_fp, ptr @name_array_load_fp)
  %scaled_array_store_fp = mul i64 %i, 8
  %at_array_store_fp = add i64 %scaled_array_store_fp, 40
  %word_array_store_fp = call i64 @word(i64 %seed, i64 %at_array_store_fp)
  %expected_array_store_fp = xor i64 %word_array_store_fp, %value
  %r_array_store_fp = call i64 @array_store_fp(ptr byval([256 x i8]) align 16 %src, i64 %i, i64 %value)
  %ok_array_store_fp = icmp eq i64 %r_array_store_fp, %expected_array_store_fp
  call void @check(i1 %ok_array_store_fp, ptr @name_array_store_fp)
  %scaled_reversed_load = mul i64 %i, 1
  %at_reversed_load = add i64 %scaled_reversed_load, 40
  %word_reversed_load = call i64 @word(i64 %seed, i64 %at_reversed_load)
  %r_reversed_load = call i64 @reversed_load(ptr byval([256 x i8]) align 16 %src, i64 %i)
  %ok_reversed_load = icmp eq i64 %r_reversed_load, %word_reversed_load
  call void @check(i1 %ok_reversed_load, ptr @name_reversed_load)
  %scaled_reversed_store = mul i64 %i, 1
  %at_reversed_store = add i64 %scaled_reversed_store, 40
  %word_reversed_store = call i64 @word(i64 %seed, i64 %at_reversed_store)
  %expected_reversed_store = xor i64 %word_reversed_store, %value
  %r_reversed_store = call i64 @reversed_store(ptr byval([256 x i8]) align 16 %src, i64 %i, i64 %value)
  %ok_reversed_store = icmp eq i64 %r_reversed_store, %expected_reversed_store
  call void @check(i1 %ok_reversed_store, ptr @name_reversed_store)
  %scaled_dynamic_index = mul i64 %i, 8
  %at_dynamic_index = add i64 %scaled_dynamic_index, 40
  %word_dynamic_index = call i64 @word(i64 %seed, i64 %at_dynamic_index)
  %expected_dynamic_index = xor i64 %word_dynamic_index, 42
  %r_dynamic_index = call i64 @dynamic_index(ptr byval([256 x i8]) align 16 %src, i64 %i)
  %ok_dynamic_index = icmp eq i64 %r_dynamic_index, %expected_dynamic_index
  call void @check(i1 %ok_dynamic_index, ptr @name_dynamic_index)
  %arg_wrapping_index = add i64 %case, 4831838208
  %scaled_wrapping_index = mul i64 %case, 8
  %at_wrapping_index = add i64 %scaled_wrapping_index, 40
  %word_wrapping_index = call i64 @word(i64 %seed, i64 %at_wrapping_index)
  %r_wrapping_index = call i64 @wrapping_index(ptr byval([256 x i8]) align 16 %src, i64 %arg_wrapping_index)
  %ok_wrapping_index = icmp eq i64 %r_wrapping_index, %word_wrapping_index
  call void @check(i1 %ok_wrapping_index, ptr @name_wrapping_index)
  %local = call i64 @local_index(i64 0)
  %localok = icmp eq i64 %local, 13
  call void @check(i1 %localok, ptr @local_name)
  %nextcase = add i64 %case, 1
  %morecase = icmp ult i64 %nextcase, 14
  br i1 %morecase, label %cases, label %buffer
buffer:
  %k = phi i64 [ 0, %cases ], [ %nextk, %buffer ]
  %kp = getelementptr i8, ptr @source, i64 %k
  %actual = load i8, ptr %kp
  %expected = call i8 @byte(i64 %seed, i64 %k)
  %ok = icmp eq i8 %actual, %expected
  call void @check(i1 %ok, ptr @buffer_name)
  %nextk = add i64 %k, 1
  %morek = icmp ult i64 %nextk, 288
  br i1 %morek, label %buffer, label %advance
advance:
  %nextseed = add i64 %seed, 1
  %moreseed = icmp ult i64 %nextseed, 8
  br i1 %moreseed, label %seedloop, label %done
done:
  %failed = load i32, ptr @failures
  ret i32 %failed
}
