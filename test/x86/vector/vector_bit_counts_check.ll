; Runs the functions of vector_bit_counts.ll, vector_bit_counts_ssse3.ll and
; vector_bit_counts_avx2.ll on the byte patterns below and compares each lane
; with its bits counted one at a time. A failed check puts the function's
; name, and the exit status counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%entry = type { ptr, ptr, i32, i32, i32 }

@name.ctpop_v16i8 = private constant [12 x i8] c"ctpop_v16i8\00"
@name.ctpop_v8i16 = private constant [12 x i8] c"ctpop_v8i16\00"
@name.ctpop_v4i32 = private constant [12 x i8] c"ctpop_v4i32\00"
@name.ctpop_v2i64 = private constant [12 x i8] c"ctpop_v2i64\00"
@name.ctlz_v16i8 = private constant [11 x i8] c"ctlz_v16i8\00"
@name.ctlz_v8i16 = private constant [11 x i8] c"ctlz_v8i16\00"
@name.ctlz_v4i32 = private constant [11 x i8] c"ctlz_v4i32\00"
@name.ctlz_v2i64 = private constant [11 x i8] c"ctlz_v2i64\00"
@name.cttz_v16i8 = private constant [11 x i8] c"cttz_v16i8\00"
@name.cttz_v8i16 = private constant [11 x i8] c"cttz_v8i16\00"
@name.cttz_v4i32 = private constant [11 x i8] c"cttz_v4i32\00"
@name.cttz_v2i64 = private constant [11 x i8] c"cttz_v2i64\00"
@name.ctpop_v8i32 = private constant [12 x i8] c"ctpop_v8i32\00"
@name.ctlz_v32i8 = private constant [11 x i8] c"ctlz_v32i8\00"
@name.cttz_v4i64 = private constant [11 x i8] c"cttz_v4i64\00"
@name.ctpop_v2i32 = private constant [12 x i8] c"ctpop_v2i32\00"
@name.ctlz_v8i8 = private constant [10 x i8] c"ctlz_v8i8\00"
@name.ctpop_v16i8_ssse3 = private constant [18 x i8] c"ctpop_v16i8_ssse3\00"
@name.ctpop_v8i16_ssse3 = private constant [18 x i8] c"ctpop_v8i16_ssse3\00"
@name.ctpop_v4i32_ssse3 = private constant [18 x i8] c"ctpop_v4i32_ssse3\00"
@name.ctpop_v2i64_ssse3 = private constant [18 x i8] c"ctpop_v2i64_ssse3\00"
@name.ctlz_v16i8_ssse3 = private constant [17 x i8] c"ctlz_v16i8_ssse3\00"
@name.ctlz_v8i16_ssse3 = private constant [17 x i8] c"ctlz_v8i16_ssse3\00"
@name.ctlz_v4i32_ssse3 = private constant [17 x i8] c"ctlz_v4i32_ssse3\00"
@name.ctlz_v2i64_ssse3 = private constant [17 x i8] c"ctlz_v2i64_ssse3\00"
@name.cttz_v16i8_ssse3 = private constant [17 x i8] c"cttz_v16i8_ssse3\00"
@name.cttz_v8i16_ssse3 = private constant [17 x i8] c"cttz_v8i16_ssse3\00"
@name.cttz_v4i32_ssse3 = private constant [17 x i8] c"cttz_v4i32_ssse3\00"
@name.cttz_v2i64_ssse3 = private constant [17 x i8] c"cttz_v2i64_ssse3\00"
@name.ctpop_v8i32_ssse3 = private constant [18 x i8] c"ctpop_v8i32_ssse3\00"
@name.ctlz_v32i8_ssse3 = private constant [17 x i8] c"ctlz_v32i8_ssse3\00"
@name.cttz_v4i64_ssse3 = private constant [17 x i8] c"cttz_v4i64_ssse3\00"
@name.ctpop_v2i32_ssse3 = private constant [18 x i8] c"ctpop_v2i32_ssse3\00"
@name.ctlz_v8i8_ssse3 = private constant [16 x i8] c"ctlz_v8i8_ssse3\00"
@name.ctpop_v16i8_avx2 = private constant [17 x i8] c"ctpop_v16i8_avx2\00"
@name.ctpop_v8i16_avx2 = private constant [17 x i8] c"ctpop_v8i16_avx2\00"
@name.ctpop_v4i32_avx2 = private constant [17 x i8] c"ctpop_v4i32_avx2\00"
@name.ctpop_v2i64_avx2 = private constant [17 x i8] c"ctpop_v2i64_avx2\00"
@name.ctlz_v16i8_avx2 = private constant [16 x i8] c"ctlz_v16i8_avx2\00"
@name.ctlz_v8i16_avx2 = private constant [16 x i8] c"ctlz_v8i16_avx2\00"
@name.ctlz_v4i32_avx2 = private constant [16 x i8] c"ctlz_v4i32_avx2\00"
@name.ctlz_v2i64_avx2 = private constant [16 x i8] c"ctlz_v2i64_avx2\00"
@name.cttz_v16i8_avx2 = private constant [16 x i8] c"cttz_v16i8_avx2\00"
@name.cttz_v8i16_avx2 = private constant [16 x i8] c"cttz_v8i16_avx2\00"
@name.cttz_v4i32_avx2 = private constant [16 x i8] c"cttz_v4i32_avx2\00"
@name.cttz_v2i64_avx2 = private constant [16 x i8] c"cttz_v2i64_avx2\00"
@name.ctpop_v8i32_avx2 = private constant [17 x i8] c"ctpop_v8i32_avx2\00"
@name.ctlz_v32i8_avx2 = private constant [16 x i8] c"ctlz_v32i8_avx2\00"
@name.cttz_v4i64_avx2 = private constant [16 x i8] c"cttz_v4i64_avx2\00"
@name.ctpop_v2i32_avx2 = private constant [17 x i8] c"ctpop_v2i32_avx2\00"
@name.ctlz_v8i8_avx2 = private constant [15 x i8] c"ctlz_v8i8_avx2\00"
@patterns = private constant [8 x [32 x i8]] [
  [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0],
  [32 x i8] [i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1],
  [32 x i8] [i8 0, i8 1, i8 2, i8 3, i8 4, i8 5, i8 6, i8 7, i8 8, i8 9, i8 10, i8 11, i8 12, i8 13, i8 14, i8 15, i8 16, i8 17, i8 18, i8 19, i8 20, i8 21, i8 22, i8 23, i8 24, i8 25, i8 26, i8 27, i8 28, i8 29, i8 30, i8 31],
  [32 x i8] [i8 -1, i8 -2, i8 -3, i8 -4, i8 -5, i8 -6, i8 -7, i8 -8, i8 -9, i8 -10, i8 -11, i8 -12, i8 -13, i8 -14, i8 -15, i8 -16, i8 -17, i8 -18, i8 -19, i8 -20, i8 -21, i8 -22, i8 -23, i8 -24, i8 -25, i8 -26, i8 -27, i8 -28, i8 -29, i8 -30, i8 -31, i8 -32],
  [32 x i8] [i8 11, i8 48, i8 85, i8 122, i8 -97, i8 -60, i8 -23, i8 14, i8 51, i8 88, i8 125, i8 -94, i8 -57, i8 -20, i8 17, i8 54, i8 91, i8 -128, i8 -91, i8 -54, i8 -17, i8 20, i8 57, i8 94, i8 -125, i8 -88, i8 -51, i8 -14, i8 23, i8 60, i8 97, i8 -122],
  [32 x i8] [i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -128, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -128, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -128, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -128],
  [32 x i8] [i8 0, i8 0, i8 16, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 16, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1],
  [32 x i8] [i8 0, i8 64, i8 32, i8 0, i8 8, i8 4, i8 0, i8 1, i8 -128, i8 0, i8 32, i8 16, i8 0, i8 4, i8 2, i8 0, i8 -128, i8 64, i8 0, i8 16, i8 8, i8 0, i8 2, i8 1, i8 0, i8 64, i8 32, i8 0, i8 8, i8 4, i8 0, i8 1]
]
@functions = private constant [51 x %entry] [
  %entry { ptr @ctpop_v16i8, ptr @name.ctpop_v16i8, i32 2, i32 8, i32 16 },
  %entry { ptr @ctpop_v8i16, ptr @name.ctpop_v8i16, i32 2, i32 16, i32 16 },
  %entry { ptr @ctpop_v4i32, ptr @name.ctpop_v4i32, i32 2, i32 32, i32 16 },
  %entry { ptr @ctpop_v2i64, ptr @name.ctpop_v2i64, i32 2, i32 64, i32 16 },
  %entry { ptr @ctlz_v16i8, ptr @name.ctlz_v16i8, i32 0, i32 8, i32 16 },
  %entry { ptr @ctlz_v8i16, ptr @name.ctlz_v8i16, i32 0, i32 16, i32 16 },
  %entry { ptr @ctlz_v4i32, ptr @name.ctlz_v4i32, i32 0, i32 32, i32 16 },
  %entry { ptr @ctlz_v2i64, ptr @name.ctlz_v2i64, i32 0, i32 64, i32 16 },
  %entry { ptr @cttz_v16i8, ptr @name.cttz_v16i8, i32 1, i32 8, i32 16 },
  %entry { ptr @cttz_v8i16, ptr @name.cttz_v8i16, i32 1, i32 16, i32 16 },
  %entry { ptr @cttz_v4i32, ptr @name.cttz_v4i32, i32 1, i32 32, i32 16 },
  %entry { ptr @cttz_v2i64, ptr @name.cttz_v2i64, i32 1, i32 64, i32 16 },
  %entry { ptr @ctpop_v8i32, ptr @name.ctpop_v8i32, i32 2, i32 32, i32 32 },
  %entry { ptr @ctlz_v32i8, ptr @name.ctlz_v32i8, i32 0, i32 8, i32 32 },
  %entry { ptr @cttz_v4i64, ptr @name.cttz_v4i64, i32 1, i32 64, i32 32 },
  %entry { ptr @ctpop_v2i32, ptr @name.ctpop_v2i32, i32 2, i32 32, i32 8 },
  %entry { ptr @ctlz_v8i8, ptr @name.ctlz_v8i8, i32 0, i32 8, i32 8 },
  %entry { ptr @ctpop_v16i8_ssse3, ptr @name.ctpop_v16i8_ssse3, i32 2, i32 8, i32 16 },
  %entry { ptr @ctpop_v8i16_ssse3, ptr @name.ctpop_v8i16_ssse3, i32 2, i32 16, i32 16 },
  %entry { ptr @ctpop_v4i32_ssse3, ptr @name.ctpop_v4i32_ssse3, i32 2, i32 32, i32 16 },
  %entry { ptr @ctpop_v2i64_ssse3, ptr @name.ctpop_v2i64_ssse3, i32 2, i32 64, i32 16 },
  %entry { ptr @ctlz_v16i8_ssse3, ptr @name.ctlz_v16i8_ssse3, i32 0, i32 8, i32 16 },
  %entry { ptr @ctlz_v8i16_ssse3, ptr @name.ctlz_v8i16_ssse3, i32 0, i32 16, i32 16 },
  %entry { ptr @ctlz_v4i32_ssse3, ptr @name.ctlz_v4i32_ssse3, i32 0, i32 32, i32 16 },
  %entry { ptr @ctlz_v2i64_ssse3, ptr @name.ctlz_v2i64_ssse3, i32 0, i32 64, i32 16 },
  %entry { ptr @cttz_v16i8_ssse3, ptr @name.cttz_v16i8_ssse3, i32 1, i32 8, i32 16 },
  %entry { ptr @cttz_v8i16_ssse3, ptr @name.cttz_v8i16_ssse3, i32 1, i32 16, i32 16 },
  %entry { ptr @cttz_v4i32_ssse3, ptr @name.cttz_v4i32_ssse3, i32 1, i32 32, i32 16 },
  %entry { ptr @cttz_v2i64_ssse3, ptr @name.cttz_v2i64_ssse3, i32 1, i32 64, i32 16 },
  %entry { ptr @ctpop_v8i32_ssse3, ptr @name.ctpop_v8i32_ssse3, i32 2, i32 32, i32 32 },
  %entry { ptr @ctlz_v32i8_ssse3, ptr @name.ctlz_v32i8_ssse3, i32 0, i32 8, i32 32 },
  %entry { ptr @cttz_v4i64_ssse3, ptr @name.cttz_v4i64_ssse3, i32 1, i32 64, i32 32 },
  %entry { ptr @ctpop_v2i32_ssse3, ptr @name.ctpop_v2i32_ssse3, i32 2, i32 32, i32 8 },
  %entry { ptr @ctlz_v8i8_ssse3, ptr @name.ctlz_v8i8_ssse3, i32 0, i32 8, i32 8 },
  %entry { ptr @ctpop_v16i8_avx2, ptr @name.ctpop_v16i8_avx2, i32 2, i32 8, i32 16 },
  %entry { ptr @ctpop_v8i16_avx2, ptr @name.ctpop_v8i16_avx2, i32 2, i32 16, i32 16 },
  %entry { ptr @ctpop_v4i32_avx2, ptr @name.ctpop_v4i32_avx2, i32 2, i32 32, i32 16 },
  %entry { ptr @ctpop_v2i64_avx2, ptr @name.ctpop_v2i64_avx2, i32 2, i32 64, i32 16 },
  %entry { ptr @ctlz_v16i8_avx2, ptr @name.ctlz_v16i8_avx2, i32 0, i32 8, i32 16 },
  %entry { ptr @ctlz_v8i16_avx2, ptr @name.ctlz_v8i16_avx2, i32 0, i32 16, i32 16 },
  %entry { ptr @ctlz_v4i32_avx2, ptr @name.ctlz_v4i32_avx2, i32 0, i32 32, i32 16 },
  %entry { ptr @ctlz_v2i64_avx2, ptr @name.ctlz_v2i64_avx2, i32 0, i32 64, i32 16 },
  %entry { ptr @cttz_v16i8_avx2, ptr @name.cttz_v16i8_avx2, i32 1, i32 8, i32 16 },
  %entry { ptr @cttz_v8i16_avx2, ptr @name.cttz_v8i16_avx2, i32 1, i32 16, i32 16 },
  %entry { ptr @cttz_v4i32_avx2, ptr @name.cttz_v4i32_avx2, i32 1, i32 32, i32 16 },
  %entry { ptr @cttz_v2i64_avx2, ptr @name.cttz_v2i64_avx2, i32 1, i32 64, i32 16 },
  %entry { ptr @ctpop_v8i32_avx2, ptr @name.ctpop_v8i32_avx2, i32 2, i32 32, i32 32 },
  %entry { ptr @ctlz_v32i8_avx2, ptr @name.ctlz_v32i8_avx2, i32 0, i32 8, i32 32 },
  %entry { ptr @cttz_v4i64_avx2, ptr @name.cttz_v4i64_avx2, i32 1, i32 64, i32 32 },
  %entry { ptr @ctpop_v2i32_avx2, ptr @name.ctpop_v2i32_avx2, i32 2, i32 32, i32 8 },
  %entry { ptr @ctlz_v8i8_avx2, ptr @name.ctlz_v8i8_avx2, i32 0, i32 8, i32 8 }
]
@result = global [32 x i8] zeroinitializer, align 32

