target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Constant expectations are calculated modulo 2^128; no runtime wide oracle.
declare i128 @wide_add(i128 %a, i128 %b)
declare i128 @wide_sub(i128 %a, i128 %b)
declare i128 @wide_mul(i128 %a, i128 %b)
declare i128 @wide_shl(i128 %a, i128 %b)
declare i128 @wide_lshr(i128 %a, i128 %b)
declare i128 @wide_ashr(i128 %a, i128 %b)
declare i128 @wide_and(i128 %a, i128 %b)
declare i128 @wide_or(i128 %a, i128 %b)
declare i128 @wide_xor(i128 %a, i128 %b)
declare i1 @wide_eq(i128 %a, i128 %b)
declare i1 @wide_ne(i128 %a, i128 %b)
declare i1 @wide_slt(i128 %a, i128 %b)
declare i1 @wide_sle(i128 %a, i128 %b)
declare i1 @wide_sgt(i128 %a, i128 %b)
declare i1 @wide_sge(i128 %a, i128 %b)
declare i1 @wide_ult(i128 %a, i128 %b)
declare i1 @wide_ule(i128 %a, i128 %b)
declare i1 @wide_ugt(i128 %a, i128 %b)
declare i1 @wide_uge(i128 %a, i128 %b)
declare i128 @wide_load(ptr %p)
declare void @wide_store(ptr %p, i128 %v)
declare i128 @wide_select(i1 %c, i128 %a, i128 %b)
declare i128 @wide_stack(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i128 %v, i64 %last)
declare i128 @wide_stack_gap(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i128 %v)
declare i128 @wide_sext(i8 %v)
declare i64 @wide_trunc(i128 %v)
declare i128 @wide_loop(i128 %v, i32 %n)
declare i128 @wide_indirect(ptr %fn, i128 %a, i128 %b)
declare i128 @wide_relay(i128 %v, i64 %last)
declare i128 @wide_stack_relay(i128 %v)
declare i128 @wide_volatile(ptr %dst, ptr %src)
declare i128 @wide_freeze(i128 %v)
declare ptr @wide_gep(ptr %base, i128 %index)
declare i32 @puts(ptr)
@other = internal global [2 x i64] zeroinitializer, align 16
@failures = internal global i32 0
@memory = internal global [2 x i64] [i64 -81985529216486896, i64 -9141386507638288913], align 16
@name0 = private constant [6 x i8] c"add.0\00"
@name1 = private constant [6 x i8] c"add.1\00"
@name2 = private constant [6 x i8] c"add.2\00"
@name3 = private constant [6 x i8] c"add.3\00"
@name4 = private constant [6 x i8] c"sub.0\00"
@name5 = private constant [6 x i8] c"sub.1\00"
@name6 = private constant [6 x i8] c"sub.2\00"
@name7 = private constant [6 x i8] c"sub.3\00"
@name8 = private constant [6 x i8] c"mul.0\00"
@name9 = private constant [6 x i8] c"mul.1\00"
@name10 = private constant [6 x i8] c"mul.2\00"
@name11 = private constant [6 x i8] c"mul.3\00"
@name12 = private constant [6 x i8] c"and.0\00"
@name13 = private constant [6 x i8] c"and.1\00"
@name14 = private constant [6 x i8] c"and.2\00"
@name15 = private constant [6 x i8] c"and.3\00"
@name16 = private constant [5 x i8] c"or.0\00"
@name17 = private constant [5 x i8] c"or.1\00"
@name18 = private constant [5 x i8] c"or.2\00"
@name19 = private constant [5 x i8] c"or.3\00"
@name20 = private constant [6 x i8] c"xor.0\00"
@name21 = private constant [6 x i8] c"xor.1\00"
@name22 = private constant [6 x i8] c"xor.2\00"
@name23 = private constant [6 x i8] c"xor.3\00"
@name24 = private constant [6 x i8] c"shl.0\00"
@name25 = private constant [6 x i8] c"shl.1\00"
@name26 = private constant [7 x i8] c"shl.31\00"
@name27 = private constant [7 x i8] c"shl.63\00"
@name28 = private constant [7 x i8] c"shl.64\00"
@name29 = private constant [7 x i8] c"shl.65\00"
@name30 = private constant [8 x i8] c"shl.127\00"
@name31 = private constant [7 x i8] c"lshr.0\00"
@name32 = private constant [7 x i8] c"lshr.1\00"
@name33 = private constant [8 x i8] c"lshr.31\00"
@name34 = private constant [8 x i8] c"lshr.63\00"
@name35 = private constant [8 x i8] c"lshr.64\00"
@name36 = private constant [8 x i8] c"lshr.65\00"
@name37 = private constant [9 x i8] c"lshr.127\00"
@name38 = private constant [7 x i8] c"ashr.0\00"
@name39 = private constant [7 x i8] c"ashr.1\00"
@name40 = private constant [8 x i8] c"ashr.31\00"
@name41 = private constant [8 x i8] c"ashr.63\00"
@name42 = private constant [8 x i8] c"ashr.64\00"
@name43 = private constant [8 x i8] c"ashr.65\00"
@name44 = private constant [9 x i8] c"ashr.127\00"
@name45 = private constant [5 x i8] c"eq.0\00"
@name46 = private constant [5 x i8] c"eq.1\00"
@name47 = private constant [5 x i8] c"eq.2\00"
@name48 = private constant [5 x i8] c"ne.0\00"
@name49 = private constant [5 x i8] c"ne.1\00"
@name50 = private constant [5 x i8] c"ne.2\00"
@name51 = private constant [6 x i8] c"slt.0\00"
@name52 = private constant [6 x i8] c"slt.1\00"
@name53 = private constant [6 x i8] c"slt.2\00"
@name54 = private constant [6 x i8] c"sle.0\00"
@name55 = private constant [6 x i8] c"sle.1\00"
@name56 = private constant [6 x i8] c"sle.2\00"
@name57 = private constant [6 x i8] c"sgt.0\00"
@name58 = private constant [6 x i8] c"sgt.1\00"
@name59 = private constant [6 x i8] c"sgt.2\00"
@name60 = private constant [6 x i8] c"sge.0\00"
@name61 = private constant [6 x i8] c"sge.1\00"
@name62 = private constant [6 x i8] c"sge.2\00"
@name63 = private constant [6 x i8] c"ult.0\00"
@name64 = private constant [6 x i8] c"ult.1\00"
@name65 = private constant [6 x i8] c"ult.2\00"
@name66 = private constant [6 x i8] c"ule.0\00"
@name67 = private constant [6 x i8] c"ule.1\00"
@name68 = private constant [6 x i8] c"ule.2\00"
@name69 = private constant [6 x i8] c"ugt.0\00"
@name70 = private constant [6 x i8] c"ugt.1\00"
@name71 = private constant [6 x i8] c"ugt.2\00"
@name72 = private constant [6 x i8] c"uge.0\00"
@name73 = private constant [6 x i8] c"uge.1\00"
@name74 = private constant [6 x i8] c"uge.2\00"
@name75 = private constant [6 x i8] c"stack\00"
@name76 = private constant [10 x i8] c"stack.gap\00"
@name77 = private constant [12 x i8] c"stack.relay\00"
@name78 = private constant [6 x i8] c"relay\00"
@name79 = private constant [9 x i8] c"indirect\00"
@name80 = private constant [12 x i8] c"select.true\00"
@name81 = private constant [13 x i8] c"select.false\00"
@name82 = private constant [5 x i8] c"sext\00"
@name83 = private constant [5 x i8] c"loop\00"
@name84 = private constant [5 x i8] c"load\00"
@name85 = private constant [6 x i8] c"store\00"
@name86 = private constant [7 x i8] c"freeze\00"
@name87 = private constant [9 x i8] c"volatile\00"
@name88 = private constant [4 x i8] c"gep\00"

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}

