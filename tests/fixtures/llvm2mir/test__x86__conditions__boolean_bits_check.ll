; Execution checker compiled by cg_test.py, independently of the tested module.
; Runs each function of boolean_bits.ll on every low byte below four
; patterns of high bits, with a false and a true comparison beside it, and
; works out the expected value from the bits with integer arithmetic.
; A failed check prints the function, x and y; main returns the number of
; failures, at most 255. Generated; each check is a call and a comparison.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@format = private constant [22 x i8] c"%s x=%#x y=%d failed\0A\00"
@high = private constant [4 x i32] [i32 0, i32 -256, i32 1515870720, i32 256]

@name.zext_trunc = private constant [11 x i8] c"zext_trunc\00"
@name.sext_trunc = private constant [11 x i8] c"sext_trunc\00"
@name.branch_trunc = private constant [13 x i8] c"branch_trunc\00"
@name.select_trunc = private constant [13 x i8] c"select_trunc\00"
@name.store_trunc = private constant [12 x i8] c"store_trunc\00"
@name.load_stored = private constant [12 x i8] c"load_stored\00"
@name.zeroext_argument = private constant [17 x i8] c"zeroext_argument\00"
@name.argument = private constant [9 x i8] c"argument\00"
@name.call_result = private constant [12 x i8] c"call_result\00"
@name.high_byte = private constant [10 x i8] c"high_byte\00"
@name.high_byte_load = private constant [15 x i8] c"high_byte_load\00"
@name.mask_lane = private constant [10 x i8] c"mask_lane\00"
@name.mask_insert = private constant [12 x i8] c"mask_insert\00"
@name.compare_lane = private constant [13 x i8] c"compare_lane\00"
@name.masked_extension = private constant [17 x i8] c"masked_extension\00"
@name.byte_extension = private constant [15 x i8] c"byte_extension\00"
@name.or_branch = private constant [10 x i8] c"or_branch\00"
@name.and_branch = private constant [11 x i8] c"and_branch\00"
@name.logical_or_arm = private constant [15 x i8] c"logical_or_arm\00"
@name.logical_and_arm = private constant [16 x i8] c"logical_and_arm\00"
@name.not_and_branch = private constant [15 x i8] c"not_and_branch\00"
@name.and_next_block = private constant [15 x i8] c"and_next_block\00"
@name.and_select = private constant [11 x i8] c"and_select\00"
@name.byte_mask_test = private constant [15 x i8] c"byte_mask_test\00"
@name.sign_of_extension = private constant [18 x i8] c"sign_of_extension\00"
@name.to_double = private constant [10 x i8] c"to_double\00"
@name.logical_or_branch = private constant [18 x i8] c"logical_or_branch\00"
@name.logical_and_branch = private constant [19 x i8] c"logical_and_branch\00"

declare i32 @printf(ptr, ...)
declare i32 @zext_trunc(i32)
declare i32 @sext_trunc(i32)
declare i32 @branch_trunc(i32)
declare i32 @select_trunc(i32, i32)
declare i32 @store_trunc(i32)
declare i32 @load_stored(i32)
declare i32 @zeroext_argument(i32)
declare i32 @argument(i32)
declare i32 @call_result(i32)
declare i32 @high_byte(i32)
declare i32 @high_byte_load(i32)
declare i32 @mask_lane(i32)
declare i32 @mask_insert(i32)
declare i32 @compare_lane(i32)
declare i32 @masked_extension(i32)
declare i32 @byte_extension(i32)
declare i32 @or_branch(i32, i32)
declare i32 @and_branch(i32, i32)
declare i32 @logical_or_arm(i32, i32)
declare i32 @logical_and_arm(i32, i32)
declare i32 @not_and_branch(i32, i32)
declare i32 @and_next_block(i32, i32)
declare i32 @and_select(i32, i32)
declare i32 @byte_mask_test(i32)
declare i32 @sign_of_extension(i32)
declare i32 @to_double(i32)
declare i32 @logical_or_branch(i32, i32)
declare i32 @logical_and_branch(i32, i32)

