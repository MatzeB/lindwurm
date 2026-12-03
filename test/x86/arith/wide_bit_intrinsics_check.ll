target triple = "x86_64-unknown-linux-gnu"

declare i32 @puts(ptr)

declare i128 @clz128(i128)
declare i128 @clzu128(i128)
declare i128 @ctz128(i128)
declare i128 @ctzu128(i128)
declare i128 @pop128(i128)
declare i128 @swap128(i128)
declare i128 @reverse128(i128)
@baseline = private constant [7 x ptr] [
  ptr @clz128, ptr @clzu128, ptr @ctz128, ptr @ctzu128,
  ptr @pop128, ptr @swap128, ptr @reverse128]

declare i128 @clz128_native(i128)
declare i128 @clzu128_native(i128)
declare i128 @ctz128_native(i128)
declare i128 @ctzu128_native(i128)
declare i128 @pop128_native(i128)
declare i128 @swap128_native(i128)
declare i128 @reverse128_native(i128)
@native = private constant [7 x ptr] [
  ptr @clz128_native, ptr @clzu128_native, ptr @ctz128_native, ptr @ctzu128_native,
  ptr @pop128_native, ptr @swap128_native, ptr @reverse128_native]

@errors = private global i32 0
@clz = private constant [4 x i8] c"clz\00"
@clzu = private constant [5 x i8] c"clzu\00"
@ctz = private constant [4 x i8] c"ctz\00"
@ctzu = private constant [5 x i8] c"ctzu\00"
@pop = private constant [6 x i8] c"ctpop\00"
@swap = private constant [6 x i8] c"bswap\00"
@rev = private constant [11 x i8] c"bitreverse\00"
@names = private constant [7 x ptr] [ptr @clz, ptr @clzu, ptr @ctz, ptr @ctzu, ptr @pop, ptr @swap, ptr @rev]
@success = private constant [23 x i8] c"wide bit intrinsics ok\00"

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed

failed:
  call i32 @puts(ptr %name)
  %errors = load i32, ptr @errors
  %next = add i32 %errors, 1
  store i32 %next, ptr @errors
  br label %done

done:
  ret void
}

; Walk the input from low to high, counting bits and tracking the first
; and last ones. Compute the independent byte permutation in a second loop.
define internal void @reference(i128 %in, ptr %results) {
entry:
  br label %bit

bit:
  %i = phi i64 [ 0, %entry ], [ %next_i, %bit ]
  %word = phi i128 [ %in, %entry ], [ %next_word, %bit ]
  %leading = phi i64 [ 128, %entry ], [ %next_leading, %bit ]
  %trailing = phi i64 [ 128, %entry ], [ %next_trailing, %bit ]
  %population = phi i64 [ 0, %entry ], [ %next_population, %bit ]
  %reversed = phi i128 [ 0, %entry ], [ %next_reversed, %bit ]
  %set = trunc i128 %word to i1
  %from_top = sub i64 127, %i
  %next_leading = select i1 %set, i64 %from_top, i64 %leading
  %first = icmp eq i64 %trailing, 128
  %set_first = and i1 %set, %first
  %next_trailing = select i1 %set_first, i64 %i, i64 %trailing
  %term = zext i1 %set to i64
  %next_population = add i64 %population, %term
  %digit = zext i1 %set to i128
  %prefix = shl i128 %reversed, 1
  %next_reversed = or i128 %prefix, %digit
  %next_word = lshr i128 %word, 1
  %next_i = add i64 %i, 1
  %bits_done = icmp eq i64 %next_i, 128
  br i1 %bits_done, label %byte, label %bit

byte:
  %b = phi i64 [ 0, %bit ], [ %next_b, %byte ]
  %source = phi i128 [ %in, %bit ], [ %next_source, %byte ]
  %swapped = phi i128 [ 0, %bit ], [ %next_swapped, %byte ]
  %low_byte = and i128 %source, 255
  %byte_prefix = shl i128 %swapped, 8
  %next_swapped = or i128 %byte_prefix, %low_byte
  %next_source = lshr i128 %source, 8
  %next_b = add i64 %b, 1
  %bytes_done = icmp eq i64 %next_b, 16
  br i1 %bytes_done, label %store, label %byte

store:
  %lead = zext i64 %next_leading to i128
  %trail = zext i64 %next_trailing to i128
  %pop = zext i64 %next_population to i128
  %lead_poison = getelementptr i128, ptr %results, i64 1
  %trail_out = getelementptr i128, ptr %results, i64 2
  %trail_poison = getelementptr i128, ptr %results, i64 3
  %pop_out = getelementptr i128, ptr %results, i64 4
  %swap_out = getelementptr i128, ptr %results, i64 5
  %reverse_out = getelementptr i128, ptr %results, i64 6
  store i128 %lead, ptr %results, align 16
  store i128 %lead, ptr %lead_poison, align 16
  store i128 %trail, ptr %trail_out, align 16
  store i128 %trail, ptr %trail_poison, align 16
  store i128 %pop, ptr %pop_out, align 16
  store i128 %next_swapped, ptr %swap_out, align 16
  store i128 %next_reversed, ptr %reverse_out, align 16
  ret void
}

define internal void @check_input(ptr %forms, i128 %in) {
entry:
  %results = alloca [7 x i128], align 16
  call void @reference(i128 %in, ptr %results)
  %zero = icmp eq i128 %in, 0
  br label %test

test:
  %index = phi i64 [ 0, %entry ], [ %next, %advance ]
  %poison_slot = icmp ult i64 %index, 4
  %bit = trunc i64 %index to i1
  %poison_if_zero = and i1 %poison_slot, %bit
  %skip = and i1 %zero, %poison_if_zero
  br i1 %skip, label %advance, label %read

read:
  %target_addr = getelementptr ptr, ptr %forms, i64 %index
  %target = load ptr, ptr %target_addr, align 8
  %computed = call i128 %target(i128 %in)
  %expected_addr = getelementptr i128, ptr %results, i64 %index
  %expected = load i128, ptr %expected_addr, align 16
  %name_addr = getelementptr ptr, ptr @names, i64 %index
  %name = load ptr, ptr %name_addr, align 8
  %ok = icmp eq i128 %computed, %expected
  call void @check(i1 %ok, ptr %name)
  br label %advance

advance:
  %next = add i64 %index, 1
  %done = icmp eq i64 %next, 7
  br i1 %done, label %exit, label %test

exit:
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %use_native = icmp sgt i32 %argc, 1
  %forms = select i1 %use_native, ptr @native, ptr @baseline
  call void @check_input(ptr %forms, i128 0)
  call void @check_input(ptr %forms, i128 -1)
  call void @check_input(ptr %forms, i128 u0x8003F102DEADBEEF01456789ABCDEF10)
  call void @check_input(ptr %forms, i128 u0xFFFF000F0DA150000000000000000000)
  call void @check_input(ptr %forms, i128 u0x00000000000000000B0123456789AB00)
  br label %loop

loop:
  %mask = phi i128 [ 1, %entry ], [ %next, %loop ]
  call void @check_input(ptr %forms, i128 %mask)
  %next = shl i128 %mask, 1
  %done = icmp eq i128 %next, 0
  br i1 %done, label %finish, label %loop

finish:
  %result = load i32, ptr @errors
  %ok = icmp eq i32 %result, 0
  br i1 %ok, label %report, label %exit

report:
  call i32 @puts(ptr @success)
  br label %exit

exit:
  ret i32 %result
}
