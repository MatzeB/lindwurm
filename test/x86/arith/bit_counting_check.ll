; Runs the functions of bit_counting.ll, bit_counting_v2.ll and
; bit_counting_v3.ll on every width's truncation of the values below and
; compares each count with one bit at a time. Zero is left out where it is
; poison. A failed check puts the function's name, and the exit status
; counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%entry = type { ptr, ptr, i32, i32, i32 }
@name.ctlz8 = private constant [6 x i8] c"ctlz8\00"
@name.ctlz8_poison = private constant [13 x i8] c"ctlz8_poison\00"
@name.ctlz16 = private constant [7 x i8] c"ctlz16\00"
@name.ctlz16_poison = private constant [14 x i8] c"ctlz16_poison\00"
@name.ctlz32 = private constant [7 x i8] c"ctlz32\00"
@name.ctlz64 = private constant [7 x i8] c"ctlz64\00"
@name.cttz8 = private constant [6 x i8] c"cttz8\00"
@name.cttz8_poison = private constant [13 x i8] c"cttz8_poison\00"
@name.cttz16 = private constant [7 x i8] c"cttz16\00"
@name.cttz16_poison = private constant [14 x i8] c"cttz16_poison\00"
@name.cttz32 = private constant [7 x i8] c"cttz32\00"
@name.cttz64 = private constant [7 x i8] c"cttz64\00"
@name.ctpop8 = private constant [7 x i8] c"ctpop8\00"
@name.ctpop16 = private constant [8 x i8] c"ctpop16\00"
@name.ctpop32 = private constant [8 x i8] c"ctpop32\00"
@name.ctpop64 = private constant [8 x i8] c"ctpop64\00"
@name.ctlz8_v2 = private constant [9 x i8] c"ctlz8_v2\00"
@name.ctlz8_poison_v2 = private constant [16 x i8] c"ctlz8_poison_v2\00"
@name.ctlz16_v2 = private constant [10 x i8] c"ctlz16_v2\00"
@name.ctlz16_poison_v2 = private constant [17 x i8] c"ctlz16_poison_v2\00"
@name.ctlz32_v2 = private constant [10 x i8] c"ctlz32_v2\00"
@name.ctlz64_v2 = private constant [10 x i8] c"ctlz64_v2\00"
@name.cttz8_v2 = private constant [9 x i8] c"cttz8_v2\00"
@name.cttz8_poison_v2 = private constant [16 x i8] c"cttz8_poison_v2\00"
@name.cttz16_v2 = private constant [10 x i8] c"cttz16_v2\00"
@name.cttz16_poison_v2 = private constant [17 x i8] c"cttz16_poison_v2\00"
@name.cttz32_v2 = private constant [10 x i8] c"cttz32_v2\00"
@name.cttz64_v2 = private constant [10 x i8] c"cttz64_v2\00"
@name.ctpop8_v2 = private constant [10 x i8] c"ctpop8_v2\00"
@name.ctpop16_v2 = private constant [11 x i8] c"ctpop16_v2\00"
@name.ctpop32_v2 = private constant [11 x i8] c"ctpop32_v2\00"
@name.ctpop64_v2 = private constant [11 x i8] c"ctpop64_v2\00"
@name.ctlz8_v3 = private constant [9 x i8] c"ctlz8_v3\00"
@name.ctlz8_poison_v3 = private constant [16 x i8] c"ctlz8_poison_v3\00"
@name.ctlz16_v3 = private constant [10 x i8] c"ctlz16_v3\00"
@name.ctlz16_poison_v3 = private constant [17 x i8] c"ctlz16_poison_v3\00"
@name.ctlz32_v3 = private constant [10 x i8] c"ctlz32_v3\00"
@name.ctlz64_v3 = private constant [10 x i8] c"ctlz64_v3\00"
@name.cttz8_v3 = private constant [9 x i8] c"cttz8_v3\00"
@name.cttz8_poison_v3 = private constant [16 x i8] c"cttz8_poison_v3\00"
@name.cttz16_v3 = private constant [10 x i8] c"cttz16_v3\00"
@name.cttz16_poison_v3 = private constant [17 x i8] c"cttz16_poison_v3\00"
@name.cttz32_v3 = private constant [10 x i8] c"cttz32_v3\00"
@name.cttz64_v3 = private constant [10 x i8] c"cttz64_v3\00"
@name.ctpop8_v3 = private constant [10 x i8] c"ctpop8_v3\00"
@name.ctpop16_v3 = private constant [11 x i8] c"ctpop16_v3\00"
@name.ctpop32_v3 = private constant [11 x i8] c"ctpop32_v3\00"
@name.ctpop64_v3 = private constant [11 x i8] c"ctpop64_v3\00"
@values = private constant [24 x i64] [i64 0, i64 1, i64 2, i64 3, i64 128, i64 255, i64 256, i64 32768, i64 65535, i64 65536, i64 2147483647, i64 2147483648, i64 4294967295, i64 4294967296, i64 -9223372036854775808, i64 -1, i64 81985529216486895, i64 -1085102596360827121, i64 71776119061282816, i64 6148914691236517205, i64 -6148914691236517208, i64 20014547599360, i64 -81985529216486896, i64 15728640]
@functions = private constant [48 x %entry] [
  %entry { ptr @ctlz8, ptr @name.ctlz8, i32 0, i32 8, i32 0 },
  %entry { ptr @ctlz8_poison, ptr @name.ctlz8_poison, i32 0, i32 8, i32 1 },
  %entry { ptr @ctlz16, ptr @name.ctlz16, i32 0, i32 16, i32 0 },
  %entry { ptr @ctlz16_poison, ptr @name.ctlz16_poison, i32 0, i32 16, i32 1 },
  %entry { ptr @ctlz32, ptr @name.ctlz32, i32 0, i32 32, i32 0 },
  %entry { ptr @ctlz64, ptr @name.ctlz64, i32 0, i32 64, i32 0 },
  %entry { ptr @cttz8, ptr @name.cttz8, i32 1, i32 8, i32 0 },
  %entry { ptr @cttz8_poison, ptr @name.cttz8_poison, i32 1, i32 8, i32 1 },
  %entry { ptr @cttz16, ptr @name.cttz16, i32 1, i32 16, i32 0 },
  %entry { ptr @cttz16_poison, ptr @name.cttz16_poison, i32 1, i32 16, i32 1 },
  %entry { ptr @cttz32, ptr @name.cttz32, i32 1, i32 32, i32 0 },
  %entry { ptr @cttz64, ptr @name.cttz64, i32 1, i32 64, i32 0 },
  %entry { ptr @ctpop8, ptr @name.ctpop8, i32 2, i32 8, i32 0 },
  %entry { ptr @ctpop16, ptr @name.ctpop16, i32 2, i32 16, i32 0 },
  %entry { ptr @ctpop32, ptr @name.ctpop32, i32 2, i32 32, i32 0 },
  %entry { ptr @ctpop64, ptr @name.ctpop64, i32 2, i32 64, i32 0 },
  %entry { ptr @ctlz8_v2, ptr @name.ctlz8_v2, i32 0, i32 8, i32 0 },
  %entry { ptr @ctlz8_poison_v2, ptr @name.ctlz8_poison_v2, i32 0, i32 8, i32 1 },
  %entry { ptr @ctlz16_v2, ptr @name.ctlz16_v2, i32 0, i32 16, i32 0 },
  %entry { ptr @ctlz16_poison_v2, ptr @name.ctlz16_poison_v2, i32 0, i32 16, i32 1 },
  %entry { ptr @ctlz32_v2, ptr @name.ctlz32_v2, i32 0, i32 32, i32 0 },
  %entry { ptr @ctlz64_v2, ptr @name.ctlz64_v2, i32 0, i32 64, i32 0 },
  %entry { ptr @cttz8_v2, ptr @name.cttz8_v2, i32 1, i32 8, i32 0 },
  %entry { ptr @cttz8_poison_v2, ptr @name.cttz8_poison_v2, i32 1, i32 8, i32 1 },
  %entry { ptr @cttz16_v2, ptr @name.cttz16_v2, i32 1, i32 16, i32 0 },
  %entry { ptr @cttz16_poison_v2, ptr @name.cttz16_poison_v2, i32 1, i32 16, i32 1 },
  %entry { ptr @cttz32_v2, ptr @name.cttz32_v2, i32 1, i32 32, i32 0 },
  %entry { ptr @cttz64_v2, ptr @name.cttz64_v2, i32 1, i32 64, i32 0 },
  %entry { ptr @ctpop8_v2, ptr @name.ctpop8_v2, i32 2, i32 8, i32 0 },
  %entry { ptr @ctpop16_v2, ptr @name.ctpop16_v2, i32 2, i32 16, i32 0 },
  %entry { ptr @ctpop32_v2, ptr @name.ctpop32_v2, i32 2, i32 32, i32 0 },
  %entry { ptr @ctpop64_v2, ptr @name.ctpop64_v2, i32 2, i32 64, i32 0 },
  %entry { ptr @ctlz8_v3, ptr @name.ctlz8_v3, i32 0, i32 8, i32 0 },
  %entry { ptr @ctlz8_poison_v3, ptr @name.ctlz8_poison_v3, i32 0, i32 8, i32 1 },
  %entry { ptr @ctlz16_v3, ptr @name.ctlz16_v3, i32 0, i32 16, i32 0 },
  %entry { ptr @ctlz16_poison_v3, ptr @name.ctlz16_poison_v3, i32 0, i32 16, i32 1 },
  %entry { ptr @ctlz32_v3, ptr @name.ctlz32_v3, i32 0, i32 32, i32 0 },
  %entry { ptr @ctlz64_v3, ptr @name.ctlz64_v3, i32 0, i32 64, i32 0 },
  %entry { ptr @cttz8_v3, ptr @name.cttz8_v3, i32 1, i32 8, i32 0 },
  %entry { ptr @cttz8_poison_v3, ptr @name.cttz8_poison_v3, i32 1, i32 8, i32 1 },
  %entry { ptr @cttz16_v3, ptr @name.cttz16_v3, i32 1, i32 16, i32 0 },
  %entry { ptr @cttz16_poison_v3, ptr @name.cttz16_poison_v3, i32 1, i32 16, i32 1 },
  %entry { ptr @cttz32_v3, ptr @name.cttz32_v3, i32 1, i32 32, i32 0 },
  %entry { ptr @cttz64_v3, ptr @name.cttz64_v3, i32 1, i32 64, i32 0 },
  %entry { ptr @ctpop8_v3, ptr @name.ctpop8_v3, i32 2, i32 8, i32 0 },
  %entry { ptr @ctpop16_v3, ptr @name.ctpop16_v3, i32 2, i32 16, i32 0 },
  %entry { ptr @ctpop32_v3, ptr @name.ctpop32_v3, i32 2, i32 32, i32 0 },
  %entry { ptr @ctpop64_v3, ptr @name.ctpop64_v3, i32 2, i32 64, i32 0 }
]