define internal void @check(ptr %name, i32 %got, i32 %want, i32 %x, i32 %y) {
entry:
  %ok = icmp eq i32 %got, %want
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 (ptr, ...) @printf(ptr @format, ptr %name, i32 %x, i32 %y)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %byte = and i32 %i, 255
  %pattern = lshr i32 %i, 8
  %slot = and i32 %pattern, 3
  %index = zext i32 %slot to i64
  %high.address = getelementptr [4 x i32], ptr @high, i64 0, i64 %index
  %high = load i32, ptr %high.address
  %x = or i32 %high, %byte
  ; y is 0 or 7: the comparisons y > 3 beside the boolean are false or true.
  %y.true = lshr i32 %i, 10
  %y = mul i32 %y.true, 7
  %k = lshr i32 %y, 2
  %lo = and i32 %x, 1
  %neg = sub i32 0, %lo
  %lo.1 = shl i32 %lo, 1
  %lo.3 = shl i32 %lo, 3
  %branch.lo = sub i32 9, %lo.1
  %branch.not.lo = add i32 7, %lo.1
  %x.1 = lshr i32 %x, 1
  %b1 = and i32 %x.1, 1
  %x.3 = lshr i32 %x, 3
  %b3 = and i32 %x.3, 1
  %x.7 = lshr i32 %x, 7
  %b7 = and i32 %x.7, 1
  %x.8 = lshr i32 %x, 8
  %b8 = and i32 %x.8, 1
  %b1.1 = shl i32 %b1, 1
  %branch.b1 = sub i32 9, %b1.1
  %b8.1 = shl i32 %b8, 1
  %branch.b8 = sub i32 9, %b8.1
  %lo.set = icmp ne i32 %lo, 0
  %select.lo = select i1 %lo.set, i32 %y, i32 22
  %or = or i32 %lo, %k
  %or.1 = shl i32 %or, 1
  %branch.or = sub i32 9, %or.1
  %and = and i32 %lo, %k
  %and.1 = shl i32 %and, 1
  %branch.and = sub i32 9, %and.1
  %and.set = icmp ne i32 %and, 0
  %select.and = select i1 %and.set, i32 %y, i32 -9
  %not.lo = xor i32 %lo, 1
  %not.and = and i32 %not.lo, %k
  %not.and.1 = shl i32 %not.and, 1
  %branch.not.and = sub i32 9, %not.and.1
  %r0 = call i32 @zext_trunc(i32 %x)
  call void @check(ptr @name.zext_trunc, i32 %r0, i32 %lo, i32 %x, i32 %y)
  %r1 = call i32 @sext_trunc(i32 %x)
  call void @check(ptr @name.sext_trunc, i32 %r1, i32 %neg, i32 %x, i32 %y)
  %r2 = call i32 @branch_trunc(i32 %x)
  call void @check(ptr @name.branch_trunc, i32 %r2, i32 %branch.lo, i32 %x, i32 %y)
  %r3 = call i32 @select_trunc(i32 %x, i32 %y)
  call void @check(ptr @name.select_trunc, i32 %r3, i32 %select.lo, i32 %x, i32 %y)
  %r4 = call i32 @store_trunc(i32 %x)
  call void @check(ptr @name.store_trunc, i32 %r4, i32 %lo, i32 %x, i32 %y)
  %r5 = call i32 @load_stored(i32 %x)
  call void @check(ptr @name.load_stored, i32 %r5, i32 %branch.not.lo, i32 %x, i32 %y)
  %r6 = call i32 @zeroext_argument(i32 %x)
  call void @check(ptr @name.zeroext_argument, i32 %r6, i32 %lo, i32 %x, i32 %y)
  %r7 = call i32 @argument(i32 %x)
  call void @check(ptr @name.argument, i32 %r7, i32 %lo, i32 %x, i32 %y)
  %r8 = call i32 @call_result(i32 %x)
  call void @check(ptr @name.call_result, i32 %r8, i32 %lo, i32 %x, i32 %y)
  %r9 = call i32 @high_byte(i32 %x)
  call void @check(ptr @name.high_byte, i32 %r9, i32 %branch.b8, i32 %x, i32 %y)
  %r10 = call i32 @high_byte_load(i32 %x)
  call void @check(ptr @name.high_byte_load, i32 %r10, i32 %b8, i32 %x, i32 %y)
  %r11 = call i32 @mask_lane(i32 %x)
  call void @check(ptr @name.mask_lane, i32 %r11, i32 %b3, i32 %x, i32 %y)
  %r12 = call i32 @mask_insert(i32 %x)
  call void @check(ptr @name.mask_insert, i32 %r12, i32 %lo.3, i32 %x, i32 %y)
  %r13 = call i32 @compare_lane(i32 %x)
  call void @check(ptr @name.compare_lane, i32 %r13, i32 %branch.b1, i32 %x, i32 %y)
  %r14 = call i32 @masked_extension(i32 %x)
  call void @check(ptr @name.masked_extension, i32 %r14, i32 0, i32 %x, i32 %y)
  %r15 = call i32 @byte_extension(i32 %x)
  call void @check(ptr @name.byte_extension, i32 %r15, i32 %lo, i32 %x, i32 %y)
  %r16 = call i32 @or_branch(i32 %x, i32 %y)
  call void @check(ptr @name.or_branch, i32 %r16, i32 %branch.or, i32 %x, i32 %y)
  %r17 = call i32 @and_branch(i32 %x, i32 %y)
  call void @check(ptr @name.and_branch, i32 %r17, i32 %branch.and, i32 %x, i32 %y)
  %r18 = call i32 @logical_or_arm(i32 %x, i32 %y)
  call void @check(ptr @name.logical_or_arm, i32 %r18, i32 %or, i32 %x, i32 %y)
  %r19 = call i32 @logical_and_arm(i32 %x, i32 %y)
  call void @check(ptr @name.logical_and_arm, i32 %r19, i32 %branch.and, i32 %x, i32 %y)
  %r20 = call i32 @not_and_branch(i32 %x, i32 %y)
  call void @check(ptr @name.not_and_branch, i32 %r20, i32 %branch.not.and, i32 %x, i32 %y)
  %r21 = call i32 @and_next_block(i32 %x, i32 %y)
  call void @check(ptr @name.and_next_block, i32 %r21, i32 %branch.and, i32 %x, i32 %y)
  %r22 = call i32 @and_select(i32 %x, i32 %y)
  call void @check(ptr @name.and_select, i32 %r22, i32 %select.and, i32 %x, i32 %y)
  %r23 = call i32 @byte_mask_test(i32 %x)
  call void @check(ptr @name.byte_mask_test, i32 %r23, i32 %b7, i32 %x, i32 %y)
  %r24 = call i32 @sign_of_extension(i32 %x)
  call void @check(ptr @name.sign_of_extension, i32 %r24, i32 %lo, i32 %x, i32 %y)
  %r25 = call i32 @to_double(i32 %x)
  call void @check(ptr @name.to_double, i32 %r25, i32 %lo, i32 %x, i32 %y)
  %r26 = call i32 @logical_or_branch(i32 %x, i32 %y)
  call void @check(ptr @name.logical_or_branch, i32 %r26, i32 %branch.or, i32 %x, i32 %y)
  %r27 = call i32 @logical_and_branch(i32 %x, i32 %y)
  call void @check(ptr @name.logical_and_branch, i32 %r27, i32 %branch.and, i32 %x, i32 %y)
  %i.next = add i32 %i, 1
  %more = icmp ult i32 %i.next, 2048
  br i1 %more, label %loop, label %done
done:
  %result = load i32, ptr @failures
  %many = icmp ugt i32 %result, 255
  %status = select i1 %many, i32 255, i32 %result
  ret i32 %status
}
