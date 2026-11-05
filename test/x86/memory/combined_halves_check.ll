; Runtime checks of test/x86/memory/combined_halves.ll: each function's result
; on fixed words, unaligned ones included, and where halves stay apart. The
; exit status is the number of failures; each failure prints its name.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@a = internal constant [4 x i32] [i32 287454020, i32 1432778632, i32 252645135, i32 -1985229329], align 4
@b = internal constant [4 x i32] [i32 -252645136, i32 305419896, i32 0, i32 -1], align 4
@a_copy = internal constant [4 x i32] [i32 287454020, i32 1432778632, i32 252645135, i32 -1985229329], align 4
@a_high = internal constant [2 x i32] [i32 287454020, i32 1432778376], align 4
@a_low = internal constant [2 x i32] [i32 287454021, i32 1432778632], align 4
@zero = internal constant [2 x i32] [i32 0, i32 0], align 4
@high_only = internal constant [2 x i32] [i32 0, i32 -2147483648], align 4
@low_only = internal constant [2 x i32] [i32 1, i32 0], align 4
@ones = internal constant [2 x i32] [i32 -1, i32 -1], align 4
@ones_but_high = internal constant [2 x i32] [i32 -1, i32 2147483647], align 4
@ones_but_low = internal constant [2 x i32] [i32 -2, i32 -1], align 4
@m = internal global [4 x i32] [i32 287454020, i32 1432778632, i32 0, i32 0], align 4
@m2 = internal global [2 x i32] [i32 287454020, i32 1432778632], align 4
@sb = internal global [2 x i32] zeroinitializer, align 4
@scratch = internal global [2 x i32] zeroinitializer, align 4
@dst = internal global [2 x i32] zeroinitializer, align 4
@dst2 = internal global [2 x i32] zeroinitializer, align 4
@dst3 = internal global [2 x i32] zeroinitializer, align 4
@u = internal constant [12 x i8] [i8 -91, i8 1, i8 2, i8 3, i8 4, i8 5, i8 6, i8 7, i8 8, i8 9, i8 10, i8 11], align 4
@failures = internal global i32 0
@label0 = private constant [11 x i8] c"not_halves\00"
@label1 = private constant [21 x i8] c"not_halves unaligned\00"
@label2 = private constant [11 x i8] c"and_halves\00"
@label3 = private constant [10 x i8] c"or_halves\00"
@label4 = private constant [20 x i8] c"xor_halves_commuted\00"
@label5 = private constant [14 x i8] c"masked_halves\00"
@label6 = private constant [12 x i8] c"nand_halves\00"
@label7 = private constant [12 x i8] c"split_value\00"
@label8 = private constant [13 x i8] c"not_halves16\00"
@label9 = private constant [23 x i8] c"store_between_disjoint\00"
@label10 = private constant [13 x i8] c"any_set high\00"
@label11 = private constant [13 x i8] c"any_set zero\00"
@label12 = private constant [12 x i8] c"any_set low\00"
@label13 = private constant [20 x i8] c"all_set_select ones\00"
@label14 = private constant [26 x i8] c"all_set_select high clear\00"
@label15 = private constant [25 x i8] c"all_set_select low clear\00"
@label16 = private constant [19 x i8] c"any_set_bytes zero\00"
@label17 = private constant [19 x i8] c"any_set_bytes high\00"
@label18 = private constant [18 x i8] c"any_set_bytes low\00"
@label19 = private constant [20 x i8] c"any_set_branch high\00"
@label20 = private constant [20 x i8] c"any_set_branch zero\00"
@label21 = private constant [19 x i8] c"any_set_branch low\00"
@label22 = private constant [24 x i8] c"any_set_high_first high\00"
@label23 = private constant [23 x i8] c"any_set_high_first low\00"
@label24 = private constant [24 x i8] c"any_set_high_first zero\00"
@label25 = private constant [21 x i8] c"none_set_frozen zero\00"
@label26 = private constant [21 x i8] c"none_set_frozen high\00"
@label27 = private constant [20 x i8] c"none_set_frozen low\00"
@label28 = private constant [14 x i8] c"none_set zero\00"
@label29 = private constant [14 x i8] c"none_set high\00"
@label30 = private constant [13 x i8] c"none_set low\00"
@label31 = private constant [13 x i8] c"all_set ones\00"
@label32 = private constant [19 x i8] c"all_set high clear\00"
@label33 = private constant [18 x i8] c"all_set low clear\00"
@label34 = private constant [17 x i8] c"equal_words same\00"
@label35 = private constant [17 x i8] c"equal_words high\00"
@label36 = private constant [16 x i8] c"equal_words low\00"
@label37 = private constant [16 x i8] c"copy_as_integer\00"
@label38 = private constant [17 x i8] c"bytes_as_integer\00"
@label39 = private constant [15 x i8] c"swapped_halves\00"
@label40 = private constant [12 x i8] c"gap_between\00"
@label41 = private constant [21 x i8] c"different_operations\00"
@label42 = private constant [12 x i8] c"shared_half\00"
@label43 = private constant [22 x i8] c"store_between aliased\00"
@label44 = private constant [14 x i8] c"volatile_half\00"
@label45 = private constant [12 x i8] c"atomic_half\00"
@label46 = private constant [14 x i8] c"any_set_apart\00"
@label47 = private constant [22 x i8] c"any_set_store_between\00"
@label48 = private constant [22 x i8] c"any_set_volatile high\00"
@label49 = private constant [22 x i8] c"any_set_volatile zero\00"
@label50 = private constant [19 x i8] c"any_set_shared set\00"
@label51 = private constant [20 x i8] c"any_set_shared zero\00"
@label52 = private constant [19 x i8] c"copy_with_lane_use\00"

