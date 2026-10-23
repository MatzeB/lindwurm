; Committed oracle rows: input, clear-lowest-bit result, highest-bit index.
target triple = "x86_64-unknown-linux-gnu"
@cases32 = private constant [70 x [3 x i32]] [
  [3 x i32] [i32 0, i32 0, i32 63],
  [3 x i32] [i32 1, i32 0, i32 0],
  [3 x i32] [i32 2, i32 0, i32 1],
  [3 x i32] [i32 3, i32 2, i32 1],
  [3 x i32] [i32 4, i32 0, i32 2],
  [3 x i32] [i32 5, i32 4, i32 2],
  [3 x i32] [i32 6, i32 4, i32 2],
  [3 x i32] [i32 7, i32 6, i32 2],
  [3 x i32] [i32 8, i32 0, i32 3],
  [3 x i32] [i32 11, i32 10, i32 3],
  [3 x i32] [i32 16, i32 0, i32 4],
  [3 x i32] [i32 19, i32 18, i32 4],
  [3 x i32] [i32 32, i32 0, i32 5],
  [3 x i32] [i32 35, i32 34, i32 5],
  [3 x i32] [i32 64, i32 0, i32 6],
  [3 x i32] [i32 67, i32 66, i32 6],
  [3 x i32] [i32 128, i32 0, i32 7],
  [3 x i32] [i32 131, i32 130, i32 7],
  [3 x i32] [i32 256, i32 0, i32 8],
  [3 x i32] [i32 259, i32 258, i32 8],
  [3 x i32] [i32 512, i32 0, i32 9],
  [3 x i32] [i32 515, i32 514, i32 9],
  [3 x i32] [i32 1024, i32 0, i32 10],
  [3 x i32] [i32 1027, i32 1026, i32 10],
  [3 x i32] [i32 2048, i32 0, i32 11],
  [3 x i32] [i32 2051, i32 2050, i32 11],
  [3 x i32] [i32 4096, i32 0, i32 12],
  [3 x i32] [i32 4099, i32 4098, i32 12],
  [3 x i32] [i32 8192, i32 0, i32 13],
  [3 x i32] [i32 8195, i32 8194, i32 13],
  [3 x i32] [i32 16384, i32 0, i32 14],
  [3 x i32] [i32 16387, i32 16386, i32 14],
  [3 x i32] [i32 32768, i32 0, i32 15],
  [3 x i32] [i32 32771, i32 32770, i32 15],
  [3 x i32] [i32 65536, i32 0, i32 16],
  [3 x i32] [i32 65539, i32 65538, i32 16],
  [3 x i32] [i32 131072, i32 0, i32 17],
  [3 x i32] [i32 131075, i32 131074, i32 17],
  [3 x i32] [i32 262144, i32 0, i32 18],
  [3 x i32] [i32 262147, i32 262146, i32 18],
  [3 x i32] [i32 524288, i32 0, i32 19],
  [3 x i32] [i32 524291, i32 524290, i32 19],
  [3 x i32] [i32 1048576, i32 0, i32 20],
  [3 x i32] [i32 1048579, i32 1048578, i32 20],
  [3 x i32] [i32 2097152, i32 0, i32 21],
  [3 x i32] [i32 2097155, i32 2097154, i32 21],
  [3 x i32] [i32 4194304, i32 0, i32 22],
  [3 x i32] [i32 4194307, i32 4194306, i32 22],
  [3 x i32] [i32 8388608, i32 0, i32 23],
  [3 x i32] [i32 8388611, i32 8388610, i32 23],
  [3 x i32] [i32 16777216, i32 0, i32 24],
  [3 x i32] [i32 16777219, i32 16777218, i32 24],
  [3 x i32] [i32 33554432, i32 0, i32 25],
  [3 x i32] [i32 33554435, i32 33554434, i32 25],
  [3 x i32] [i32 67108864, i32 0, i32 26],
  [3 x i32] [i32 67108867, i32 67108866, i32 26],
  [3 x i32] [i32 134217728, i32 0, i32 27],
  [3 x i32] [i32 134217731, i32 134217730, i32 27],
  [3 x i32] [i32 268435456, i32 0, i32 28],
  [3 x i32] [i32 268435459, i32 268435458, i32 28],
  [3 x i32] [i32 536870912, i32 0, i32 29],
  [3 x i32] [i32 536870915, i32 536870914, i32 29],
  [3 x i32] [i32 1073741824, i32 0, i32 30],
  [3 x i32] [i32 1073741827, i32 1073741826, i32 30],
  [3 x i32] [i32 1431655765, i32 1431655764, i32 30],
  [3 x i32] [i32 2147483648, i32 0, i32 31],
  [3 x i32] [i32 2147483649, i32 2147483648, i32 31],
  [3 x i32] [i32 2147483651, i32 2147483650, i32 31],
  [3 x i32] [i32 2863311530, i32 2863311528, i32 31],
  [3 x i32] [i32 4294967295, i32 4294967294, i32 31]
]
@name_clear32 = private constant [8 x i8] c"clear32\00"
declare i32 @clear32(i32)
@name_clear_commute32 = private constant [16 x i8] c"clear_commute32\00"
declare i32 @clear_commute32(i32)
@name_clear_sub32 = private constant [12 x i8] c"clear_sub32\00"
declare i32 @clear_sub32(i32)
@name_clear_base32 = private constant [13 x i8] c"clear_base32\00"
declare i32 @clear_base32(i32)
@name_clear_shared32 = private constant [15 x i8] c"clear_shared32\00"
declare i32 @clear_shared32(i32)
@name_clear_select_eq32 = private constant [18 x i8] c"clear_select_eq32\00"
declare i32 @clear_select_eq32(i32)
@name_clear_select_sign32 = private constant [20 x i8] c"clear_select_sign32\00"
declare i32 @clear_select_sign32(i32)
@name_clear_select_positive32 = private constant [24 x i8] c"clear_select_positive32\00"
declare i32 @clear_select_positive32(i32)
@name_clear_zero32 = private constant [13 x i8] c"clear_zero32\00"
declare i1 @clear_zero32(i32)
@name_clear_nonzero32 = private constant [16 x i8] c"clear_nonzero32\00"
declare i1 @clear_nonzero32(i32)
@name_clear_sign32 = private constant [13 x i8] c"clear_sign32\00"
declare i1 @clear_sign32(i32)
@name_clear_positive32 = private constant [17 x i8] c"clear_positive32\00"
declare i1 @clear_positive32(i32)
@name_clear_small32 = private constant [14 x i8] c"clear_small32\00"
declare i1 @clear_small32(i32)
@name_index32 = private constant [8 x i8] c"index32\00"
declare i32 @index32(i32)
@name_index_base32 = private constant [13 x i8] c"index_base32\00"
declare i32 @index_base32(i32)
@name_index_fast32 = private constant [13 x i8] c"index_fast32\00"
declare i32 @index_fast32(i32)
@name_index_zero32 = private constant [13 x i8] c"index_zero32\00"
declare i32 @index_zero32(i32)
@name_index_shared32 = private constant [15 x i8] c"index_shared32\00"
declare i32 @index_shared32(i32)
@name_index_freeze32 = private constant [15 x i8] c"index_freeze32\00"
declare i32 @index_freeze32(i32)
@name_index_is_zero32 = private constant [16 x i8] c"index_is_zero32\00"
declare i1 @index_is_zero32(i32)
@name_index_wrong_mask32 = private constant [19 x i8] c"index_wrong_mask32\00"
declare i32 @index_wrong_mask32(i32)
define i32 @run32() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %done ]
  %fails = phi i32 [ 0, %entry ], [ %total, %done ]
  %p = getelementptr [70 x [3 x i32]], ptr @cases32, i64 0, i64 %i, i64 0
  %q = getelementptr i32, ptr %p, i64 1
  %t = getelementptr i32, ptr %p, i64 2
  %x = load i32, ptr %p
  %clear = load i32, ptr %q
  %index = load i32, ptr %t
  %zero = icmp eq i32 %clear, 0
  %nz = icmp ne i32 %clear, 0
  %sign = icmp slt i32 %clear, 0
  %pos = icmp sgt i32 %clear, 0
  %small = icmp ule i32 %clear, 1
  %eqsel = select i1 %zero, i32 7, i32 %clear
  %signsel = select i1 %sign, i32 7, i32 %clear
  %possel = select i1 %pos, i32 7, i32 %clear
  %dec = add i32 %x, -1
  %shared = xor i32 %clear, %dec
  %wrong = xor i32 %index, 1
  %iz = icmp eq i32 %index, 0
  %r0 = call i32 @clear32(i32 %x)
  %ok0 = icmp eq i32 %r0, %clear
  %f0 = call i32 @check(i1 %ok0, ptr @name_clear32)
  %sum0 = add i32 %fails, %f0
  %r1 = call i32 @clear_commute32(i32 %x)
  %ok1 = icmp eq i32 %r1, %clear
  %f1 = call i32 @check(i1 %ok1, ptr @name_clear_commute32)
  %sum1 = add i32 %sum0, %f1
  %r2 = call i32 @clear_sub32(i32 %x)
  %ok2 = icmp eq i32 %r2, %clear
  %f2 = call i32 @check(i1 %ok2, ptr @name_clear_sub32)
  %sum2 = add i32 %sum1, %f2
  %r3 = call i32 @clear_base32(i32 %x)
  %ok3 = icmp eq i32 %r3, %clear
  %f3 = call i32 @check(i1 %ok3, ptr @name_clear_base32)
  %sum3 = add i32 %sum2, %f3
  %r4 = call i32 @clear_shared32(i32 %x)
  %ok4 = icmp eq i32 %r4, %shared
  %f4 = call i32 @check(i1 %ok4, ptr @name_clear_shared32)
  %sum4 = add i32 %sum3, %f4
  %r5 = call i32 @clear_select_eq32(i32 %x)
  %ok5 = icmp eq i32 %r5, %eqsel
  %f5 = call i32 @check(i1 %ok5, ptr @name_clear_select_eq32)
  %sum5 = add i32 %sum4, %f5
  %r6 = call i32 @clear_select_sign32(i32 %x)
  %ok6 = icmp eq i32 %r6, %signsel
  %f6 = call i32 @check(i1 %ok6, ptr @name_clear_select_sign32)
  %sum6 = add i32 %sum5, %f6
  %r7 = call i32 @clear_select_positive32(i32 %x)
  %ok7 = icmp eq i32 %r7, %possel
  %f7 = call i32 @check(i1 %ok7, ptr @name_clear_select_positive32)
  %sum7 = add i32 %sum6, %f7
  %r8 = call i1 @clear_zero32(i32 %x)
  %ok8 = icmp eq i1 %r8, %zero
  %f8 = call i32 @check(i1 %ok8, ptr @name_clear_zero32)
  %sum8 = add i32 %sum7, %f8
  %r9 = call i1 @clear_nonzero32(i32 %x)
  %ok9 = icmp eq i1 %r9, %nz
  %f9 = call i32 @check(i1 %ok9, ptr @name_clear_nonzero32)
  %sum9 = add i32 %sum8, %f9
  %r10 = call i1 @clear_sign32(i32 %x)
  %ok10 = icmp eq i1 %r10, %sign
  %f10 = call i32 @check(i1 %ok10, ptr @name_clear_sign32)
  %sum10 = add i32 %sum9, %f10
  %r11 = call i1 @clear_positive32(i32 %x)
  %ok11 = icmp eq i1 %r11, %pos
  %f11 = call i32 @check(i1 %ok11, ptr @name_clear_positive32)
  %sum11 = add i32 %sum10, %f11
  %r12 = call i1 @clear_small32(i32 %x)
  %ok12 = icmp eq i1 %r12, %small
  %f12 = call i32 @check(i1 %ok12, ptr @name_clear_small32)
  %sum12 = add i32 %sum11, %f12
  %inputzero = icmp eq i32 %x, 0
  br i1 %inputzero, label %zeroindex, label %nonzeroindex