declare i32 @puts(ptr)
declare void @ctpop_v16i8(ptr, ptr)
declare void @ctpop_v8i16(ptr, ptr)
declare void @ctpop_v4i32(ptr, ptr)
declare void @ctpop_v2i64(ptr, ptr)
declare void @ctlz_v16i8(ptr, ptr)
declare void @ctlz_v8i16(ptr, ptr)
declare void @ctlz_v4i32(ptr, ptr)
declare void @ctlz_v2i64(ptr, ptr)
declare void @cttz_v16i8(ptr, ptr)
declare void @cttz_v8i16(ptr, ptr)
declare void @cttz_v4i32(ptr, ptr)
declare void @cttz_v2i64(ptr, ptr)
declare void @ctpop_v8i32(ptr, ptr)
declare void @ctlz_v32i8(ptr, ptr)
declare void @cttz_v4i64(ptr, ptr)
declare void @ctpop_v2i32(ptr, ptr)
declare void @ctlz_v8i8(ptr, ptr)
declare void @ctpop_v16i8_ssse3(ptr, ptr)
declare void @ctpop_v8i16_ssse3(ptr, ptr)
declare void @ctpop_v4i32_ssse3(ptr, ptr)
declare void @ctpop_v2i64_ssse3(ptr, ptr)
declare void @ctlz_v16i8_ssse3(ptr, ptr)
declare void @ctlz_v8i16_ssse3(ptr, ptr)
declare void @ctlz_v4i32_ssse3(ptr, ptr)
declare void @ctlz_v2i64_ssse3(ptr, ptr)
declare void @cttz_v16i8_ssse3(ptr, ptr)
declare void @cttz_v8i16_ssse3(ptr, ptr)
declare void @cttz_v4i32_ssse3(ptr, ptr)
declare void @cttz_v2i64_ssse3(ptr, ptr)
declare void @ctpop_v8i32_ssse3(ptr, ptr)
declare void @ctlz_v32i8_ssse3(ptr, ptr)
declare void @cttz_v4i64_ssse3(ptr, ptr)
declare void @ctpop_v2i32_ssse3(ptr, ptr)
declare void @ctlz_v8i8_ssse3(ptr, ptr)
declare void @ctpop_v16i8_avx2(ptr, ptr)
declare void @ctpop_v8i16_avx2(ptr, ptr)
declare void @ctpop_v4i32_avx2(ptr, ptr)
declare void @ctpop_v2i64_avx2(ptr, ptr)
declare void @ctlz_v16i8_avx2(ptr, ptr)
declare void @ctlz_v8i16_avx2(ptr, ptr)
declare void @ctlz_v4i32_avx2(ptr, ptr)
declare void @ctlz_v2i64_avx2(ptr, ptr)
declare void @cttz_v16i8_avx2(ptr, ptr)
declare void @cttz_v8i16_avx2(ptr, ptr)
declare void @cttz_v4i32_avx2(ptr, ptr)
declare void @cttz_v2i64_avx2(ptr, ptr)
declare void @ctpop_v8i32_avx2(ptr, ptr)
declare void @ctlz_v32i8_avx2(ptr, ptr)
declare void @cttz_v4i64_avx2(ptr, ptr)
declare void @ctpop_v2i32_avx2(ptr, ptr)
declare void @ctlz_v8i8_avx2(ptr, ptr)