declare i32 @puts(ptr)
declare i8 @ctlz8(i8)
declare i8 @ctlz8_poison(i8)
declare i16 @ctlz16(i16)
declare i16 @ctlz16_poison(i16)
declare i32 @ctlz32(i32)
declare i64 @ctlz64(i64)
declare i8 @cttz8(i8)
declare i8 @cttz8_poison(i8)
declare i16 @cttz16(i16)
declare i16 @cttz16_poison(i16)
declare i32 @cttz32(i32)
declare i64 @cttz64(i64)
declare i8 @ctpop8(i8)
declare i16 @ctpop16(i16)
declare i32 @ctpop32(i32)
declare i64 @ctpop64(i64)
declare i8 @ctlz8_v2(i8)
declare i8 @ctlz8_poison_v2(i8)
declare i16 @ctlz16_v2(i16)
declare i16 @ctlz16_poison_v2(i16)
declare i32 @ctlz32_v2(i32)
declare i64 @ctlz64_v2(i64)
declare i8 @cttz8_v2(i8)
declare i8 @cttz8_poison_v2(i8)
declare i16 @cttz16_v2(i16)
declare i16 @cttz16_poison_v2(i16)
declare i32 @cttz32_v2(i32)
declare i64 @cttz64_v2(i64)
declare i8 @ctpop8_v2(i8)
declare i16 @ctpop16_v2(i16)
declare i32 @ctpop32_v2(i32)
declare i64 @ctpop64_v2(i64)
declare i8 @ctlz8_v3(i8)
declare i8 @ctlz8_poison_v3(i8)
declare i16 @ctlz16_v3(i16)
declare i16 @ctlz16_poison_v3(i16)
declare i32 @ctlz32_v3(i32)
declare i64 @ctlz64_v3(i64)
declare i8 @cttz8_v3(i8)
declare i8 @cttz8_poison_v3(i8)
declare i16 @cttz16_v3(i16)
declare i16 @cttz16_poison_v3(i16)
declare i32 @cttz32_v3(i32)
declare i64 @cttz64_v3(i64)
declare i8 @ctpop8_v3(i8)
declare i16 @ctpop16_v3(i16)
declare i32 @ctpop32_v3(i32)
declare i64 @ctpop64_v3(i64)

