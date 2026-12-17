; Runs merged_loads.ll on words whose high bytes are set: a failed check
; prints the function, and main returns the number of failures.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @puts(ptr)
declare i8 @phi(ptr, ptr)
declare void @select(ptr, ptr, i1)
declare i8 @select_value(ptr, i64, i1)
declare i8 @two_loads(ptr, ptr, i1)
declare i32 @loop(ptr, ptr)
declare i8 @swap(ptr, i64, i32)
declare i8 @frozen(ptr)
declare i1 @mask(ptr, ptr, i8)
declare i8 @assumed(ptr)
declare i32 @signed_trunc(ptr, i1)
declare i16 @half(ptr, i1)
declare i64 @returned(ptr, i1, ptr)
declare i1 @compared(ptr, ptr, i1)
declare i8 @ordered(ptr, i1)
declare i1 @folded(ptr, i8)

@failures = internal global i32 0
@out = internal global i64 0
@other = internal global i64 8603657889541919129
@list = internal global [3 x i64] [i64 -6066930339719151487, i64 511, i64 8070450532247928834], align 8
@word0 = internal global [2 x i64] [i64 0, i64 1234605616436508448], align 16
@word1 = internal global [2 x i64] [i64 0, i64 -8613303245920329183], align 16
@word2 = internal global [2 x i64] [i64 0, i64 -312], align 16
@word3 = internal global [2 x i64] [i64 0, i64 1152921504606847231], align 16
@negative = internal global [2 x i64] [i64 0, i64 -56], align 16
@name_phi = private constant [4 x i8] c"phi\00"
@name_select = private constant [7 x i8] c"select\00"
@name_select_value = private constant [13 x i8] c"select_value\00"
@name_two_loads = private constant [10 x i8] c"two_loads\00"
@name_loop = private constant [5 x i8] c"loop\00"
@name_swap = private constant [5 x i8] c"swap\00"
@name_frozen = private constant [7 x i8] c"frozen\00"
@name_mask = private constant [5 x i8] c"mask\00"
@name_assumed = private constant [8 x i8] c"assumed\00"
@name_signed_trunc = private constant [13 x i8] c"signed_trunc\00"
@name_half = private constant [5 x i8] c"half\00"
@name_returned = private constant [9 x i8] c"returned\00"
@name_compared = private constant [9 x i8] c"compared\00"
@name_ordered = private constant [8 x i8] c"ordered\00"
@name_folded = private constant [7 x i8] c"folded\00"

define void @touch(ptr %p) {
  ret void
}

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed

failed:
  %puts = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done

done:
  ret void
}

