target triple = "x86_64-unknown-linux-gnu"

@input = internal global i32 4
@intel_global = external global i32
@name_mix = private constant [15 x i8] c"mixed dialects\00"
@name_symbol = private constant [14 x i8] c"symbol memory\00"
@name_flag = private constant [12 x i8] c"flag result\00"
@name_naked = private constant [15 x i8] c"naked template\00"
@name_goto = private constant [12 x i8] c"asm targets\00"

declare i32 @mixed_dialects(ptr)
declare ptr @intel_symbol()
declare i32 @intel_flag(i32)
declare i32 @intel_naked()
declare i32 @intel_goto(i32)
declare i32 @puts(ptr)

define internal i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %success, label %failure
success:
  ret i32 0
failure:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %mixed = call i32 @mixed_dialects(ptr @input)
  %mix_ok = icmp eq i32 %mixed, 11
  %symbol = call ptr @intel_symbol()
  %symbol_ok = icmp eq ptr %symbol, @intel_global
  %zero = call i32 @intel_flag(i32 0)
  %nonzero = call i32 @intel_flag(i32 1)
  %f0 = icmp eq i32 %zero, 1
  %f1 = icmp eq i32 %nonzero, 0
  %flag_ok = and i1 %f0, %f1
  %naked = call i32 @intel_naked()
  %naked_ok = icmp eq i32 %naked, 7
  %fallthrough = call i32 @intel_goto(i32 0)
  %taken = call i32 @intel_goto(i32 1)
  %fallthrough_ok = icmp eq i32 %fallthrough, 3
  %taken_ok = icmp eq i32 %taken, 8
  %goto_ok = and i1 %fallthrough_ok, %taken_ok
  %e0 = call i32 @check(i1 %mix_ok, ptr @name_mix)
  %e1 = call i32 @check(i1 %symbol_ok, ptr @name_symbol)
  %e2 = call i32 @check(i1 %flag_ok, ptr @name_flag)
  %e3 = call i32 @check(i1 %naked_ok, ptr @name_naked)
  %e4 = call i32 @check(i1 %goto_ok, ptr @name_goto)
  %e01 = add i32 %e0, %e1
  %e012 = add i32 %e01, %e2
  %e0123 = add i32 %e012, %e3
  %errors = add i32 %e0123, %e4
  ret i32 %errors
}