; The count of operation `op` (0 ctlz, 1 cttz, 2 ctpop) of the low `bits`
; bits of `x`, one bit at a time.
define i64 @reference(i32 %op, i32 %bits, i64 %x) {
entry:
  %width = zext i32 %bits to i64
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %continue ]
  %count = phi i64 [ 0, %entry ], [ %count.next, %continue ]
  %seen = phi i1 [ false, %entry ], [ %seen.next, %continue ]
  %is.lz = icmp eq i32 %op, 0
  %top = sub i64 %width, 1
  %from.top = sub i64 %top, %i
  %position = select i1 %is.lz, i64 %from.top, i64 %i
  %shifted = lshr i64 %x, %position
  %bit = trunc i64 %shifted to i1
  %is.pop = icmp eq i32 %op, 2
  %seen.next = or i1 %seen, %bit
  %stop = select i1 %is.pop, i1 false, i1 %seen.next
  %counted = select i1 %is.pop, i1 %bit, i1 true
  %add = zext i1 %counted to i64
  %count.added = add i64 %count, %add
  %count.next = select i1 %stop, i64 %count, i64 %count.added
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %width
  %leave = or i1 %done, %stop
  br i1 %leave, label %exit, label %continue
continue:
  br label %loop
exit:
  ret i64 %count.next
}