define i32 @main() {
entry:
  %r0 = call i8 @phi(ptr @word0, ptr @out)
  %ok0 = icmp eq i8 %r0, 34
  call void @check(i1 %ok0, ptr @name_phi)
  store i64 -1, ptr @out
  call void @select(ptr @word0, ptr @out, i1 true)
  %r1 = load i64, ptr @out
  %ok1 = icmp eq i64 %r1, -222
  call void @check(i1 %ok1, ptr @name_select)
  store i64 -1, ptr @out
  call void @select(ptr @word0, ptr @out, i1 false)
  %r2 = load i64, ptr @out
  %ok2 = icmp eq i64 %r2, -256
  call void @check(i1 %ok2, ptr @name_select)
  %r3 = call i8 @select_value(ptr @word0, i64 -1234, i1 false)
  %ok3 = icmp eq i8 %r3, 32
  call void @check(i1 %ok3, ptr @name_select_value)
  %r4 = call i8 @select_value(ptr @word0, i64 -1234, i1 true)
  %ok4 = icmp eq i8 %r4, 46
  call void @check(i1 %ok4, ptr @name_select_value)
  %r5 = call i8 @two_loads(ptr @word0, ptr @other, i1 false)
  %ok5 = icmp eq i8 %r5, 32
  call void @check(i1 %ok5, ptr @name_two_loads)
  %r6 = call i8 @two_loads(ptr @word0, ptr @other, i1 true)
  %ok6 = icmp eq i8 %r6, -103
  call void @check(i1 %ok6, ptr @name_two_loads)
  %r7 = call i32 @loop(ptr @word0, ptr @list)
  %ok7 = icmp eq i32 %r7, 416
  call void @check(i1 %ok7, ptr @name_loop)
  %r8 = call i8 @swap(ptr @word0, i64 -1234, i32 1)
  %ok8 = icmp eq i8 %r8, 32
  call void @check(i1 %ok8, ptr @name_swap)
  %r9 = call i8 @swap(ptr @word0, i64 -1234, i32 4)
  %ok9 = icmp eq i8 %r9, 46
  call void @check(i1 %ok9, ptr @name_swap)
  %r10 = call i8 @frozen(ptr @word0)
  %ok10 = icmp eq i8 %r10, 34
  call void @check(i1 %ok10, ptr @name_frozen)
  %r11 = call i1 @mask(ptr @word0, ptr @out, i8 128)
  %ok11 = icmp eq i1 %r11, true
  call void @check(i1 %ok11, ptr @name_mask)
  %r12 = call i1 @mask(ptr @word0, ptr @out, i8 33)
  %ok12 = icmp eq i1 %r12, false
  call void @check(i1 %ok12, ptr @name_mask)
  %r13 = call i8 @assumed(ptr @word0)
  %ok13 = icmp eq i8 %r13, 32
  call void @check(i1 %ok13, ptr @name_assumed)
  %r14 = call i16 @half(ptr @word0, i1 false)
  %ok14 = icmp eq i16 %r14, 30496
  call void @check(i1 %ok14, ptr @name_half)
  %r15 = call i16 @half(ptr @word0, i1 true)
  %ok15 = icmp eq i16 %r15, 4464
  call void @check(i1 %ok15, ptr @name_half)
  %r16 = call i64 @returned(ptr @word0, i1 false, ptr @out)
  %ok16 = icmp eq i64 %r16, 1234605616436508448
  call void @check(i1 %ok16, ptr @name_returned)
  %r17 = call i1 @compared(ptr @word0, ptr @out, i1 false)
  %ok17 = icmp eq i1 %r17, false
  call void @check(i1 %ok17, ptr @name_compared)
  %r18 = call i1 @compared(ptr @word0, ptr @out, i1 true)
  %ok18 = icmp eq i1 %r18, true
  call void @check(i1 %ok18, ptr @name_compared)
  %r19 = call i8 @ordered(ptr @word0, i1 false)
  %ok19 = icmp eq i8 %r19, 32
  call void @check(i1 %ok19, ptr @name_ordered)
  %r20 = call i1 @folded(ptr @word0, i8 33)
  %ok20 = icmp eq i1 %r20, false
  call void @check(i1 %ok20, ptr @name_folded)
  %r21 = call i8 @phi(ptr @word1, ptr @out)
  %ok21 = icmp eq i8 %r21, 33
  call void @check(i1 %ok21, ptr @name_phi)
  store i64 -1, ptr @out
  call void @select(ptr @word1, ptr @out, i1 true)
  %r22 = load i64, ptr @out
  %ok22 = icmp eq i64 %r22, -223
  call void @check(i1 %ok22, ptr @name_select)
  store i64 -1, ptr @out
  call void @select(ptr @word1, ptr @out, i1 false)
  %r23 = load i64, ptr @out
  %ok23 = icmp eq i64 %r23, -255
  call void @check(i1 %ok23, ptr @name_select)
  %r24 = call i8 @select_value(ptr @word1, i64 -1234, i1 false)
  %ok24 = icmp eq i8 %r24, 33
  call void @check(i1 %ok24, ptr @name_select_value)
  %r25 = call i8 @select_value(ptr @word1, i64 -1234, i1 true)
  %ok25 = icmp eq i8 %r25, 46
  call void @check(i1 %ok25, ptr @name_select_value)
  %r26 = call i8 @two_loads(ptr @word1, ptr @other, i1 false)
  %ok26 = icmp eq i8 %r26, 33
  call void @check(i1 %ok26, ptr @name_two_loads)
  %r27 = call i8 @two_loads(ptr @word1, ptr @other, i1 true)
  %ok27 = icmp eq i8 %r27, -103
  call void @check(i1 %ok27, ptr @name_two_loads)
  %r28 = call i32 @loop(ptr @word1, ptr @list)
  %ok28 = icmp eq i32 %r28, 417
  call void @check(i1 %ok28, ptr @name_loop)
  %r29 = call i8 @swap(ptr @word1, i64 -1234, i32 1)
  %ok29 = icmp eq i8 %r29, 33
  call void @check(i1 %ok29, ptr @name_swap)
  %r30 = call i8 @swap(ptr @word1, i64 -1234, i32 4)
  %ok30 = icmp eq i8 %r30, 46
  call void @check(i1 %ok30, ptr @name_swap)
  %r31 = call i8 @frozen(ptr @word1)
  %ok31 = icmp eq i8 %r31, 33
  call void @check(i1 %ok31, ptr @name_frozen)
  %r32 = call i1 @mask(ptr @word1, ptr @out, i8 128)
  %ok32 = icmp eq i1 %r32, true
  call void @check(i1 %ok32, ptr @name_mask)
  %r33 = call i1 @mask(ptr @word1, ptr @out, i8 33)
  %ok33 = icmp eq i1 %r33, false
  call void @check(i1 %ok33, ptr @name_mask)
  %r34 = call i8 @assumed(ptr @word1)
  %ok34 = icmp eq i8 %r34, 33
  call void @check(i1 %ok34, ptr @name_assumed)
  %r35 = call i16 @half(ptr @word1, i1 false)
  %ok35 = icmp eq i16 %r35, 8737
  call void @check(i1 %ok35, ptr @name_half)
  %r36 = call i16 @half(ptr @word1, i1 true)
  %ok36 = icmp eq i16 %r36, 4464
  call void @check(i1 %ok36, ptr @name_half)
  %r37 = call i64 @returned(ptr @word1, i1 false, ptr @out)
  %ok37 = icmp eq i64 %r37, -8613303245920329183
  call void @check(i1 %ok37, ptr @name_returned)
  %r38 = call i1 @compared(ptr @word1, ptr @out, i1 false)
  %ok38 = icmp eq i1 %r38, false
  call void @check(i1 %ok38, ptr @name_compared)
  %r39 = call i1 @compared(ptr @word1, ptr @out, i1 true)
  %ok39 = icmp eq i1 %r39, true
  call void @check(i1 %ok39, ptr @name_compared)
  %r40 = call i8 @ordered(ptr @word1, i1 false)
  %ok40 = icmp eq i8 %r40, 33
  call void @check(i1 %ok40, ptr @name_ordered)
  %r41 = call i1 @folded(ptr @word1, i8 33)
  %ok41 = icmp eq i1 %r41, false
  call void @check(i1 %ok41, ptr @name_folded)
  %r42 = call i8 @phi(ptr @word2, ptr @out)
  %ok42 = icmp eq i8 %r42, -56
  call void @check(i1 %ok42, ptr @name_phi)
  store i64 -1, ptr @out
  call void @select(ptr @word2, ptr @out, i1 true)
  %r43 = load i64, ptr @out
  %ok43 = icmp eq i64 %r43, -56
  call void @check(i1 %ok43, ptr @name_select)
  store i64 -1, ptr @out
  call void @select(ptr @word2, ptr @out, i1 false)
  %r44 = load i64, ptr @out
  %ok44 = icmp eq i64 %r44, -256
  call void @check(i1 %ok44, ptr @name_select)
  %r45 = call i8 @select_value(ptr @word2, i64 -1234, i1 false)
  %ok45 = icmp eq i8 %r45, -56
  call void @check(i1 %ok45, ptr @name_select_value)
  %r46 = call i8 @select_value(ptr @word2, i64 -1234, i1 true)
  %ok46 = icmp eq i8 %r46, 46
  call void @check(i1 %ok46, ptr @name_select_value)
  %r47 = call i8 @two_loads(ptr @word2, ptr @other, i1 false)
  %ok47 = icmp eq i8 %r47, -56
  call void @check(i1 %ok47, ptr @name_two_loads)
  %r48 = call i8 @two_loads(ptr @word2, ptr @other, i1 true)
  %ok48 = icmp eq i8 %r48, -103
  call void @check(i1 %ok48, ptr @name_two_loads)
  %r49 = call i32 @loop(ptr @word2, ptr @list)
  %ok49 = icmp eq i32 %r49, 584
  call void @check(i1 %ok49, ptr @name_loop)
  %r50 = call i8 @swap(ptr @word2, i64 -1234, i32 1)
  %ok50 = icmp eq i8 %r50, -56
  call void @check(i1 %ok50, ptr @name_swap)
  %r51 = call i8 @swap(ptr @word2, i64 -1234, i32 4)
  %ok51 = icmp eq i8 %r51, 46
  call void @check(i1 %ok51, ptr @name_swap)
  %r52 = call i8 @frozen(ptr @word2)
  %ok52 = icmp eq i8 %r52, -56
  call void @check(i1 %ok52, ptr @name_frozen)
  %r53 = call i1 @mask(ptr @word2, ptr @out, i8 128)
  %ok53 = icmp eq i1 %r53, false
  call void @check(i1 %ok53, ptr @name_mask)
  %r54 = call i1 @mask(ptr @word2, ptr @out, i8 33)
  %ok54 = icmp eq i1 %r54, true
  call void @check(i1 %ok54, ptr @name_mask)
  %r55 = call i8 @assumed(ptr @word2)
  %ok55 = icmp eq i8 %r55, -56
  call void @check(i1 %ok55, ptr @name_assumed)
  %r56 = call i16 @half(ptr @word2, i1 false)
  %ok56 = icmp eq i16 %r56, -312
  call void @check(i1 %ok56, ptr @name_half)
  %r57 = call i16 @half(ptr @word2, i1 true)
  %ok57 = icmp eq i16 %r57, 4464
  call void @check(i1 %ok57, ptr @name_half)
  %r58 = call i64 @returned(ptr @word2, i1 false, ptr @out)
  %ok58 = icmp eq i64 %r58, -312
  call void @check(i1 %ok58, ptr @name_returned)
  %r59 = call i1 @compared(ptr @word2, ptr @out, i1 false)
  %ok59 = icmp eq i1 %r59, false
  call void @check(i1 %ok59, ptr @name_compared)
  %r60 = call i1 @compared(ptr @word2, ptr @out, i1 true)
  %ok60 = icmp eq i1 %r60, true
  call void @check(i1 %ok60, ptr @name_compared)
  %r61 = call i8 @ordered(ptr @word2, i1 false)
  %ok61 = icmp eq i8 %r61, -56
  call void @check(i1 %ok61, ptr @name_ordered)
  %r62 = call i1 @folded(ptr @word2, i8 33)
  %ok62 = icmp eq i1 %r62, true
  call void @check(i1 %ok62, ptr @name_folded)
  %r63 = call i8 @phi(ptr @word3, ptr @out)
  %ok63 = icmp eq i8 %r63, -1
  call void @check(i1 %ok63, ptr @name_phi)
  store i64 -1, ptr @out
  call void @select(ptr @word3, ptr @out, i1 true)
  %r64 = load i64, ptr @out
  %ok64 = icmp eq i64 %r64, -1
  call void @check(i1 %ok64, ptr @name_select)
  store i64 -1, ptr @out
  call void @select(ptr @word3, ptr @out, i1 false)
  %r65 = load i64, ptr @out
  %ok65 = icmp eq i64 %r65, -255
  call void @check(i1 %ok65, ptr @name_select)
  %r66 = call i8 @select_value(ptr @word3, i64 -1234, i1 false)
  %ok66 = icmp eq i8 %r66, -1
  call void @check(i1 %ok66, ptr @name_select_value)
  %r67 = call i8 @select_value(ptr @word3, i64 -1234, i1 true)
  %ok67 = icmp eq i8 %r67, 46
  call void @check(i1 %ok67, ptr @name_select_value)
  %r68 = call i8 @two_loads(ptr @word3, ptr @other, i1 false)
  %ok68 = icmp eq i8 %r68, -1
  call void @check(i1 %ok68, ptr @name_two_loads)
  %r69 = call i8 @two_loads(ptr @word3, ptr @other, i1 true)
  %ok69 = icmp eq i8 %r69, -103
  call void @check(i1 %ok69, ptr @name_two_loads)
  %r70 = call i32 @loop(ptr @word3, ptr @list)
  %ok70 = icmp eq i32 %r70, 639
  call void @check(i1 %ok70, ptr @name_loop)
  %r71 = call i8 @swap(ptr @word3, i64 -1234, i32 1)
  %ok71 = icmp eq i8 %r71, -1
  call void @check(i1 %ok71, ptr @name_swap)
  %r72 = call i8 @swap(ptr @word3, i64 -1234, i32 4)
  %ok72 = icmp eq i8 %r72, 46
  call void @check(i1 %ok72, ptr @name_swap)
  %r73 = call i8 @frozen(ptr @word3)
  %ok73 = icmp eq i8 %r73, -1
  call void @check(i1 %ok73, ptr @name_frozen)
  %r74 = call i1 @mask(ptr @word3, ptr @out, i8 128)
  %ok74 = icmp eq i1 %r74, false
  call void @check(i1 %ok74, ptr @name_mask)
  %r75 = call i1 @mask(ptr @word3, ptr @out, i8 33)
  %ok75 = icmp eq i1 %r75, false
  call void @check(i1 %ok75, ptr @name_mask)
  %r76 = call i8 @assumed(ptr @word3)
  %ok76 = icmp eq i8 %r76, -1
  call void @check(i1 %ok76, ptr @name_assumed)
  %r77 = call i16 @half(ptr @word3, i1 false)
  %ok77 = icmp eq i16 %r77, 255
  call void @check(i1 %ok77, ptr @name_half)
  %r78 = call i16 @half(ptr @word3, i1 true)
  %ok78 = icmp eq i16 %r78, 4464
  call void @check(i1 %ok78, ptr @name_half)
  %r79 = call i64 @returned(ptr @word3, i1 false, ptr @out)
  %ok79 = icmp eq i64 %r79, 1152921504606847231
  call void @check(i1 %ok79, ptr @name_returned)
  %r80 = call i1 @compared(ptr @word3, ptr @out, i1 false)
  %ok80 = icmp eq i1 %r80, false
  call void @check(i1 %ok80, ptr @name_compared)
  %r81 = call i1 @compared(ptr @word3, ptr @out, i1 true)
  %ok81 = icmp eq i1 %r81, true
  call void @check(i1 %ok81, ptr @name_compared)
  %r82 = call i8 @ordered(ptr @word3, i1 false)
  %ok82 = icmp eq i8 %r82, -1
  call void @check(i1 %ok82, ptr @name_ordered)
  %r83 = call i1 @folded(ptr @word3, i8 33)
  %ok83 = icmp eq i1 %r83, false
  call void @check(i1 %ok83, ptr @name_folded)
  %r84 = call i32 @signed_trunc(ptr @negative, i1 false)
  %ok84 = icmp eq i32 %r84, -56
  call void @check(i1 %ok84, ptr @name_signed_trunc)
  %r85 = call i32 @signed_trunc(ptr @negative, i1 true)
  %ok85 = icmp eq i32 %r85, 1
  call void @check(i1 %ok85, ptr @name_signed_trunc)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