define internal void @case0() {
  %v = call i128 @wide_add(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -1
  %hik = icmp eq i64 %hi, -7829618040343389218
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name0)
  ret void
}

define internal void @case1() {
  %v = call i128 @wide_add(i128 18446744073709551615, i128 1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name1)
  ret void
}

define internal void @case2() {
  %v = call i128 @wide_add(i128 0, i128 -1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -1
  %hik = icmp eq i64 %hi, -1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name2)
  ret void
}

define internal void @case3() {
  %v = call i128 @wide_add(i128 -1, i128 -1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -2
  %hik = icmp eq i64 %hi, -1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name3)
  ret void
}

define internal void @case4() {
  %v = call i128 @wide_sub(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -163971058432973791
  %hik = icmp eq i64 %hi, 7993589098776363008
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name4)
  ret void
}

define internal void @case5() {
  %v = call i128 @wide_sub(i128 18446744073709551615, i128 1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -2
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name5)
  ret void
}

define internal void @case6() {
  %v = call i128 @wide_sub(i128 0, i128 -1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 1
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name6)
  ret void
}

define internal void @case7() {
  %v = call i128 @wide_sub(i128 -1, i128 -1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name7)
  ret void
}

define internal void @case8() {
  %v = call i128 @wide_mul(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 2465395958572223728
  %hik = icmp eq i64 %hi, -9136285185832384173
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name8)
  ret void
}