; Calls `function` with the low `bits` bits of `x`.
define i64 @count(ptr %function, i32 %bits, i64 %x) {
entry:
  switch i32 %bits, label %b64 [
    i32 8, label %b8
    i32 16, label %b16
    i32 32, label %b32
  ]
b8:
  %x8 = trunc i64 %x to i8
  %r8 = call i8 %function(i8 %x8)
  %z8 = zext i8 %r8 to i64
  ret i64 %z8
b16:
  %x16 = trunc i64 %x to i16
  %r16 = call i16 %function(i16 %x16)
  %z16 = zext i16 %r16 to i64
  ret i64 %z16
b32:
  %x32 = trunc i64 %x to i32
  %r32 = call i32 %function(i32 %x32)
  %z32 = zext i32 %r32 to i64
  ret i64 %z32
b64:
  %r64 = call i64 %function(i64 %x)
  ret i64 %r64
}

define i32 @check(ptr %name, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %1 = call i32 @puts(ptr %name)
  %2 = add i32 %failures, 1
  ret i32 %2
pass:
  ret i32 %failures
}

define i32 @main() {
entry:
  br label %function
function:
  %f = phi i64 [ 0, %entry ], [ %f.next, %function.next ]
  %failures = phi i32 [ 0, %entry ], [ %failures.value, %function.next ]
  %pointer.address = getelementptr inbounds [48 x %entry], ptr @functions, i64 0, i64 %f, i32 0
  %pointer = load ptr, ptr %pointer.address
  %name.address = getelementptr inbounds [48 x %entry], ptr @functions, i64 0, i64 %f, i32 1
  %name = load ptr, ptr %name.address
  %op.address = getelementptr inbounds [48 x %entry], ptr @functions, i64 0, i64 %f, i32 2
  %op = load i32, ptr %op.address
  %bits.address = getelementptr inbounds [48 x %entry], ptr @functions, i64 0, i64 %f, i32 3
  %bits = load i32, ptr %bits.address
  %poison.address = getelementptr inbounds [48 x %entry], ptr @functions, i64 0, i64 %f, i32 4
  %poison = load i32, ptr %poison.address
  %width = zext i32 %bits to i64
  %high = shl i64 -1, %width
  %all = xor i64 %high, -1
  %mask.wide = icmp eq i32 %bits, 64
  %mask = select i1 %mask.wide, i64 -1, i64 %all
  br label %value
value:
  %v = phi i64 [ 0, %function ], [ %v.next, %value.next ]
  %failures.v = phi i32 [ %failures, %function ], [ %failures.next, %value.next ]
  %x.address = getelementptr inbounds [24 x i64], ptr @values, i64 0, i64 %v
  %x.wide = load i64, ptr %x.address
  %x.low = and i64 %x.wide, %mask
  %x = select i1 %mask.wide, i64 %x.wide, i64 %x.low
  %zero = icmp eq i64 %x, 0
  %is.poison = icmp ne i32 %poison, 0
  %skip = and i1 %zero, %is.poison
  br i1 %skip, label %value.next, label %compare
compare:
  %expected = call i64 @reference(i32 %op, i32 %bits, i64 %x)
  %actual = call i64 @count(ptr %pointer, i32 %bits, i64 %x)
  %ok = icmp eq i64 %expected, %actual
  %failures.checked = call i32 @check(ptr %name, i1 %ok, i32 %failures.v)
  br label %value.next
value.next:
  %failures.next = phi i32 [ %failures.v, %value ], [ %failures.checked, %compare ]
  %v.next = add i64 %v, 1
  %v.done = icmp eq i64 %v.next, 24
  br i1 %v.done, label %function.next, label %value
function.next:
  %failures.value = phi i32 [ %failures.next, %value.next ]
  %f.next = add i64 %f, 1
  %f.done = icmp eq i64 %f.next, 48
  br i1 %f.done, label %exit, label %function
exit:
  ret i32 %failures.value
}