define i32 @check(ptr %name, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %1 = call i32 @puts(ptr %name)
  %2 = add i32 %failures, 1
  ret i32 %2
pass:
  ret i32 %failures
}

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

; Lane `lane` of `bits` bits at `base`, zero-extended.
define i64 @lane(ptr %base, i32 %bits, i64 %lane) {
entry:
  switch i32 %bits, label %b64 [
    i32 8, label %b8
    i32 16, label %b16
    i32 32, label %b32
  ]
b8:
  %a8 = getelementptr inbounds i8, ptr %base, i64 %lane
  %v8 = load i8, ptr %a8
  %z8 = zext i8 %v8 to i64
  ret i64 %z8
b16:
  %a16 = getelementptr inbounds i16, ptr %base, i64 %lane
  %v16 = load i16, ptr %a16, align 1
  %z16 = zext i16 %v16 to i64
  ret i64 %z16
b32:
  %a32 = getelementptr inbounds i32, ptr %base, i64 %lane
  %v32 = load i32, ptr %a32, align 1
  %z32 = zext i32 %v32 to i64
  ret i64 %z32
b64:
  %a64 = getelementptr inbounds i64, ptr %base, i64 %lane
  %v64 = load i64, ptr %a64, align 1
  ret i64 %v64
}

define i32 @main() {
entry:
  br label %function
function:
  %f = phi i64 [ 0, %entry ], [ %f.next, %function.next ]
  %failures = phi i32 [ 0, %entry ], [ %failures.pattern, %function.next ]
  %pointer.address = getelementptr inbounds [51 x %entry], ptr @functions, i64 0, i64 %f, i32 0
  %pointer = load ptr, ptr %pointer.address
  %name.address = getelementptr inbounds [51 x %entry], ptr @functions, i64 0, i64 %f, i32 1
  %name = load ptr, ptr %name.address
  %op.address = getelementptr inbounds [51 x %entry], ptr @functions, i64 0, i64 %f, i32 2
  %op = load i32, ptr %op.address
  %bits.address = getelementptr inbounds [51 x %entry], ptr @functions, i64 0, i64 %f, i32 3
  %bits = load i32, ptr %bits.address
  %size.address = getelementptr inbounds [51 x %entry], ptr @functions, i64 0, i64 %f, i32 4
  %size = load i32, ptr %size.address
  %lane.bytes = lshr i32 %bits, 3
  %lanes.32 = udiv i32 %size, %lane.bytes
  %lanes = zext i32 %lanes.32 to i64
  br label %pattern
pattern:
  %p = phi i64 [ 0, %function ], [ %p.next, %pattern.next ]
  %failures.p = phi i32 [ %failures, %function ], [ %failures.lane, %pattern.next ]
  %input = getelementptr inbounds [8 x [32 x i8]], ptr @patterns, i64 0, i64 %p
  call void %pointer(ptr @result, ptr %input)
  br label %lane.loop
lane.loop:
  %l = phi i64 [ 0, %pattern ], [ %l.next, %lane.loop ]
  %failures.l = phi i32 [ %failures.p, %pattern ], [ %failures.lane, %lane.loop ]
  %x = call i64 @lane(ptr %input, i32 %bits, i64 %l)
  %expected = call i64 @reference(i32 %op, i32 %bits, i64 %x)
  %actual = call i64 @lane(ptr @result, i32 %bits, i64 %l)
  %ok = icmp eq i64 %expected, %actual
  %failures.lane = call i32 @check(ptr %name, i1 %ok, i32 %failures.l)
  %l.next = add i64 %l, 1
  %l.done = icmp eq i64 %l.next, %lanes
  br i1 %l.done, label %pattern.next, label %lane.loop
pattern.next:
  %p.next = add i64 %p, 1
  %p.done = icmp eq i64 %p.next, 8
  br i1 %p.done, label %function.next, label %pattern
function.next:
  %failures.pattern = phi i32 [ %failures.lane, %pattern.next ]
  %f.next = add i64 %f, 1
  %f.done = icmp eq i64 %f.next, 51
  br i1 %f.done, label %exit, label %function
exit:
  ret i32 %failures.pattern
}
