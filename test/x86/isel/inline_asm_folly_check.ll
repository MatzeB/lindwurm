target triple = "x86_64-unknown-linux-gnu"

declare i8 @carry(i32, i32)
declare {i32, i8, i32} @flags_pair(i32, i32)
declare i32 @flag_across_asm(i32)
declare i32 @bool_byte(i32)
declare i32 @bool_wide(i32)
declare i32 @bool_tied(i32)
declare i32 @ip_int()
declare ptr @ip_symbol()
declare i32 @ip_reg(ptr)
declare i32 @puts(ptr)

@ip_address = external global [2 x i32]
@failures = internal global i32 0
@carry_name = private constant [6 x i8] c"carry\00"
@flags_name = private constant [13 x i8] c"flag outputs\00"
@live_name = private constant [18 x i8] c"flags across asms\00"
@bool_name = private constant [11 x i8] c"boolean i1\00"
@ip_name = private constant [11 x i8] c"ip operand\00"
@ok = private constant [14 x i8] c"inline asm ok\00"

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
  %true_carry = call i8 @carry(i32 1, i32 2)
  %false_carry = call i8 @carry(i32 -1, i32 0)
  %carry_set = icmp eq i8 %true_carry, 1
  %carry_clear = icmp eq i8 %false_carry, 0
  %carry_ok = and i1 %carry_set, %carry_clear
  call void @check(i1 %carry_ok, ptr @carry_name)

  %unsigned_wrap = call {i32, i8, i32} @flags_pair(i32 -1, i32 1)
  %signed_wrap = call {i32, i8, i32} @flags_pair(i32 2147483647, i32 1)
  %sum = extractvalue {i32, i8, i32} %unsigned_wrap, 0
  %unsigned_cf = extractvalue {i32, i8, i32} %unsigned_wrap, 1
  %unsigned_of = extractvalue {i32, i8, i32} %unsigned_wrap, 2
  %signed_cf = extractvalue {i32, i8, i32} %signed_wrap, 1
  %signed_of = extractvalue {i32, i8, i32} %signed_wrap, 2
  %sum_ok = icmp eq i32 %sum, 0
  %uc_ok = icmp eq i8 %unsigned_cf, 1
  %uo_ok = icmp eq i32 %unsigned_of, 0
  %sc_ok = icmp eq i8 %signed_cf, 0
  %so_ok = icmp eq i32 %signed_of, 1
  %unsigned_ok = and i1 %uc_ok, %uo_ok
  %signed_ok = and i1 %sc_ok, %so_ok
  %arithmetic_ok = and i1 %unsigned_ok, %signed_ok
  %flags_ok = and i1 %sum_ok, %arithmetic_ok
  call void @check(i1 %flags_ok, ptr @flags_name)

  %zero = call i32 @flag_across_asm(i32 0)
  %negative = call i32 @flag_across_asm(i32 -1)
  %zero_ok = icmp eq i32 %zero, 1
  %negative_ok = icmp eq i32 %negative, 2
  %live_ok = and i1 %zero_ok, %negative_ok
  call void @check(i1 %live_ok, ptr @live_name)

  %byte = call i32 @bool_byte(i32 254)
  %wide = call i32 @bool_wide(i32 -1)
  %byte_ok = icmp eq i32 %byte, 0
  %wide_ok = icmp eq i32 %wide, 1
  %tied = call i32 @bool_tied(i32 -2)
  %tied_ok = icmp eq i32 %tied, 1
  %plain_bool_ok = and i1 %byte_ok, %wide_ok
  %bool_ok = and i1 %plain_bool_ok, %tied_ok
  call void @check(i1 %bool_ok, ptr @bool_name)

  %immediate = call i32 @ip_int()
  %symbol = call ptr @ip_symbol()
  %data = call i32 @ip_reg(ptr %symbol)
  %expected = getelementptr [2 x i32], ptr @ip_address, i64 0, i64 1
  %immediate_ok = icmp eq i32 %immediate, 42
  %symbol_ok = icmp eq ptr %symbol, %expected
  %data_ok = icmp eq i32 %data, 456
  %constant_ok = and i1 %immediate_ok, %symbol_ok
  %ip_ok = and i1 %constant_ok, %data_ok
  call void @check(i1 %ip_ok, ptr @ip_name)

  %result = load i32, ptr @failures
  %passed = icmp eq i32 %result, 0
  br i1 %passed, label %success, label %done
success:
  call i32 @puts(ptr @ok)
  br label %done
done:
  ret i32 %result
}