define internal void @case9() {
  %v = call i128 @wide_mul(i128 18446744073709551615, i128 1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -1
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name9)
  ret void
}

define internal void @case10() {
  %v = call i128 @wide_mul(i128 0, i128 -1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name10)
  ret void
}

define internal void @case11() {
  %v = call i128 @wide_mul(i128 -1, i128 -1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 1
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name11)
  ret void
}

define internal void @case12() {
  %v = call i128 @wide_and(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 9082380521033199
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name12)
  ret void
}

define internal void @case13() {
  %v = call i128 @wide_and(i128 18446744073709551615, i128 1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 1
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name13)
  ret void
}

define internal void @case14() {
  %v = call i128 @wide_and(i128 0, i128 -1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name14)
  ret void
}

define internal void @case15() {
  %v = call i128 @wide_and(i128 -1, i128 -1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -1
  %hik = icmp eq i64 %hi, -1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name15)
  ret void
}

define internal void @case16() {
  %v = call i128 @wide_or(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -1
  %hik = icmp eq i64 %hi, -7838700420864422417
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name16)
  ret void
}

define internal void @case17() {
  %v = call i128 @wide_or(i128 18446744073709551615, i128 1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -1
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name17)
  ret void
}

define internal void @case18() {
  %v = call i128 @wide_or(i128 0, i128 -1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -1
  %hik = icmp eq i64 %hi, -1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name18)
  ret void
}

define internal void @case19() {
  %v = call i128 @wide_or(i128 -1, i128 -1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -1
  %hik = icmp eq i64 %hi, -1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name19)
  ret void
}

define internal void @case20() {
  %v = call i128 @wide_xor(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -1
  %hik = icmp eq i64 %hi, -7847782801385455616
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name20)
  ret void
}

define internal void @case21() {
  %v = call i128 @wide_xor(i128 18446744073709551615, i128 1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -2
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name21)
  ret void
}

define internal void @case22() {
  %v = call i128 @wide_xor(i128 0, i128 -1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -1
  %hik = icmp eq i64 %hi, -1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name22)
  ret void
}

define internal void @case23() {
  %v = call i128 @wide_xor(i128 -1, i128 -1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name23)
  ret void
}

define internal void @case24() {
  %v = call i128 @wide_shl(i128 -168628817385265060784354948346200968688, i128 0)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -81985529216486896
  %hik = icmp eq i64 %hi, -9141386507638288913
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name24)
  ret void
}

define internal void @case25() {
  %v = call i128 @wide_shl(i128 -168628817385265060784354948346200968688, i128 1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -163971058432973792
  %hik = icmp eq i64 %hi, 163971058432973791
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name25)
  ret void
}

define internal void @case26() {
  %v = call i128 @wide_shl(i128 -168628817385265060784354948346200968688, i128 31)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 4263247519410028544
  %hik = icmp eq i64 %hi, -4263247519419572916
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name26)
  ret void
}

define internal void @case27() {
  %v = call i128 @wide_shl(i128 -168628817385265060784354948346200968688, i128 63)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, -40992764608243448
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name27)
  ret void
}

define internal void @case28() {
  %v = call i128 @wide_shl(i128 -168628817385265060784354948346200968688, i128 64)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, -81985529216486896
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name28)
  ret void
}

