target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

declare float @short_float(ptr, ptr)

@label0 = private constant [19 x i8] c"short_float.scalar\00"

@label1 = private constant [18 x i8] c"short_float.lane0\00"

@label2 = private constant [18 x i8] c"short_float.lane1\00"

@label3 = private constant [24 x i8] c"short_float.store-width\00"

declare float @xmm_float(ptr, ptr)

@label4 = private constant [17 x i8] c"xmm_float.scalar\00"

@label5 = private constant [16 x i8] c"xmm_float.lane0\00"

@label6 = private constant [16 x i8] c"xmm_float.lane1\00"

@label7 = private constant [16 x i8] c"xmm_float.lane2\00"

@label8 = private constant [16 x i8] c"xmm_float.lane3\00"

@label9 = private constant [22 x i8] c"xmm_float.store-width\00"

declare float @ymm_float(ptr, ptr)

@label10 = private constant [17 x i8] c"ymm_float.scalar\00"

@label11 = private constant [16 x i8] c"ymm_float.lane0\00"

@label12 = private constant [16 x i8] c"ymm_float.lane1\00"

@label13 = private constant [16 x i8] c"ymm_float.lane2\00"

@label14 = private constant [16 x i8] c"ymm_float.lane3\00"

@label15 = private constant [16 x i8] c"ymm_float.lane4\00"

@label16 = private constant [16 x i8] c"ymm_float.lane5\00"

@label17 = private constant [16 x i8] c"ymm_float.lane6\00"

@label18 = private constant [16 x i8] c"ymm_float.lane7\00"

@label19 = private constant [22 x i8] c"ymm_float.store-width\00"

declare double @xmm_double(ptr, ptr)

@label20 = private constant [18 x i8] c"xmm_double.scalar\00"

@label21 = private constant [17 x i8] c"xmm_double.lane0\00"

@label22 = private constant [17 x i8] c"xmm_double.lane1\00"

@label23 = private constant [23 x i8] c"xmm_double.store-width\00"

declare double @ymm_double(ptr, ptr)

@label24 = private constant [18 x i8] c"ymm_double.scalar\00"

@label25 = private constant [17 x i8] c"ymm_double.lane0\00"

@label26 = private constant [17 x i8] c"ymm_double.lane1\00"

@label27 = private constant [17 x i8] c"ymm_double.lane2\00"

@label28 = private constant [17 x i8] c"ymm_double.lane3\00"

@label29 = private constant [23 x i8] c"ymm_double.store-width\00"

declare float @alias_float(ptr, ptr, ptr)

@label30 = private constant [19 x i8] c"alias_float.scalar\00"

@label31 = private constant [18 x i8] c"alias_float.lane0\00"

@label32 = private constant [18 x i8] c"alias_float.lane1\00"

@label33 = private constant [18 x i8] c"alias_float.lane2\00"

@label34 = private constant [18 x i8] c"alias_float.lane3\00"

@label35 = private constant [24 x i8] c"alias_float.store-width\00"

declare double @alias_double(ptr, ptr, ptr)

@label36 = private constant [20 x i8] c"alias_double.scalar\00"

@label37 = private constant [19 x i8] c"alias_double.lane0\00"

@label38 = private constant [19 x i8] c"alias_double.lane1\00"

@label39 = private constant [19 x i8] c"alias_double.lane2\00"

@label40 = private constant [19 x i8] c"alias_double.lane3\00"

@label41 = private constant [25 x i8] c"alias_double.store-width\00"

declare double @call_double(ptr, ptr)

@label42 = private constant [19 x i8] c"call_double.scalar\00"

@label43 = private constant [18 x i8] c"call_double.lane0\00"

@label44 = private constant [18 x i8] c"call_double.lane1\00"

@label45 = private constant [18 x i8] c"call_double.lane2\00"

@label46 = private constant [18 x i8] c"call_double.lane3\00"

@label47 = private constant [24 x i8] c"call_double.store-width\00"

declare float @volatile_float(ptr, ptr)

@label48 = private constant [22 x i8] c"volatile_float.scalar\00"

@label49 = private constant [21 x i8] c"volatile_float.lane0\00"

@label50 = private constant [21 x i8] c"volatile_float.lane1\00"

@label51 = private constant [21 x i8] c"volatile_float.lane2\00"

@label52 = private constant [21 x i8] c"volatile_float.lane3\00"

@label53 = private constant [27 x i8] c"volatile_float.store-width\00"

declare double @volatile_double(ptr, ptr)

@label54 = private constant [23 x i8] c"volatile_double.scalar\00"

@label55 = private constant [22 x i8] c"volatile_double.lane0\00"

@label56 = private constant [22 x i8] c"volatile_double.lane1\00"

@label57 = private constant [22 x i8] c"volatile_double.lane2\00"