zeroindex:
  %zi = call i32 @index_zero32(i32 0)
  %zok = icmp eq i32 %zi, 63
  %zf = call i32 @check(i1 %zok, ptr @name_index_zero32)
  %ztotal = add i32 %sum12, %zf
  br label %done
nonzeroindex:
  %r13 = call i32 @index32(i32 %x)
  %ok13 = icmp eq i32 %r13, %index
  %f13 = call i32 @check(i1 %ok13, ptr @name_index32)
  %sum13 = add i32 %sum12, %f13
  %r14 = call i32 @index_base32(i32 %x)
  %ok14 = icmp eq i32 %r14, %index
  %f14 = call i32 @check(i1 %ok14, ptr @name_index_base32)
  %sum14 = add i32 %sum13, %f14
  %r15 = call i32 @index_fast32(i32 %x)
  %ok15 = icmp eq i32 %r15, %index
  %f15 = call i32 @check(i1 %ok15, ptr @name_index_fast32)
  %sum15 = add i32 %sum14, %f15
  %r16 = call i32 @index_zero32(i32 %x)
  %ok16 = icmp eq i32 %r16, %index
  %f16 = call i32 @check(i1 %ok16, ptr @name_index_zero32)
  %sum16 = add i32 %sum15, %f16
  %r17 = call i32 @index_shared32(i32 %x)
  %ok17 = icmp eq i32 %r17, 31
  %f17 = call i32 @check(i1 %ok17, ptr @name_index_shared32)
  %sum17 = add i32 %sum16, %f17
  %r18 = call i32 @index_freeze32(i32 %x)
  %ok18 = icmp eq i32 %r18, %index
  %f18 = call i32 @check(i1 %ok18, ptr @name_index_freeze32)
  %sum18 = add i32 %sum17, %f18
  %r19 = call i1 @index_is_zero32(i32 %x)
  %ok19 = icmp eq i1 %r19, %iz
  %f19 = call i32 @check(i1 %ok19, ptr @name_index_is_zero32)
  %sum19 = add i32 %sum18, %f19
  %r20 = call i32 @index_wrong_mask32(i32 %x)
  %ok20 = icmp eq i32 %r20, %wrong
  %f20 = call i32 @check(i1 %ok20, ptr @name_index_wrong_mask32)
  %sum20 = add i32 %sum19, %f20
  br label %done