define internal void @case29() {
  %v = call i128 @wide_shl(i128 -168628817385265060784354948346200968688, i128 65)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, -163971058432973792
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name29)
  ret void
}

define internal void @case30() {
  %v = call i128 @wide_shl(i128 -168628817385265060784354948346200968688, i128 127)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name30)
  ret void
}

define internal void @case31() {
  %v = call i128 @wide_lshr(i128 -168628817385265060784354948346200968688, i128 0)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -81985529216486896
  %hik = icmp eq i64 %hi, -9141386507638288913
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name31)
  ret void
}

define internal void @case32() {
  %v = call i128 @wide_lshr(i128 -168628817385265060784354948346200968688, i128 1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -40992764608243448
  %hik = icmp eq i64 %hi, 4652678783035631351
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name32)
  ret void
}

define internal void @case33() {
  %v = call i128 @wide_lshr(i128 -168628817385265060784354948346200968688, i128 31)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 1393753996031259952
  %hik = icmp eq i64 %hi, 4333144783
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name33)
  ret void
}

define internal void @case34() {
  %v = call i128 @wide_lshr(i128 -168628817385265060784354948346200968688, i128 63)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 163971058432973791
  %hik = icmp eq i64 %hi, 1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name34)
  ret void
}

define internal void @case35() {
  %v = call i128 @wide_lshr(i128 -168628817385265060784354948346200968688, i128 64)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -9141386507638288913
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name35)
  ret void
}

define internal void @case36() {
  %v = call i128 @wide_lshr(i128 -168628817385265060784354948346200968688, i128 65)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 4652678783035631351
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name36)
  ret void
}

define internal void @case37() {
  %v = call i128 @wide_lshr(i128 -168628817385265060784354948346200968688, i128 127)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 1
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name37)
  ret void
}

define internal void @case38() {
  %v = call i128 @wide_ashr(i128 -168628817385265060784354948346200968688, i128 0)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -81985529216486896
  %hik = icmp eq i64 %hi, -9141386507638288913
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name38)
  ret void
}

define internal void @case39() {
  %v = call i128 @wide_ashr(i128 -168628817385265060784354948346200968688, i128 1)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -40992764608243448
  %hik = icmp eq i64 %hi, -4570693253819144457
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name39)
  ret void
}

define internal void @case40() {
  %v = call i128 @wide_ashr(i128 -168628817385265060784354948346200968688, i128 31)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 1393753996031259952
  %hik = icmp eq i64 %hi, -4256789809
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name40)
  ret void
}

define internal void @case41() {
  %v = call i128 @wide_ashr(i128 -168628817385265060784354948346200968688, i128 63)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 163971058432973791
  %hik = icmp eq i64 %hi, -1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name41)
  ret void
}

define internal void @case42() {
  %v = call i128 @wide_ashr(i128 -168628817385265060784354948346200968688, i128 64)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -9141386507638288913
  %hik = icmp eq i64 %hi, -1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name42)
  ret void
}

define internal void @case43() {
  %v = call i128 @wide_ashr(i128 -168628817385265060784354948346200968688, i128 65)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -4570693253819144457
  %hik = icmp eq i64 %hi, -1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name43)
  ret void
}

define internal void @case44() {
  %v = call i128 @wide_ashr(i128 -168628817385265060784354948346200968688, i128 127)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -1
  %hik = icmp eq i64 %hi, -1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name44)
  ret void
}

define internal void @case45() {
  %v = call i1 @wide_eq(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name45)
  ret void
}

define internal void @case46() {
  %v = call i1 @wide_eq(i128 18446744073709551615, i128 1)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name46)
  ret void
}

define internal void @case47() {
  %v = call i1 @wide_eq(i128 24197857200151252727739682491361644015, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name47)
  ret void
}

define internal void @case48() {
  %v = call i1 @wide_ne(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name48)
  ret void
}

define internal void @case49() {
  %v = call i1 @wide_ne(i128 18446744073709551615, i128 1)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name49)
  ret void
}

define internal void @case50() {
  %v = call i1 @wide_ne(i128 24197857200151252727739682491361644015, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name50)
  ret void
}

define internal void @case51() {
  %v = call i1 @wide_slt(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name51)
  ret void
}

define internal void @case52() {
  %v = call i1 @wide_slt(i128 18446744073709551615, i128 1)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name52)
  ret void
}