@label58 = private constant [22 x i8] c"volatile_double.lane3\00"

@label59 = private constant [28 x i8] c"volatile_double.store-width\00"

declare float @sse2_float(ptr, ptr)

@label60 = private constant [18 x i8] c"sse2_float.scalar\00"

@label61 = private constant [17 x i8] c"sse2_float.lane0\00"

@label62 = private constant [17 x i8] c"sse2_float.lane1\00"

@label63 = private constant [17 x i8] c"sse2_float.lane2\00"

@label64 = private constant [17 x i8] c"sse2_float.lane3\00"

@label65 = private constant [23 x i8] c"sse2_float.store-width\00"

declare double @sse2_double(ptr, ptr)

@label66 = private constant [19 x i8] c"sse2_double.scalar\00"

@label67 = private constant [18 x i8] c"sse2_double.lane0\00"

@label68 = private constant [18 x i8] c"sse2_double.lane1\00"

@label69 = private constant [24 x i8] c"sse2_double.store-width\00"

declare double @mixed_widths(ptr, ptr, ptr, ptr)

declare void @cross_block(ptr, ptr, i1)

declare void @partial_mask(ptr, ptr)

@label70 = private constant [13 x i8] c"mixed.scalar\00"

@label71 = private constant [11 x i8] c"mixedwide0\00"

@label72 = private constant [11 x i8] c"mixedwide1\00"

@label73 = private constant [11 x i8] c"mixedwide2\00"

@label74 = private constant [11 x i8] c"mixedwide3\00"

@label75 = private constant [13 x i8] c"mixednarrow0\00"

@label76 = private constant [13 x i8] c"mixednarrow1\00"

@label77 = private constant [7 x i8] c"cross0\00"

@label78 = private constant [7 x i8] c"cross1\00"

@label79 = private constant [7 x i8] c"cross2\00"

@label80 = private constant [7 x i8] c"cross3\00"

@label81 = private constant [9 x i8] c"partial0\00"

@label82 = private constant [9 x i8] c"partial2\00"

declare ptr @mmap(ptr, i64, i32, i32, i32, i64)

declare i32 @mprotect(ptr, i64, i32)

declare i32 @munmap(ptr, i64)

@label83 = private constant [14 x i8] c"read-width-32\00"

@label84 = private constant [14 x i8] c"read-width-64\00"