declare i32 @puts(ptr)
declare i64 @not_halves(ptr)
declare i64 @and_halves(ptr, ptr)
declare i64 @or_halves(ptr, ptr)
declare i64 @xor_halves_commuted(ptr, ptr)
declare i64 @masked_halves(ptr)
declare i64 @nand_halves(ptr, ptr)
declare i64 @split_value(ptr, i64)
declare i32 @not_halves16(ptr)
declare i64 @store_between_disjoint(ptr, ptr, i32)
declare i1 @any_set(ptr)
declare i1 @all_set_select(ptr)
declare i1 @any_set_bytes(ptr)
declare i32 @any_set_branch(ptr)
declare i1 @any_set_high_first(ptr)
declare i1 @none_set_frozen(ptr)
declare i1 @any_set_store_between(ptr, ptr, i32)
declare i1 @any_set_volatile(ptr)
declare i32 @any_set_shared(ptr, ptr)
declare i1 @none_set(ptr)
declare i1 @all_set(ptr)
declare i1 @equal_words(ptr, ptr)
declare i64 @copy_as_integer(ptr, ptr)
declare i32 @bytes_as_integer(ptr)
declare i64 @copy_partly_defined(ptr, i32)
declare i64 @swapped_halves(ptr)
declare i64 @gap_between(ptr)
declare i64 @different_operations(ptr, ptr)
declare i64 @shared_half(ptr, ptr)
declare i64 @store_between(ptr, ptr, i32)
declare i64 @volatile_half(ptr)
declare i64 @atomic_half(ptr)
declare i1 @any_set_apart(ptr)
declare i64 @copy_with_lane_use(ptr, ptr)