done:
  %total = phi i32 [ %ztotal, %zeroindex ], [ %sum20, %nonzeroindex ]
  %next = add i64 %i, 1
  %end = icmp eq i64 %next, 70
  br i1 %end, label %exit, label %loop
exit:
  ret i32 %total
}
@cases64 = private constant [134 x [3 x i64]] [
  [3 x i64] [i64 0, i64 0, i64 127],
  [3 x i64] [i64 1, i64 0, i64 0],
  [3 x i64] [i64 2, i64 0, i64 1],
  [3 x i64] [i64 3, i64 2, i64 1],
  [3 x i64] [i64 4, i64 0, i64 2],
  [3 x i64] [i64 5, i64 4, i64 2],
  [3 x i64] [i64 6, i64 4, i64 2],
  [3 x i64] [i64 7, i64 6, i64 2],
  [3 x i64] [i64 8, i64 0, i64 3],
  [3 x i64] [i64 11, i64 10, i64 3],
  [3 x i64] [i64 16, i64 0, i64 4],
  [3 x i64] [i64 19, i64 18, i64 4],
  [3 x i64] [i64 32, i64 0, i64 5],
  [3 x i64] [i64 35, i64 34, i64 5],
  [3 x i64] [i64 64, i64 0, i64 6],
  [3 x i64] [i64 67, i64 66, i64 6],
  [3 x i64] [i64 128, i64 0, i64 7],
  [3 x i64] [i64 131, i64 130, i64 7],
  [3 x i64] [i64 256, i64 0, i64 8],
  [3 x i64] [i64 259, i64 258, i64 8],
  [3 x i64] [i64 512, i64 0, i64 9],
  [3 x i64] [i64 515, i64 514, i64 9],
  [3 x i64] [i64 1024, i64 0, i64 10],
  [3 x i64] [i64 1027, i64 1026, i64 10],
  [3 x i64] [i64 2048, i64 0, i64 11],
  [3 x i64] [i64 2051, i64 2050, i64 11],
  [3 x i64] [i64 4096, i64 0, i64 12],
  [3 x i64] [i64 4099, i64 4098, i64 12],
  [3 x i64] [i64 8192, i64 0, i64 13],
  [3 x i64] [i64 8195, i64 8194, i64 13],
  [3 x i64] [i64 16384, i64 0, i64 14],
  [3 x i64] [i64 16387, i64 16386, i64 14],
  [3 x i64] [i64 32768, i64 0, i64 15],
  [3 x i64] [i64 32771, i64 32770, i64 15],
  [3 x i64] [i64 65536, i64 0, i64 16],
  [3 x i64] [i64 65539, i64 65538, i64 16],
  [3 x i64] [i64 131072, i64 0, i64 17],
  [3 x i64] [i64 131075, i64 131074, i64 17],
  [3 x i64] [i64 262144, i64 0, i64 18],
  [3 x i64] [i64 262147, i64 262146, i64 18],
  [3 x i64] [i64 524288, i64 0, i64 19],
  [3 x i64] [i64 524291, i64 524290, i64 19],
  [3 x i64] [i64 1048576, i64 0, i64 20],
  [3 x i64] [i64 1048579, i64 1048578, i64 20],
  [3 x i64] [i64 2097152, i64 0, i64 21],
  [3 x i64] [i64 2097155, i64 2097154, i64 21],
  [3 x i64] [i64 4194304, i64 0, i64 22],
  [3 x i64] [i64 4194307, i64 4194306, i64 22],
  [3 x i64] [i64 8388608, i64 0, i64 23],
  [3 x i64] [i64 8388611, i64 8388610, i64 23],
  [3 x i64] [i64 16777216, i64 0, i64 24],
  [3 x i64] [i64 16777219, i64 16777218, i64 24],
  [3 x i64] [i64 33554432, i64 0, i64 25],
  [3 x i64] [i64 33554435, i64 33554434, i64 25],
  [3 x i64] [i64 67108864, i64 0, i64 26],
  [3 x i64] [i64 67108867, i64 67108866, i64 26],
  [3 x i64] [i64 134217728, i64 0, i64 27],
  [3 x i64] [i64 134217731, i64 134217730, i64 27],
  [3 x i64] [i64 268435456, i64 0, i64 28],
  [3 x i64] [i64 268435459, i64 268435458, i64 28],
  [3 x i64] [i64 536870912, i64 0, i64 29],
  [3 x i64] [i64 536870915, i64 536870914, i64 29],
  [3 x i64] [i64 1073741824, i64 0, i64 30],
  [3 x i64] [i64 1073741827, i64 1073741826, i64 30],
  [3 x i64] [i64 2147483648, i64 0, i64 31],
  [3 x i64] [i64 2147483651, i64 2147483650, i64 31],
  [3 x i64] [i64 4294967296, i64 0, i64 32],
  [3 x i64] [i64 4294967299, i64 4294967298, i64 32],
  [3 x i64] [i64 8589934592, i64 0, i64 33],
  [3 x i64] [i64 8589934595, i64 8589934594, i64 33],
  [3 x i64] [i64 17179869184, i64 0, i64 34],
  [3 x i64] [i64 17179869187, i64 17179869186, i64 34],
  [3 x i64] [i64 34359738368, i64 0, i64 35],
  [3 x i64] [i64 34359738371, i64 34359738370, i64 35],
  [3 x i64] [i64 68719476736, i64 0, i64 36],
  [3 x i64] [i64 68719476739, i64 68719476738, i64 36],
  [3 x i64] [i64 137438953472, i64 0, i64 37],
  [3 x i64] [i64 137438953475, i64 137438953474, i64 37],
  [3 x i64] [i64 274877906944, i64 0, i64 38],
  [3 x i64] [i64 274877906947, i64 274877906946, i64 38],
  [3 x i64] [i64 549755813888, i64 0, i64 39],
  [3 x i64] [i64 549755813891, i64 549755813890, i64 39],
  [3 x i64] [i64 1099511627776, i64 0, i64 40],
  [3 x i64] [i64 1099511627779, i64 1099511627778, i64 40],
  [3 x i64] [i64 2199023255552, i64 0, i64 41],
  [3 x i64] [i64 2199023255555, i64 2199023255554, i64 41],
  [3 x i64] [i64 4398046511104, i64 0, i64 42],
  [3 x i64] [i64 4398046511107, i64 4398046511106, i64 42],
  [3 x i64] [i64 8796093022208, i64 0, i64 43],
  [3 x i64] [i64 8796093022211, i64 8796093022210, i64 43],
  [3 x i64] [i64 17592186044416, i64 0, i64 44],
  [3 x i64] [i64 17592186044419, i64 17592186044418, i64 44],
  [3 x i64] [i64 35184372088832, i64 0, i64 45],
  [3 x i64] [i64 35184372088835, i64 35184372088834, i64 45],
  [3 x i64] [i64 70368744177664, i64 0, i64 46],
  [3 x i64] [i64 70368744177667, i64 70368744177666, i64 46],
  [3 x i64] [i64 140737488355328, i64 0, i64 47],
  [3 x i64] [i64 140737488355331, i64 140737488355330, i64 47],
  [3 x i64] [i64 281474976710656, i64 0, i64 48],
  [3 x i64] [i64 281474976710659, i64 281474976710658, i64 48],
  [3 x i64] [i64 562949953421312, i64 0, i64 49],
  [3 x i64] [i64 562949953421315, i64 562949953421314, i64 49],
  [3 x i64] [i64 1125899906842624, i64 0, i64 50],
  [3 x i64] [i64 1125899906842627, i64 1125899906842626, i64 50],
  [3 x i64] [i64 2251799813685248, i64 0, i64 51],
  [3 x i64] [i64 2251799813685251, i64 2251799813685250, i64 51],
  [3 x i64] [i64 4503599627370496, i64 0, i64 52],
  [3 x i64] [i64 4503599627370499, i64 4503599627370498, i64 52],
  [3 x i64] [i64 9007199254740992, i64 0, i64 53],
  [3 x i64] [i64 9007199254740995, i64 9007199254740994, i64 53],
  [3 x i64] [i64 18014398509481984, i64 0, i64 54],
  [3 x i64] [i64 18014398509481987, i64 18014398509481986, i64 54],
  [3 x i64] [i64 36028797018963968, i64 0, i64 55],
  [3 x i64] [i64 36028797018963971, i64 36028797018963970, i64 55],
  [3 x i64] [i64 72057594037927936, i64 0, i64 56],
  [3 x i64] [i64 72057594037927939, i64 72057594037927938, i64 56],
  [3 x i64] [i64 144115188075855872, i64 0, i64 57],
  [3 x i64] [i64 144115188075855875, i64 144115188075855874, i64 57],
  [3 x i64] [i64 288230376151711744, i64 0, i64 58],
  [3 x i64] [i64 288230376151711747, i64 288230376151711746, i64 58],
  [3 x i64] [i64 576460752303423488, i64 0, i64 59],
  [3 x i64] [i64 576460752303423491, i64 576460752303423490, i64 59],
  [3 x i64] [i64 1152921504606846976, i64 0, i64 60],
  [3 x i64] [i64 1152921504606846979, i64 1152921504606846978, i64 60],
  [3 x i64] [i64 2305843009213693952, i64 0, i64 61],
  [3 x i64] [i64 2305843009213693955, i64 2305843009213693954, i64 61],
  [3 x i64] [i64 4611686018427387904, i64 0, i64 62],
  [3 x i64] [i64 4611686018427387907, i64 4611686018427387906, i64 62],
  [3 x i64] [i64 6148914691236517205, i64 6148914691236517204, i64 62],
  [3 x i64] [i64 9223372036854775808, i64 0, i64 63],
  [3 x i64] [i64 9223372036854775809, i64 9223372036854775808, i64 63],
  [3 x i64] [i64 9223372036854775811, i64 9223372036854775810, i64 63],
  [3 x i64] [i64 12297829382473034410, i64 12297829382473034408, i64 63],
  [3 x i64] [i64 18446744073709551615, i64 18446744073709551614, i64 63]
]
@name_clear64 = private constant [8 x i8] c"clear64\00"
declare i64 @clear64(i64)
@name_clear_commute64 = private constant [16 x i8] c"clear_commute64\00"
declare i64 @clear_commute64(i64)
@name_clear_sub64 = private constant [12 x i8] c"clear_sub64\00"
declare i64 @clear_sub64(i64)
@name_clear_base64 = private constant [13 x i8] c"clear_base64\00"
declare i64 @clear_base64(i64)
@name_clear_shared64 = private constant [15 x i8] c"clear_shared64\00"
declare i64 @clear_shared64(i64)
@name_clear_select_eq64 = private constant [18 x i8] c"clear_select_eq64\00"
declare i64 @clear_select_eq64(i64)
@name_clear_select_sign64 = private constant [20 x i8] c"clear_select_sign64\00"
declare i64 @clear_select_sign64(i64)
@name_clear_select_positive64 = private constant [24 x i8] c"clear_select_positive64\00"
declare i64 @clear_select_positive64(i64)
@name_clear_zero64 = private constant [13 x i8] c"clear_zero64\00"
declare i1 @clear_zero64(i64)
@name_clear_nonzero64 = private constant [16 x i8] c"clear_nonzero64\00"
declare i1 @clear_nonzero64(i64)
@name_clear_sign64 = private constant [13 x i8] c"clear_sign64\00"
declare i1 @clear_sign64(i64)
@name_clear_positive64 = private constant [17 x i8] c"clear_positive64\00"
declare i1 @clear_positive64(i64)
@name_clear_small64 = private constant [14 x i8] c"clear_small64\00"
declare i1 @clear_small64(i64)
@name_index64 = private constant [8 x i8] c"index64\00"
declare i64 @index64(i64)
@name_index_base64 = private constant [13 x i8] c"index_base64\00"
declare i64 @index_base64(i64)
@name_index_fast64 = private constant [13 x i8] c"index_fast64\00"
declare i64 @index_fast64(i64)
@name_index_zero64 = private constant [13 x i8] c"index_zero64\00"
declare i64 @index_zero64(i64)
@name_index_shared64 = private constant [15 x i8] c"index_shared64\00"
declare i64 @index_shared64(i64)
@name_index_freeze64 = private constant [15 x i8] c"index_freeze64\00"
declare i64 @index_freeze64(i64)
@name_index_is_zero64 = private constant [16 x i8] c"index_is_zero64\00"
declare i1 @index_is_zero64(i64)
@name_index_wrong_mask64 = private constant [19 x i8] c"index_wrong_mask64\00"
declare i64 @index_wrong_mask64(i64)
define i32 @run64() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %done ]
  %fails = phi i32 [ 0, %entry ], [ %total, %done ]
  %p = getelementptr [134 x [3 x i64]], ptr @cases64, i64 0, i64 %i, i64 0
  %q = getelementptr i64, ptr %p, i64 1
  %t = getelementptr i64, ptr %p, i64 2
  %x = load i64, ptr %p
  %clear = load i64, ptr %q
  %index = load i64, ptr %t
  %zero = icmp eq i64 %clear, 0
  %nz = icmp ne i64 %clear, 0
  %sign = icmp slt i64 %clear, 0
  %pos = icmp sgt i64 %clear, 0
  %small = icmp ule i64 %clear, 1
  %eqsel = select i1 %zero, i64 7, i64 %clear
  %signsel = select i1 %sign, i64 7, i64 %clear
  %possel = select i1 %pos, i64 7, i64 %clear
  %dec = add i64 %x, -1
  %shared = xor i64 %clear, %dec
  %wrong = xor i64 %index, 1
  %iz = icmp eq i64 %index, 0
  %r0 = call i64 @clear64(i64 %x)
  %ok0 = icmp eq i64 %r0, %clear
  %f0 = call i32 @check(i1 %ok0, ptr @name_clear64)
  %sum0 = add i32 %fails, %f0
  %r1 = call i64 @clear_commute64(i64 %x)
  %ok1 = icmp eq i64 %r1, %clear
  %f1 = call i32 @check(i1 %ok1, ptr @name_clear_commute64)
  %sum1 = add i32 %sum0, %f1
  %r2 = call i64 @clear_sub64(i64 %x)
  %ok2 = icmp eq i64 %r2, %clear
  %f2 = call i32 @check(i1 %ok2, ptr @name_clear_sub64)
  %sum2 = add i32 %sum1, %f2
  %r3 = call i64 @clear_base64(i64 %x)
  %ok3 = icmp eq i64 %r3, %clear
  %f3 = call i32 @check(i1 %ok3, ptr @name_clear_base64)
  %sum3 = add i32 %sum2, %f3
  %r4 = call i64 @clear_shared64(i64 %x)
  %ok4 = icmp eq i64 %r4, %shared
  %f4 = call i32 @check(i1 %ok4, ptr @name_clear_shared64)
  %sum4 = add i32 %sum3, %f4
  %r5 = call i64 @clear_select_eq64(i64 %x)
  %ok5 = icmp eq i64 %r5, %eqsel
  %f5 = call i32 @check(i1 %ok5, ptr @name_clear_select_eq64)
  %sum5 = add i32 %sum4, %f5
  %r6 = call i64 @clear_select_sign64(i64 %x)
  %ok6 = icmp eq i64 %r6, %signsel
  %f6 = call i32 @check(i1 %ok6, ptr @name_clear_select_sign64)
  %sum6 = add i32 %sum5, %f6
  %r7 = call i64 @clear_select_positive64(i64 %x)
  %ok7 = icmp eq i64 %r7, %possel
  %f7 = call i32 @check(i1 %ok7, ptr @name_clear_select_positive64)
  %sum7 = add i32 %sum6, %f7
  %r8 = call i1 @clear_zero64(i64 %x)
  %ok8 = icmp eq i1 %r8, %zero
  %f8 = call i32 @check(i1 %ok8, ptr @name_clear_zero64)
  %sum8 = add i32 %sum7, %f8
  %r9 = call i1 @clear_nonzero64(i64 %x)
  %ok9 = icmp eq i1 %r9, %nz
  %f9 = call i32 @check(i1 %ok9, ptr @name_clear_nonzero64)
  %sum9 = add i32 %sum8, %f9
  %r10 = call i1 @clear_sign64(i64 %x)
  %ok10 = icmp eq i1 %r10, %sign
  %f10 = call i32 @check(i1 %ok10, ptr @name_clear_sign64)
  %sum10 = add i32 %sum9, %f10
  %r11 = call i1 @clear_positive64(i64 %x)
  %ok11 = icmp eq i1 %r11, %pos
  %f11 = call i32 @check(i1 %ok11, ptr @name_clear_positive64)
  %sum11 = add i32 %sum10, %f11
  %r12 = call i1 @clear_small64(i64 %x)
  %ok12 = icmp eq i1 %r12, %small
  %f12 = call i32 @check(i1 %ok12, ptr @name_clear_small64)
  %sum12 = add i32 %sum11, %f12
  %inputzero = icmp eq i64 %x, 0
  br i1 %inputzero, label %zeroindex, label %nonzeroindex