define i32 @main() {
  %p = alloca double, align 8
  %out = alloca [9 x i64], align 32
  %narrow = alloca [2 x double], align 16
  store i32 2143363909, ptr %p, align 1
  %end0 = getelementptr i8, ptr %out, i64 8
  store i64 123456789, ptr %end0, align 1
  %r0 = call float @short_float(ptr %p, ptr %out)
  %bits0 = bitcast float %r0 to i32
  %same0 = icmp eq i32 %bits0, 2143363909
  %failure0 = call i32 @check(i1 %same0, ptr @label0)
  %n0l0p = getelementptr i32, ptr %out, i64 0
  %n0l0v = load i32, ptr %n0l0p, align 1
  %n0l0ok = icmp eq i32 %n0l0v, 2143363909
  %failure1 = call i32 @check(i1 %n0l0ok, ptr @label1)
  %n0l1p = getelementptr i32, ptr %out, i64 1
  %n0l1v = load i32, ptr %n0l1p, align 1
  %n0l1ok = icmp eq i32 %n0l1v, 2143363909
  %failure2 = call i32 @check(i1 %n0l1ok, ptr @label2)
  %guard0 = load i64, ptr %end0, align 1
  %guardok0 = icmp eq i64 %guard0, 123456789
  %failure3 = call i32 @check(i1 %guardok0, ptr @label3)
  store i32 2143363909, ptr %p, align 1
  %end1 = getelementptr i8, ptr %out, i64 16
  store i64 123456789, ptr %end1, align 1
  %r1 = call float @xmm_float(ptr %p, ptr %out)
  %bits1 = bitcast float %r1 to i32
  %same1 = icmp eq i32 %bits1, 2143363909
  %failure4 = call i32 @check(i1 %same1, ptr @label4)
  %n1l0p = getelementptr i32, ptr %out, i64 0
  %n1l0v = load i32, ptr %n1l0p, align 1
  %n1l0ok = icmp eq i32 %n1l0v, 2143363909
  %failure5 = call i32 @check(i1 %n1l0ok, ptr @label5)
  %n1l1p = getelementptr i32, ptr %out, i64 1
  %n1l1v = load i32, ptr %n1l1p, align 1
  %n1l1ok = icmp eq i32 %n1l1v, 2143363909
  %failure6 = call i32 @check(i1 %n1l1ok, ptr @label6)
  %n1l2p = getelementptr i32, ptr %out, i64 2
  %n1l2v = load i32, ptr %n1l2p, align 1
  %n1l2ok = icmp eq i32 %n1l2v, 2143363909
  %failure7 = call i32 @check(i1 %n1l2ok, ptr @label7)
  %n1l3p = getelementptr i32, ptr %out, i64 3
  %n1l3v = load i32, ptr %n1l3p, align 1
  %n1l3ok = icmp eq i32 %n1l3v, 2143363909
  %failure8 = call i32 @check(i1 %n1l3ok, ptr @label8)
  %guard1 = load i64, ptr %end1, align 1
  %guardok1 = icmp eq i64 %guard1, 123456789
  %failure9 = call i32 @check(i1 %guardok1, ptr @label9)
  store i32 2143363909, ptr %p, align 1
  %end2 = getelementptr i8, ptr %out, i64 32
  store i64 123456789, ptr %end2, align 1
  %r2 = call float @ymm_float(ptr %p, ptr %out)
  %bits2 = bitcast float %r2 to i32
  %same2 = icmp eq i32 %bits2, 2143363909
  %failure10 = call i32 @check(i1 %same2, ptr @label10)
  %n2l0p = getelementptr i32, ptr %out, i64 0
  %n2l0v = load i32, ptr %n2l0p, align 1
  %n2l0ok = icmp eq i32 %n2l0v, 2143363909
  %failure11 = call i32 @check(i1 %n2l0ok, ptr @label11)
  %n2l1p = getelementptr i32, ptr %out, i64 1
  %n2l1v = load i32, ptr %n2l1p, align 1
  %n2l1ok = icmp eq i32 %n2l1v, 2143363909
  %failure12 = call i32 @check(i1 %n2l1ok, ptr @label12)
  %n2l2p = getelementptr i32, ptr %out, i64 2
  %n2l2v = load i32, ptr %n2l2p, align 1
  %n2l2ok = icmp eq i32 %n2l2v, 2143363909
  %failure13 = call i32 @check(i1 %n2l2ok, ptr @label13)
  %n2l3p = getelementptr i32, ptr %out, i64 3
  %n2l3v = load i32, ptr %n2l3p, align 1
  %n2l3ok = icmp eq i32 %n2l3v, 2143363909
  %failure14 = call i32 @check(i1 %n2l3ok, ptr @label14)
  %n2l4p = getelementptr i32, ptr %out, i64 4
  %n2l4v = load i32, ptr %n2l4p, align 1
  %n2l4ok = icmp eq i32 %n2l4v, 2143363909
  %failure15 = call i32 @check(i1 %n2l4ok, ptr @label15)
  %n2l5p = getelementptr i32, ptr %out, i64 5
  %n2l5v = load i32, ptr %n2l5p, align 1
  %n2l5ok = icmp eq i32 %n2l5v, 2143363909
  %failure16 = call i32 @check(i1 %n2l5ok, ptr @label16)
  %n2l6p = getelementptr i32, ptr %out, i64 6
  %n2l6v = load i32, ptr %n2l6p, align 1
  %n2l6ok = icmp eq i32 %n2l6v, 2143363909
  %failure17 = call i32 @check(i1 %n2l6ok, ptr @label17)
  %n2l7p = getelementptr i32, ptr %out, i64 7
  %n2l7v = load i32, ptr %n2l7p, align 1
  %n2l7ok = icmp eq i32 %n2l7v, 2143363909
  %failure18 = call i32 @check(i1 %n2l7ok, ptr @label18)
  %guard2 = load i64, ptr %end2, align 1
  %guardok2 = icmp eq i64 %guard2, 123456789
  %failure19 = call i32 @check(i1 %guardok2, ptr @label19)
  store i64 18444492274201286264, ptr %p, align 1
  %end3 = getelementptr i8, ptr %out, i64 16
  store i64 123456789, ptr %end3, align 1
  %r3 = call double @xmm_double(ptr %p, ptr %out)
  %bits3 = bitcast double %r3 to i64
  %same3 = icmp eq i64 %bits3, 18444492274201286264
  %failure20 = call i32 @check(i1 %same3, ptr @label20)
  %n3l0p = getelementptr i64, ptr %out, i64 0
  %n3l0v = load i64, ptr %n3l0p, align 1
  %n3l0ok = icmp eq i64 %n3l0v, 18444492274201286264
  %failure21 = call i32 @check(i1 %n3l0ok, ptr @label21)
  %n3l1p = getelementptr i64, ptr %out, i64 1
  %n3l1v = load i64, ptr %n3l1p, align 1
  %n3l1ok = icmp eq i64 %n3l1v, 18444492274201286264
  %failure22 = call i32 @check(i1 %n3l1ok, ptr @label22)
  %guard3 = load i64, ptr %end3, align 1
  %guardok3 = icmp eq i64 %guard3, 123456789
  %failure23 = call i32 @check(i1 %guardok3, ptr @label23)
  store i64 18444492274201286264, ptr %p, align 1
  %end4 = getelementptr i8, ptr %out, i64 32
  store i64 123456789, ptr %end4, align 1
  %r4 = call double @ymm_double(ptr %p, ptr %out)
  %bits4 = bitcast double %r4 to i64
  %same4 = icmp eq i64 %bits4, 18444492274201286264
  %failure24 = call i32 @check(i1 %same4, ptr @label24)
  %n4l0p = getelementptr i64, ptr %out, i64 0
  %n4l0v = load i64, ptr %n4l0p, align 1
  %n4l0ok = icmp eq i64 %n4l0v, 18444492274201286264
  %failure25 = call i32 @check(i1 %n4l0ok, ptr @label25)
  %n4l1p = getelementptr i64, ptr %out, i64 1
  %n4l1v = load i64, ptr %n4l1p, align 1
  %n4l1ok = icmp eq i64 %n4l1v, 18444492274201286264
  %failure26 = call i32 @check(i1 %n4l1ok, ptr @label26)
  %n4l2p = getelementptr i64, ptr %out, i64 2
  %n4l2v = load i64, ptr %n4l2p, align 1
  %n4l2ok = icmp eq i64 %n4l2v, 18444492274201286264
  %failure27 = call i32 @check(i1 %n4l2ok, ptr @label27)
  %n4l3p = getelementptr i64, ptr %out, i64 3
  %n4l3v = load i64, ptr %n4l3p, align 1
  %n4l3ok = icmp eq i64 %n4l3v, 18444492274201286264
  %failure28 = call i32 @check(i1 %n4l3ok, ptr @label28)
  %guard4 = load i64, ptr %end4, align 1
  %guardok4 = icmp eq i64 %guard4, 123456789
  %failure29 = call i32 @check(i1 %guardok4, ptr @label29)
  store i32 2143363909, ptr %p, align 1
  %end5 = getelementptr i8, ptr %out, i64 16
  store i64 123456789, ptr %end5, align 1
  %r5 = call float @alias_float(ptr %p, ptr %out, ptr %p)
  %bits5 = bitcast float %r5 to i32
  %same5 = icmp eq i32 %bits5, 2143363909
  %failure30 = call i32 @check(i1 %same5, ptr @label30)
  %n5l0p = getelementptr i32, ptr %out, i64 0
  %n5l0v = load i32, ptr %n5l0p, align 1
  %n5l0ok = icmp eq i32 %n5l0v, 2143363909
  %failure31 = call i32 @check(i1 %n5l0ok, ptr @label31)
  %n5l1p = getelementptr i32, ptr %out, i64 1
  %n5l1v = load i32, ptr %n5l1p, align 1
  %n5l1ok = icmp eq i32 %n5l1v, 2143363909
  %failure32 = call i32 @check(i1 %n5l1ok, ptr @label32)
  %n5l2p = getelementptr i32, ptr %out, i64 2
  %n5l2v = load i32, ptr %n5l2p, align 1
  %n5l2ok = icmp eq i32 %n5l2v, 2143363909
  %failure33 = call i32 @check(i1 %n5l2ok, ptr @label33)
  %n5l3p = getelementptr i32, ptr %out, i64 3
  %n5l3v = load i32, ptr %n5l3p, align 1
  %n5l3ok = icmp eq i32 %n5l3v, 2143363909
  %failure34 = call i32 @check(i1 %n5l3ok, ptr @label34)
  %guard5 = load i64, ptr %end5, align 1
  %guardok5 = icmp eq i64 %guard5, 123456789
  %failure35 = call i32 @check(i1 %guardok5, ptr @label35)
  store i64 18444492274201286264, ptr %p, align 1
  %end6 = getelementptr i8, ptr %out, i64 32
  store i64 123456789, ptr %end6, align 1
  %r6 = call double @alias_double(ptr %p, ptr %out, ptr %p)
  %bits6 = bitcast double %r6 to i64
  %same6 = icmp eq i64 %bits6, 18444492274201286264
  %failure36 = call i32 @check(i1 %same6, ptr @label36)
  %n6l0p = getelementptr i64, ptr %out, i64 0
  %n6l0v = load i64, ptr %n6l0p, align 1
  %n6l0ok = icmp eq i64 %n6l0v, 18444492274201286264
  %failure37 = call i32 @check(i1 %n6l0ok, ptr @label37)
  %n6l1p = getelementptr i64, ptr %out, i64 1
  %n6l1v = load i64, ptr %n6l1p, align 1
  %n6l1ok = icmp eq i64 %n6l1v, 18444492274201286264
  %failure38 = call i32 @check(i1 %n6l1ok, ptr @label38)
  %n6l2p = getelementptr i64, ptr %out, i64 2
  %n6l2v = load i64, ptr %n6l2p, align 1
  %n6l2ok = icmp eq i64 %n6l2v, 18444492274201286264
  %failure39 = call i32 @check(i1 %n6l2ok, ptr @label39)
  %n6l3p = getelementptr i64, ptr %out, i64 3
  %n6l3v = load i64, ptr %n6l3p, align 1
  %n6l3ok = icmp eq i64 %n6l3v, 18444492274201286264
  %failure40 = call i32 @check(i1 %n6l3ok, ptr @label40)
  %guard6 = load i64, ptr %end6, align 1
  %guardok6 = icmp eq i64 %guard6, 123456789
  %failure41 = call i32 @check(i1 %guardok6, ptr @label41)
  store i64 18444492274201286264, ptr %p, align 1
  %end7 = getelementptr i8, ptr %out, i64 32
  store i64 123456789, ptr %end7, align 1
  %r7 = call double @call_double(ptr %p, ptr %out)
  %bits7 = bitcast double %r7 to i64
  %same7 = icmp eq i64 %bits7, 18444492274201286264
  %failure42 = call i32 @check(i1 %same7, ptr @label42)
  %n7l0p = getelementptr i64, ptr %out, i64 0
  %n7l0v = load i64, ptr %n7l0p, align 1
  %n7l0ok = icmp eq i64 %n7l0v, 18444492274201286264
  %failure43 = call i32 @check(i1 %n7l0ok, ptr @label43)
  %n7l1p = getelementptr i64, ptr %out, i64 1
  %n7l1v = load i64, ptr %n7l1p, align 1
  %n7l1ok = icmp eq i64 %n7l1v, 18444492274201286264
  %failure44 = call i32 @check(i1 %n7l1ok, ptr @label44)
  %n7l2p = getelementptr i64, ptr %out, i64 2
  %n7l2v = load i64, ptr %n7l2p, align 1
  %n7l2ok = icmp eq i64 %n7l2v, 18444492274201286264
  %failure45 = call i32 @check(i1 %n7l2ok, ptr @label45)
  %n7l3p = getelementptr i64, ptr %out, i64 3
  %n7l3v = load i64, ptr %n7l3p, align 1
  %n7l3ok = icmp eq i64 %n7l3v, 18444492274201286264
  %failure46 = call i32 @check(i1 %n7l3ok, ptr @label46)
  %guard7 = load i64, ptr %end7, align 1
  %guardok7 = icmp eq i64 %guard7, 123456789
  %failure47 = call i32 @check(i1 %guardok7, ptr @label47)
  store i32 2143363909, ptr %p, align 1
  %end8 = getelementptr i8, ptr %out, i64 16
  store i64 123456789, ptr %end8, align 1
  %r8 = call float @volatile_float(ptr %p, ptr %out)
  %bits8 = bitcast float %r8 to i32
  %same8 = icmp eq i32 %bits8, 2143363909
  %failure48 = call i32 @check(i1 %same8, ptr @label48)
  %n8l0p = getelementptr i32, ptr %out, i64 0
  %n8l0v = load i32, ptr %n8l0p, align 1
  %n8l0ok = icmp eq i32 %n8l0v, 2143363909
  %failure49 = call i32 @check(i1 %n8l0ok, ptr @label49)
  %n8l1p = getelementptr i32, ptr %out, i64 1
  %n8l1v = load i32, ptr %n8l1p, align 1
  %n8l1ok = icmp eq i32 %n8l1v, 2143363909
  %failure50 = call i32 @check(i1 %n8l1ok, ptr @label50)
  %n8l2p = getelementptr i32, ptr %out, i64 2
  %n8l2v = load i32, ptr %n8l2p, align 1
  %n8l2ok = icmp eq i32 %n8l2v, 2143363909
  %failure51 = call i32 @check(i1 %n8l2ok, ptr @label51)
  %n8l3p = getelementptr i32, ptr %out, i64 3
  %n8l3v = load i32, ptr %n8l3p, align 1
  %n8l3ok = icmp eq i32 %n8l3v, 2143363909
  %failure52 = call i32 @check(i1 %n8l3ok, ptr @label52)
  %guard8 = load i64, ptr %end8, align 1
  %guardok8 = icmp eq i64 %guard8, 123456789
  %failure53 = call i32 @check(i1 %guardok8, ptr @label53)
  store i64 18444492274201286264, ptr %p, align 1
  %end9 = getelementptr i8, ptr %out, i64 32
  store i64 123456789, ptr %end9, align 1
  %r9 = call double @volatile_double(ptr %p, ptr %out)
  %bits9 = bitcast double %r9 to i64
  %same9 = icmp eq i64 %bits9, 18444492274201286264
  %failure54 = call i32 @check(i1 %same9, ptr @label54)
  %n9l0p = getelementptr i64, ptr %out, i64 0
  %n9l0v = load i64, ptr %n9l0p, align 1
  %n9l0ok = icmp eq i64 %n9l0v, 18444492274201286264
  %failure55 = call i32 @check(i1 %n9l0ok, ptr @label55)
  %n9l1p = getelementptr i64, ptr %out, i64 1
  %n9l1v = load i64, ptr %n9l1p, align 1
  %n9l1ok = icmp eq i64 %n9l1v, 18444492274201286264
  %failure56 = call i32 @check(i1 %n9l1ok, ptr @label56)
  %n9l2p = getelementptr i64, ptr %out, i64 2
  %n9l2v = load i64, ptr %n9l2p, align 1
  %n9l2ok = icmp eq i64 %n9l2v, 18444492274201286264
  %failure57 = call i32 @check(i1 %n9l2ok, ptr @label57)
  %n9l3p = getelementptr i64, ptr %out, i64 3
  %n9l3v = load i64, ptr %n9l3p, align 1
  %n9l3ok = icmp eq i64 %n9l3v, 18444492274201286264
  %failure58 = call i32 @check(i1 %n9l3ok, ptr @label58)
  %guard9 = load i64, ptr %end9, align 1
  %guardok9 = icmp eq i64 %guard9, 123456789
  %failure59 = call i32 @check(i1 %guardok9, ptr @label59)
  store i32 2143363909, ptr %p, align 1
  %end10 = getelementptr i8, ptr %out, i64 16
  store i64 123456789, ptr %end10, align 1
  %r10 = call float @sse2_float(ptr %p, ptr %out)
  %bits10 = bitcast float %r10 to i32
  %same10 = icmp eq i32 %bits10, 2143363909
  %failure60 = call i32 @check(i1 %same10, ptr @label60)
  %n10l0p = getelementptr i32, ptr %out, i64 0
  %n10l0v = load i32, ptr %n10l0p, align 1
  %n10l0ok = icmp eq i32 %n10l0v, 2143363909
  %failure61 = call i32 @check(i1 %n10l0ok, ptr @label61)
  %n10l1p = getelementptr i32, ptr %out, i64 1
  %n10l1v = load i32, ptr %n10l1p, align 1
  %n10l1ok = icmp eq i32 %n10l1v, 2143363909
  %failure62 = call i32 @check(i1 %n10l1ok, ptr @label62)
  %n10l2p = getelementptr i32, ptr %out, i64 2
  %n10l2v = load i32, ptr %n10l2p, align 1
  %n10l2ok = icmp eq i32 %n10l2v, 2143363909
  %failure63 = call i32 @check(i1 %n10l2ok, ptr @label63)
  %n10l3p = getelementptr i32, ptr %out, i64 3
  %n10l3v = load i32, ptr %n10l3p, align 1
  %n10l3ok = icmp eq i32 %n10l3v, 2143363909
  %failure64 = call i32 @check(i1 %n10l3ok, ptr @label64)
  %guard10 = load i64, ptr %end10, align 1
  %guardok10 = icmp eq i64 %guard10, 123456789
  %failure65 = call i32 @check(i1 %guardok10, ptr @label65)
  store i64 18444492274201286264, ptr %p, align 1
  %end11 = getelementptr i8, ptr %out, i64 16
  store i64 123456789, ptr %end11, align 1
  %r11 = call double @sse2_double(ptr %p, ptr %out)
  %bits11 = bitcast double %r11 to i64
  %same11 = icmp eq i64 %bits11, 18444492274201286264
  %failure66 = call i32 @check(i1 %same11, ptr @label66)
  %n11l0p = getelementptr i64, ptr %out, i64 0
  %n11l0v = load i64, ptr %n11l0p, align 1
  %n11l0ok = icmp eq i64 %n11l0v, 18444492274201286264
  %failure67 = call i32 @check(i1 %n11l0ok, ptr @label67)
  %n11l1p = getelementptr i64, ptr %out, i64 1
  %n11l1v = load i64, ptr %n11l1p, align 1
  %n11l1ok = icmp eq i64 %n11l1v, 18444492274201286264
  %failure68 = call i32 @check(i1 %n11l1ok, ptr @label68)
  %guard11 = load i64, ptr %end11, align 1
  %guardok11 = icmp eq i64 %guard11, 123456789
  %failure69 = call i32 @check(i1 %guardok11, ptr @label69)
  store i64 9223372036854775808, ptr %p
  %mixed = call double @mixed_widths(ptr %p, ptr %out, ptr %narrow, ptr %p)
  %mixedbits = bitcast double %mixed to i64
  %mixedok = icmp eq i64 %mixedbits, 9223372036854775808
  %failure70 = call i32 @check(i1 %mixedok, ptr @label70)
  %mixedwide0p = getelementptr i64, ptr %out, i64 0
  %mixedwide0v = load i64, ptr %mixedwide0p
  %mixedwide0ok = icmp eq i64 %mixedwide0v, 9223372036854775808
  %failure71 = call i32 @check(i1 %mixedwide0ok, ptr @label71)
  %mixedwide1p = getelementptr i64, ptr %out, i64 1
  %mixedwide1v = load i64, ptr %mixedwide1p
  %mixedwide1ok = icmp eq i64 %mixedwide1v, 9223372036854775808
  %failure72 = call i32 @check(i1 %mixedwide1ok, ptr @label72)
  %mixedwide2p = getelementptr i64, ptr %out, i64 2
  %mixedwide2v = load i64, ptr %mixedwide2p
  %mixedwide2ok = icmp eq i64 %mixedwide2v, 9223372036854775808
  %failure73 = call i32 @check(i1 %mixedwide2ok, ptr @label73)
  %mixedwide3p = getelementptr i64, ptr %out, i64 3
  %mixedwide3v = load i64, ptr %mixedwide3p
  %mixedwide3ok = icmp eq i64 %mixedwide3v, 9223372036854775808
  %failure74 = call i32 @check(i1 %mixedwide3ok, ptr @label74)
  %mixednarrow0p = getelementptr i64, ptr %narrow, i64 0
  %mixednarrow0v = load i64, ptr %mixednarrow0p
  %mixednarrow0ok = icmp eq i64 %mixednarrow0v, 9223372036854775808
  %failure75 = call i32 @check(i1 %mixednarrow0ok, ptr @label75)
  %mixednarrow1p = getelementptr i64, ptr %narrow, i64 1
  %mixednarrow1v = load i64, ptr %mixednarrow1p
  %mixednarrow1ok = icmp eq i64 %mixednarrow1v, 9223372036854775808
  %failure76 = call i32 @check(i1 %mixednarrow1ok, ptr @label76)
  store i64 9223372036854775808, ptr %p
  call void @cross_block(ptr %p, ptr %out, i1 true)
  %cross0p = getelementptr i64, ptr %out, i64 0
  %cross0v = load i64, ptr %cross0p
  %cross0ok = icmp eq i64 %cross0v, 9223372036854775808
  %failure77 = call i32 @check(i1 %cross0ok, ptr @label77)
  %cross1p = getelementptr i64, ptr %out, i64 1
  %cross1v = load i64, ptr %cross1p
  %cross1ok = icmp eq i64 %cross1v, 9223372036854775808
  %failure78 = call i32 @check(i1 %cross1ok, ptr @label78)
  %cross2p = getelementptr i64, ptr %out, i64 2
  %cross2v = load i64, ptr %cross2p
  %cross2ok = icmp eq i64 %cross2v, 9223372036854775808
  %failure79 = call i32 @check(i1 %cross2ok, ptr @label79)
  %cross3p = getelementptr i64, ptr %out, i64 3
  %cross3v = load i64, ptr %cross3p
  %cross3ok = icmp eq i64 %cross3v, 9223372036854775808
  %failure80 = call i32 @check(i1 %cross3ok, ptr @label80)
  store i32 2147483648, ptr %p
  call void @partial_mask(ptr %p, ptr %out)
  %partial0p = getelementptr i32, ptr %out, i64 0
  %partial0v = load i32, ptr %partial0p
  %partial0ok = icmp eq i32 %partial0v, 2147483648
  %failure81 = call i32 @check(i1 %partial0ok, ptr @label81)
  %partial2p = getelementptr i32, ptr %out, i64 2
  %partial2v = load i32, ptr %partial2p
  %partial2ok = icmp eq i32 %partial2v, 2147483648
  %failure82 = call i32 @check(i1 %partial2ok, ptr @label82)
  %mem = call ptr @mmap(ptr null, i64 8192, i32 3, i32 34, i32 -1, i64 0)
  %mapped = icmp ne ptr %mem, inttoptr (i64 -1 to ptr)
  br i1 %mapped, label %protect, label %map_failed
map_failed:
  ret i32 1
protect:
  %protected = getelementptr i8, ptr %mem, i64 4096
  %protected_result = call i32 @mprotect(ptr %protected, i64 4096, i32 0)
  %protection_ok = icmp eq i32 %protected_result, 0
  br i1 %protection_ok, label %guarded, label %map_failed
guarded:
  %last32 = getelementptr i8, ptr %protected, i64 -4
  store i32 0, ptr %last32, align 1
  %guarded32 = call float @ymm_float(ptr %last32, ptr %out)
  %guardbits32 = bitcast float %guarded32 to i32
  %guardread32 = icmp eq i32 %guardbits32, 0
  %failure83 = call i32 @check(i1 %guardread32, ptr @label83)
  %last64 = getelementptr i8, ptr %protected, i64 -8
  store i64 0, ptr %last64, align 1
  %guarded64 = call double @ymm_double(ptr %last64, ptr %out)
  %guardbits64 = bitcast double %guarded64 to i64
  %guardread64 = icmp eq i64 %guardbits64, 0
  %failure84 = call i32 @check(i1 %guardread64, ptr @label84)
  call i32 @munmap(ptr %mem, i64 8192)
  %sum0 = add i32 0, %failure0
  %sum1 = add i32 %sum0, %failure1
  %sum2 = add i32 %sum1, %failure2
  %sum3 = add i32 %sum2, %failure3
  %sum4 = add i32 %sum3, %failure4
  %sum5 = add i32 %sum4, %failure5
  %sum6 = add i32 %sum5, %failure6
  %sum7 = add i32 %sum6, %failure7
  %sum8 = add i32 %sum7, %failure8
  %sum9 = add i32 %sum8, %failure9
  %sum10 = add i32 %sum9, %failure10
  %sum11 = add i32 %sum10, %failure11
  %sum12 = add i32 %sum11, %failure12
  %sum13 = add i32 %sum12, %failure13
  %sum14 = add i32 %sum13, %failure14
  %sum15 = add i32 %sum14, %failure15
  %sum16 = add i32 %sum15, %failure16
  %sum17 = add i32 %sum16, %failure17
  %sum18 = add i32 %sum17, %failure18
  %sum19 = add i32 %sum18, %failure19
  %sum20 = add i32 %sum19, %failure20
  %sum21 = add i32 %sum20, %failure21
  %sum22 = add i32 %sum21, %failure22
  %sum23 = add i32 %sum22, %failure23
  %sum24 = add i32 %sum23, %failure24
  %sum25 = add i32 %sum24, %failure25
  %sum26 = add i32 %sum25, %failure26
  %sum27 = add i32 %sum26, %failure27
  %sum28 = add i32 %sum27, %failure28
  %sum29 = add i32 %sum28, %failure29
  %sum30 = add i32 %sum29, %failure30
  %sum31 = add i32 %sum30, %failure31
  %sum32 = add i32 %sum31, %failure32
  %sum33 = add i32 %sum32, %failure33
  %sum34 = add i32 %sum33, %failure34
  %sum35 = add i32 %sum34, %failure35
  %sum36 = add i32 %sum35, %failure36
  %sum37 = add i32 %sum36, %failure37
  %sum38 = add i32 %sum37, %failure38
  %sum39 = add i32 %sum38, %failure39
  %sum40 = add i32 %sum39, %failure40
  %sum41 = add i32 %sum40, %failure41
  %sum42 = add i32 %sum41, %failure42
  %sum43 = add i32 %sum42, %failure43
  %sum44 = add i32 %sum43, %failure44
  %sum45 = add i32 %sum44, %failure45
  %sum46 = add i32 %sum45, %failure46
  %sum47 = add i32 %sum46, %failure47
  %sum48 = add i32 %sum47, %failure48
  %sum49 = add i32 %sum48, %failure49
  %sum50 = add i32 %sum49, %failure50
  %sum51 = add i32 %sum50, %failure51
  %sum52 = add i32 %sum51, %failure52
  %sum53 = add i32 %sum52, %failure53
  %sum54 = add i32 %sum53, %failure54
  %sum55 = add i32 %sum54, %failure55
  %sum56 = add i32 %sum55, %failure56
  %sum57 = add i32 %sum56, %failure57
  %sum58 = add i32 %sum57, %failure58
  %sum59 = add i32 %sum58, %failure59
  %sum60 = add i32 %sum59, %failure60
  %sum61 = add i32 %sum60, %failure61
  %sum62 = add i32 %sum61, %failure62
  %sum63 = add i32 %sum62, %failure63
  %sum64 = add i32 %sum63, %failure64
  %sum65 = add i32 %sum64, %failure65
  %sum66 = add i32 %sum65, %failure66
  %sum67 = add i32 %sum66, %failure67
  %sum68 = add i32 %sum67, %failure68
  %sum69 = add i32 %sum68, %failure69
  %sum70 = add i32 %sum69, %failure70
  %sum71 = add i32 %sum70, %failure71
  %sum72 = add i32 %sum71, %failure72
  %sum73 = add i32 %sum72, %failure73
  %sum74 = add i32 %sum73, %failure74
  %sum75 = add i32 %sum74, %failure75
  %sum76 = add i32 %sum75, %failure76
  %sum77 = add i32 %sum76, %failure77
  %sum78 = add i32 %sum77, %failure78
  %sum79 = add i32 %sum78, %failure79
  %sum80 = add i32 %sum79, %failure80
  %sum81 = add i32 %sum80, %failure81
  %sum82 = add i32 %sum81, %failure82
  %sum83 = add i32 %sum82, %failure83
  %sum84 = add i32 %sum83, %failure84
  ret i32 %sum84
}