define internal void @check(i1 %ok, ptr %label) {
entry:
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

define internal void @check0() {
  %r = call i64 @not_halves(ptr @a)
  %ok = icmp eq i64 %r, -6153737367135073093
  call void @check(i1 %ok, ptr @label0)
  ret void
}

define internal void @check1() {
  %r = call i64 @not_halves(ptr getelementptr (i8, ptr @u, i64 1))
  %ok = icmp eq i64 %r, -578437695752307202
  call void @check(i1 %ok, ptr @label1)
  ret void
}

define internal void @check2() {
  %r = call i64 @and_halves(ptr @a, ptr @b)
  %ok = icmp eq i64 %r, 1163149196398702656
  call void @check(i1 %ok, ptr @label2)
  ret void
}

define internal void @check3() {
  %r = call i64 @or_halves(ptr @a, ptr @b)
  %ok = icmp eq i64 %r, 6302356639646413812
  call void @check(i1 %ok, ptr @label3)
  ret void
}

define internal void @check4() {
  %r = call i64 @xor_halves_commuted(ptr @a, ptr @b)
  %ok = icmp eq i64 %r, 5139207443247711156
  call void @check(i1 %ok, ptr @label4)
  ret void
}

define internal void @check5() {
  %r = call i64 @masked_halves(ptr @a)
  %ok = icmp eq i64 %r, 131430294224980
  call void @check(i1 %ok, ptr @label5)
  ret void
}

define internal void @check6() {
  %r = call i64 @nand_halves(ptr @a, ptr @b)
  %ok = icmp eq i64 %r, -1163149196398702657
  call void @check(i1 %ok, ptr @label6)
  ret void
}

define internal void @check7() {
  %r = call i64 @split_value(ptr @a, i64 81985529216486895)
  %ok = icmp eq i64 %r, 81703609567412548
  call void @check(i1 %ok, ptr @label7)
  ret void
}

define internal void @check8() {
  %r = call i32 @not_halves16(ptr @a)
  %ok = icmp eq i32 %r, -287454021
  call void @check(i1 %ok, ptr @label8)
  ret void
}

define internal void @check9() {
  %r = call i64 @store_between_disjoint(ptr @m, ptr @scratch, i32 7)
  %ok = icmp eq i64 %r, -6153737367135073093
  call void @check(i1 %ok, ptr @label9)
  ret void
}

define internal void @check10() {
  %r = call i1 @any_set(ptr @high_only)
  %ok = icmp eq i1 %r, true
  call void @check(i1 %ok, ptr @label10)
  ret void
}

define internal void @check11() {
  %r = call i1 @any_set(ptr @zero)
  %ok = icmp eq i1 %r, false
  call void @check(i1 %ok, ptr @label11)
  ret void
}

define internal void @check12() {
  %r = call i1 @any_set(ptr @low_only)
  %ok = icmp eq i1 %r, true
  call void @check(i1 %ok, ptr @label12)
  ret void
}

define internal void @check13() {
  %r = call i1 @all_set_select(ptr @ones)
  %ok = icmp eq i1 %r, true
  call void @check(i1 %ok, ptr @label13)
  ret void
}

define internal void @check14() {
  %r = call i1 @all_set_select(ptr @ones_but_high)
  %ok = icmp eq i1 %r, false
  call void @check(i1 %ok, ptr @label14)
  ret void
}

define internal void @check15() {
  %r = call i1 @all_set_select(ptr @ones_but_low)
  %ok = icmp eq i1 %r, false
  call void @check(i1 %ok, ptr @label15)
  ret void
}

define internal void @check16() {
  %r = call i1 @any_set_bytes(ptr @high_only)
  %ok = icmp eq i1 %r, false
  call void @check(i1 %ok, ptr @label16)
  ret void
}

define internal void @check17() {
  %r = call i1 @any_set_bytes(ptr getelementptr (i8, ptr @high_only, i64 6))
  %ok = icmp eq i1 %r, true
  call void @check(i1 %ok, ptr @label17)
  ret void
}

define internal void @check18() {
  %r = call i1 @any_set_bytes(ptr @low_only)
  %ok = icmp eq i1 %r, true
  call void @check(i1 %ok, ptr @label18)
  ret void
}

define internal void @check19() {
  %r = call i32 @any_set_branch(ptr getelementptr (i8, ptr @high_only, i64 4))
  %ok = icmp eq i32 %r, 1
  call void @check(i1 %ok, ptr @label19)
  ret void
}

define internal void @check20() {
  %r = call i32 @any_set_branch(ptr @zero)
  %ok = icmp eq i32 %r, 2
  call void @check(i1 %ok, ptr @label20)
  ret void
}

define internal void @check21() {
  %r = call i32 @any_set_branch(ptr @low_only)
  %ok = icmp eq i32 %r, 1
  call void @check(i1 %ok, ptr @label21)
  ret void
}

define internal void @check22() {
  %r = call i1 @any_set_high_first(ptr @high_only)
  %ok = icmp eq i1 %r, true
  call void @check(i1 %ok, ptr @label22)
  ret void
}

define internal void @check23() {
  %r = call i1 @any_set_high_first(ptr @low_only)
  %ok = icmp eq i1 %r, true
  call void @check(i1 %ok, ptr @label23)
  ret void
}

define internal void @check24() {
  %r = call i1 @any_set_high_first(ptr @zero)
  %ok = icmp eq i1 %r, false
  call void @check(i1 %ok, ptr @label24)
  ret void
}

define internal void @check25() {
  %r = call i1 @none_set_frozen(ptr @zero)
  %ok = icmp eq i1 %r, true
  call void @check(i1 %ok, ptr @label25)
  ret void
}

define internal void @check26() {
  %r = call i1 @none_set_frozen(ptr @high_only)
  %ok = icmp eq i1 %r, false
  call void @check(i1 %ok, ptr @label26)
  ret void
}

define internal void @check27() {
  %r = call i1 @none_set_frozen(ptr @low_only)
  %ok = icmp eq i1 %r, false
  call void @check(i1 %ok, ptr @label27)
  ret void
}

define internal void @check28() {
  %r = call i1 @none_set(ptr @zero)
  %ok = icmp eq i1 %r, true
  call void @check(i1 %ok, ptr @label28)
  ret void
}

define internal void @check29() {
  %r = call i1 @none_set(ptr @high_only)
  %ok = icmp eq i1 %r, false
  call void @check(i1 %ok, ptr @label29)
  ret void
}

define internal void @check30() {
  %r = call i1 @none_set(ptr @low_only)
  %ok = icmp eq i1 %r, false
  call void @check(i1 %ok, ptr @label30)
  ret void
}

define internal void @check31() {
  %r = call i1 @all_set(ptr @ones)
  %ok = icmp eq i1 %r, true
  call void @check(i1 %ok, ptr @label31)
  ret void
}

define internal void @check32() {
  %r = call i1 @all_set(ptr @ones_but_high)
  %ok = icmp eq i1 %r, false
  call void @check(i1 %ok, ptr @label32)
  ret void
}

define internal void @check33() {
  %r = call i1 @all_set(ptr @ones_but_low)
  %ok = icmp eq i1 %r, false
  call void @check(i1 %ok, ptr @label33)
  ret void
}

define internal void @check34() {
  %r = call i1 @equal_words(ptr @a, ptr @a_copy)
  %ok = icmp eq i1 %r, true
  call void @check(i1 %ok, ptr @label34)
  ret void
}

define internal void @check35() {
  %r = call i1 @equal_words(ptr @a, ptr @a_high)
  %ok = icmp eq i1 %r, false
  call void @check(i1 %ok, ptr @label35)
  ret void
}

define internal void @check36() {
  %r = call i1 @equal_words(ptr @a, ptr @a_low)
  %ok = icmp eq i1 %r, false
  call void @check(i1 %ok, ptr @label36)
  ret void
}

define internal void @check37() {
  %r = call i64 @copy_as_integer(ptr @dst, ptr @a)
  %ok = icmp eq i64 %r, 6153737367135073092
  call void @check(i1 %ok, ptr @label37)
  ret void
}

define internal void @check38() {
  %r = call i32 @bytes_as_integer(ptr getelementptr (i8, ptr @u, i64 1))
  %ok = icmp eq i32 %r, 67305985
  call void @check(i1 %ok, ptr @label38)
  ret void
}

define internal void @check39() {
  %r = call i64 @swapped_halves(ptr @a)
  %ok = icmp eq i64 %r, -1234605616436508553
  call void @check(i1 %ok, ptr @label39)
  ret void
}

define internal void @check40() {
  %r = call i64 @gap_between(ptr @a)
  %ok = icmp eq i64 %r, -1085102592605958981
  call void @check(i1 %ok, ptr @label40)
  ret void
}

define internal void @check41() {
  %r = call i64 @different_operations(ptr @a, ptr @b)
  %ok = icmp eq i64 %r, 6302356635857727552
  call void @check(i1 %ok, ptr @label41)
  ret void
}

define internal void @check42() {
  %r = call i64 @shared_half(ptr @a, ptr @scratch)
  %ok = icmp eq i64 %r, -6153737367135073093
  call void @check(i1 %ok, ptr @label42)
  ret void
}

define internal void @check43() {
  %r = call i64 @store_between(ptr @m2, ptr getelementptr (i8, ptr @m2, i64 4), i32 7)
  %ok = icmp eq i64 %r, -30352225093
  call void @check(i1 %ok, ptr @label43)
  ret void
}

define internal void @check44() {
  %r = call i64 @volatile_half(ptr @a)
  %ok = icmp eq i64 %r, -6153737367135073093
  call void @check(i1 %ok, ptr @label44)
  ret void
}

define internal void @check45() {
  %r = call i64 @atomic_half(ptr @a)
  %ok = icmp eq i64 %r, -6153737367135073093
  call void @check(i1 %ok, ptr @label45)
  ret void
}

define internal void @check46() {
  %r = call i1 @any_set_apart(ptr @a)
  %ok = icmp eq i1 %r, true
  call void @check(i1 %ok, ptr @label46)
  ret void
}

define internal void @check47() {
  %r = call i1 @any_set_store_between(ptr @sb, ptr getelementptr (i8, ptr @sb, i64 4), i32 5)
  %ok = icmp eq i1 %r, true
  call void @check(i1 %ok, ptr @label47)
  ret void
}

define internal void @check48() {
  %r = call i1 @any_set_volatile(ptr @high_only)
  %ok = icmp eq i1 %r, true
  call void @check(i1 %ok, ptr @label48)
  ret void
}

define internal void @check49() {
  %r = call i1 @any_set_volatile(ptr @zero)
  %ok = icmp eq i1 %r, false
  call void @check(i1 %ok, ptr @label49)
  ret void
}

define internal void @check50() {
  %r = call i32 @any_set_shared(ptr @a, ptr @scratch)
  %ok = icmp eq i32 %r, 1432778632
  call void @check(i1 %ok, ptr @label50)
  ret void
}

define internal void @check51() {
  %r = call i32 @any_set_shared(ptr @zero, ptr @scratch)
  %ok = icmp eq i32 %r, -1
  call void @check(i1 %ok, ptr @label51)
  ret void
}

define internal void @check52() {
  %r = call i64 @copy_with_lane_use(ptr @dst2, ptr @a)
  %ok = icmp eq i64 %r, 6153737367135073092
  call void @check(i1 %ok, ptr @label52)
  ret void
}

; The copies and stores of the functions themselves.
define internal void @check_memory() {
  %d = load i64, ptr @dst, align 4
  %d_ok = icmp eq i64 %d, 6153737367135073092
  call void @check(i1 %d_ok, ptr @label_dst)
  %m = load i32, ptr getelementptr (i8, ptr @m, i64 8), align 4
  %s = load i32, ptr @scratch, align 4
  %m_ok = icmp eq i32 %m, 7
  call void @check(i1 %m_ok, ptr @label_m)
  %unused = call i64 @copy_partly_defined(ptr @dst3, i32 42)
  %p = load i32, ptr @dst3, align 4
  %p_ok = icmp eq i32 %p, 42
  call void @check(i1 %p_ok, ptr @label_p)
  ret void
}

@label_dst = private constant [12 x i8] c"copied word\00"
@label_m = private constant [17 x i8] c"stored half word\00"
@label_p = private constant [20 x i8] c"copy_partly_defined\00"

define i32 @main() {
  call void @check0()
  call void @check1()
  call void @check2()
  call void @check3()
  call void @check4()
  call void @check5()
  call void @check6()
  call void @check7()
  call void @check8()
  call void @check9()
  call void @check10()
  call void @check11()
  call void @check12()
  call void @check13()
  call void @check14()
  call void @check15()
  call void @check16()
  call void @check17()
  call void @check18()
  call void @check19()
  call void @check20()
  call void @check21()
  call void @check22()
  call void @check23()
  call void @check24()
  call void @check25()
  call void @check26()
  call void @check27()
  call void @check28()
  call void @check29()
  call void @check30()
  call void @check31()
  call void @check32()
  call void @check33()
  call void @check34()
  call void @check35()
  call void @check36()
  call void @check37()
  call void @check38()
  call void @check39()
  call void @check40()
  call void @check41()
  call void @check42()
  call void @check43()
  call void @check44()
  call void @check45()
  call void @check46()
  call void @check47()
  call void @check48()
  call void @check49()
  call void @check50()
  call void @check51()
  call void @check52()
  call void @check_memory()
  %n = load i32, ptr @failures
  ret i32 %n
}