zeroindex:
  %zi = call i64 @index_zero64(i64 0)
  %zok = icmp eq i64 %zi, 127
  %zf = call i32 @check(i1 %zok, ptr @name_index_zero64)
  %ztotal = add i32 %sum12, %zf
  br label %done
nonzeroindex:
  %r13 = call i64 @index64(i64 %x)
  %ok13 = icmp eq i64 %r13, %index
  %f13 = call i32 @check(i1 %ok13, ptr @name_index64)
  %sum13 = add i32 %sum12, %f13
  %r14 = call i64 @index_base64(i64 %x)
  %ok14 = icmp eq i64 %r14, %index
  %f14 = call i32 @check(i1 %ok14, ptr @name_index_base64)
  %sum14 = add i32 %sum13, %f14
  %r15 = call i64 @index_fast64(i64 %x)
  %ok15 = icmp eq i64 %r15, %index
  %f15 = call i32 @check(i1 %ok15, ptr @name_index_fast64)
  %sum15 = add i32 %sum14, %f15
  %r16 = call i64 @index_zero64(i64 %x)
  %ok16 = icmp eq i64 %r16, %index
  %f16 = call i32 @check(i1 %ok16, ptr @name_index_zero64)
  %sum16 = add i32 %sum15, %f16
  %r17 = call i64 @index_shared64(i64 %x)
  %ok17 = icmp eq i64 %r17, 63
  %f17 = call i32 @check(i1 %ok17, ptr @name_index_shared64)
  %sum17 = add i32 %sum16, %f17
  %r18 = call i64 @index_freeze64(i64 %x)
  %ok18 = icmp eq i64 %r18, %index
  %f18 = call i32 @check(i1 %ok18, ptr @name_index_freeze64)
  %sum18 = add i32 %sum17, %f18
  %r19 = call i1 @index_is_zero64(i64 %x)
  %ok19 = icmp eq i1 %r19, %iz
  %f19 = call i32 @check(i1 %ok19, ptr @name_index_is_zero64)
  %sum19 = add i32 %sum18, %f19
  %r20 = call i64 @index_wrong_mask64(i64 %x)
  %ok20 = icmp eq i64 %r20, %wrong
  %f20 = call i32 @check(i1 %ok20, ptr @name_index_wrong_mask64)
  %sum20 = add i32 %sum19, %f20
  br label %done
done:
  %total = phi i32 [ %ztotal, %zeroindex ], [ %sum20, %nonzeroindex ]
  %next = add i64 %i, 1
  %end = icmp eq i64 %next, 134
  br i1 %end, label %exit, label %loop
exit:
  ret i32 %total
}
declare i32 @puts(ptr)
define void @clobber() { ret void }
define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}
define i32 @main() {
  %a = call i32 @run32()
  %b = call i32 @run64()
  %r = add i32 %a, %b
  ret i32 %r
}
