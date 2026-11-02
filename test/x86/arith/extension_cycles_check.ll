target triple = "x86_64-unknown-linux-gnu"
@data = private constant [8 x i8] c"\01\80\FF\7F\09\23\42\00"
@table = internal global [256 x i8] zeroinitializer
@name_a = private constant [22 x i8] c"index zero iterations\00"
@name_b = private constant [15 x i8] c"index retained\00"
@name_c = private constant [15 x i8] c"index replaced\00"
@name_d = private constant [22 x i8] c"dirty zero iterations\00"
@name_e = private constant [15 x i8] c"dirty retained\00"
@name_f = private constant [15 x i8] c"dirty replaced\00"
@name_g = private constant [23 x i8] c"signed negative update\00"
@name_h = private constant [25 x i8] c"signed retained negative\00"
declare i32 @puts(ptr)
declare i64 @carried_index(ptr, ptr, i32, i1)
declare i64 @carried_dirty(i64, ptr, i32, i1)
declare i64 @carried_signed(ptr, i32, i1)

define internal i32 @check(i64 %actual, i64 %expected, ptr %name) {
  %ok = icmp eq i64 %actual, %expected
  br i1 %ok, label %good, label %bad
bad:
  %ignored = call i32 @puts(ptr %name)
  ret i32 1
good:
  ret i32 0
}

define i32 @main() {
  %one = getelementptr [256 x i8], ptr @table, i64 0, i64 1
  %high = getelementptr [256 x i8], ptr @table, i64 0, i64 128
  store i8 17, ptr %one
  store i8 42, ptr %high
  %a = call i64 @carried_index(ptr @table, ptr @data, i32 0, i1 true)
  %ca = call i32 @check(i64 %a, i64 17, ptr @name_a)
  %b = call i64 @carried_index(ptr @table, ptr @data, i32 5, i1 false)
  %cb = call i32 @check(i64 %b, i64 17, ptr @name_b)
  %c = call i64 @carried_index(ptr @table, ptr @data, i32 5, i1 true)
  %cc = call i32 @check(i64 %c, i64 42, ptr @name_c)
  %d = call i64 @carried_dirty(i64 -1, ptr @data, i32 0, i1 false)
  %cd = call i32 @check(i64 %d, i64 4294967295, ptr @name_d)
  %e = call i64 @carried_dirty(i64 -4294967295, ptr @data, i32 5, i1 false)
  %ce = call i32 @check(i64 %e, i64 1, ptr @name_e)
  %f = call i64 @carried_dirty(i64 -1, ptr @data, i32 5, i1 true)
  %cf = call i32 @check(i64 %f, i64 128, ptr @name_f)
  %g = call i64 @carried_signed(ptr @data, i32 5, i1 true)
  %cg = call i32 @check(i64 %g, i64 -128, ptr @name_g)
  %negative = getelementptr [8 x i8], ptr @data, i64 0, i64 2
  %h = call i64 @carried_signed(ptr %negative, i32 5, i1 false)
  %ch = call i32 @check(i64 %h, i64 -1, ptr @name_h)
  %ab = add i32 %ca, %cb
  %abc = add i32 %ab, %cc
  %abcd = add i32 %abc, %cd
  %abcde = add i32 %abcd, %ce
  %abcdef = add i32 %abcde, %cf
  %abcdefg = add i32 %abcdef, %cg
  %all = add i32 %abcdefg, %ch
  ret i32 %all
}