define internal void @case53() {
  %v = call i1 @wide_slt(i128 24197857200151252727739682491361644015, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name53)
  ret void
}

define internal void @case54() {
  %v = call i1 @wide_sle(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name54)
  ret void
}

define internal void @case55() {
  %v = call i1 @wide_sle(i128 18446744073709551615, i128 1)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name55)
  ret void
}

define internal void @case56() {
  %v = call i1 @wide_sle(i128 24197857200151252727739682491361644015, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name56)
  ret void
}

define internal void @case57() {
  %v = call i1 @wide_sgt(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name57)
  ret void
}

define internal void @case58() {
  %v = call i1 @wide_sgt(i128 18446744073709551615, i128 1)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name58)
  ret void
}

define internal void @case59() {
  %v = call i1 @wide_sgt(i128 24197857200151252727739682491361644015, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name59)
  ret void
}

define internal void @case60() {
  %v = call i1 @wide_sge(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name60)
  ret void
}

define internal void @case61() {
  %v = call i1 @wide_sge(i128 18446744073709551615, i128 1)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name61)
  ret void
}

define internal void @case62() {
  %v = call i1 @wide_sge(i128 24197857200151252727739682491361644015, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name62)
  ret void
}

define internal void @case63() {
  %v = call i1 @wide_ult(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name63)
  ret void
}

define internal void @case64() {
  %v = call i1 @wide_ult(i128 18446744073709551615, i128 1)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name64)
  ret void
}

define internal void @case65() {
  %v = call i1 @wide_ult(i128 24197857200151252727739682491361644015, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name65)
  ret void
}

define internal void @case66() {
  %v = call i1 @wide_ule(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name66)
  ret void
}

define internal void @case67() {
  %v = call i1 @wide_ule(i128 18446744073709551615, i128 1)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name67)
  ret void
}

define internal void @case68() {
  %v = call i1 @wide_ule(i128 24197857200151252727739682491361644015, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name68)
  ret void
}

define internal void @case69() {
  %v = call i1 @wide_ugt(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name69)
  ret void
}

define internal void @case70() {
  %v = call i1 @wide_ugt(i128 18446744073709551615, i128 1)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name70)
  ret void
}

define internal void @case71() {
  %v = call i1 @wide_ugt(i128 24197857200151252727739682491361644015, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, false
  call void @check(i1 %ok, ptr @name71)
  ret void
}

define internal void @case72() {
  %v = call i1 @wide_uge(i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name72)
  ret void
}

define internal void @case73() {
  %v = call i1 @wide_uge(i128 18446744073709551615, i128 1)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name73)
  ret void
}

define internal void @case74() {
  %v = call i1 @wide_uge(i128 24197857200151252727739682491361644015, i128 24197857200151252727739682491361644015)
  %ok = icmp eq i1 %v, true
  call void @check(i1 %ok, ptr @name74)
  ret void
}

define internal void @case75() {
  %v = call i128 @wide_stack(i64 1, i64 2, i64 3, i64 4, i64 5, i128 -168628817385265060784354948346200968688, i64 17)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -81985529216486896
  %hik = icmp eq i64 %hi, -9141386507638288898
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name75)
  ret void
}

define internal void @case76() {
  %v = call i128 @wide_stack_gap(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i128 -168628817385265060784354948346200968688)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -81985529216486889
  %hik = icmp eq i64 %hi, -9141386507638288913
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name76)
  ret void
}

define internal void @case77() {
  %v = call i128 @wide_stack_relay(i128 -168628817385265060784354948346200968688)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -81985529216486889
  %hik = icmp eq i64 %hi, -9141386507638288913
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name77)
  ret void
}

define internal void @case78() {
  %v = call i128 @wide_relay(i128 -168628817385265060784354948346200968688, i64 17)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -81985529216486895
  %hik = icmp eq i64 %hi, -9141386507638288897
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name78)
  ret void
}

define internal void @case79() {
  %v = call i128 @wide_indirect(ptr @wide_mul, i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 2465395958572223728
  %hik = icmp eq i64 %hi, -9136285185832384173
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name79)
  ret void
}

define internal void @case80() {
  %v = call i128 @wide_select(i1 true, i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -81985529216486896
  %hik = icmp eq i64 %hi, -9141386507638288913
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name80)
  ret void
}

define internal void @case81() {
  %v = call i128 @wide_select(i1 false, i128 -168628817385265060784354948346200968688, i128 24197857200151252727739682491361644015)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 81985529216486895
  %hik = icmp eq i64 %hi, 1311768467294899695
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name81)
  ret void
}

define internal void @case82() {
  %v = call i128 @wide_sext(i8 -127)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -127
  %hik = icmp eq i64 %hi, -1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name82)
  ret void
}

define internal void @case83() {
  %v = call i128 @wide_loop(i128 -168628817385265060784354948346200968688, i32 7)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -81985529216486889
  %hik = icmp eq i64 %hi, -9141386507638288906
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name83)
  ret void
}

define internal void @case84() {
  %v = call i128 @wide_load(ptr @memory)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -81985529216486896
  %hik = icmp eq i64 %hi, -9141386507638288913
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name84)
  ret void
}

define internal void @case85() {
  call void @wide_store(ptr @memory, i128 24197857200151252727739682491361644015)
  %lo = load i64, ptr @memory, align 1
  %p = getelementptr i8, ptr @memory, i64 8
  %hi = load i64, ptr %p, align 1
  %lok = icmp eq i64 %lo, 81985529216486895
  %hik = icmp eq i64 %hi, 1311768467294899695
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name85)
  ret void
}

define internal void @case86() {
  %v = call i128 @wide_freeze(i128 -168628817385265060784354948346200968688)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, -81985529216486896
  %hik = icmp eq i64 %hi, -9141386507638288913
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name86)
  ret void
}

define internal void @case87() {
  %v = call i128 @wide_volatile(ptr @other, ptr @memory)
  %lo = trunc i128 %v to i64
  %shift = lshr i128 %v, 64
  %hi = trunc i128 %shift to i64
  %lok = icmp eq i64 %lo, 81985529216486895
  %hik = icmp eq i64 %hi, 1311768467294899695
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name87)
  ret void
}

define internal void @case88() {
  %v = call ptr @wide_gep(ptr @memory, i128 18446744073709551624)
  %expected = getelementptr i8, ptr @memory, i64 8
  %ok = icmp eq ptr %v, %expected
  call void @check(i1 %ok, ptr @name88)
  ret void
}

define i32 @main() {
  call void @case0()
  call void @case1()
  call void @case2()
  call void @case3()
  call void @case4()
  call void @case5()
  call void @case6()
  call void @case7()
  call void @case8()
  call void @case9()
  call void @case10()
  call void @case11()
  call void @case12()
  call void @case13()
  call void @case14()
  call void @case15()
  call void @case16()
  call void @case17()
  call void @case18()
  call void @case19()
  call void @case20()
  call void @case21()
  call void @case22()
  call void @case23()
  call void @case24()
  call void @case25()
  call void @case26()
  call void @case27()
  call void @case28()
  call void @case29()
  call void @case30()
  call void @case31()
  call void @case32()
  call void @case33()
  call void @case34()
  call void @case35()
  call void @case36()
  call void @case37()
  call void @case38()
  call void @case39()
  call void @case40()
  call void @case41()
  call void @case42()
  call void @case43()
  call void @case44()
  call void @case45()
  call void @case46()
  call void @case47()
  call void @case48()
  call void @case49()
  call void @case50()
  call void @case51()
  call void @case52()
  call void @case53()
  call void @case54()
  call void @case55()
  call void @case56()
  call void @case57()
  call void @case58()
  call void @case59()
  call void @case60()
  call void @case61()
  call void @case62()
  call void @case63()
  call void @case64()
  call void @case65()
  call void @case66()
  call void @case67()
  call void @case68()
  call void @case69()
  call void @case70()
  call void @case71()
  call void @case72()
  call void @case73()
  call void @case74()
  call void @case75()
  call void @case76()
  call void @case77()
  call void @case78()
  call void @case79()
  call void @case80()
  call void @case81()
  call void @case82()
  call void @case83()
  call void @case84()
  call void @case85()
  call void @case86()
  call void @case87()
  call void @case88()
  %failures = load i32, ptr @failures
  ret i32 %failures
}
