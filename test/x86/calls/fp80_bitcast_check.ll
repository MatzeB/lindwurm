target triple = "x86_64-unknown-linux-gnu"

declare i64 @exponent(x86_fp80)
declare i64 @significand(x86_fp80)
declare x86_fp80 @from_bits(i64, i16)
declare void @raw_bits(ptr, i64, i16)
declare i32 @puts(ptr)

@failures = internal global i32 0
@decode = private constant [17 x i8] c"decode fp80 bits\00"
@encode = private constant [17 x i8] c"encode fp80 bits\00"
@raw = private constant [17 x i8] c"raw fp80 carrier\00"
@ok = private constant [16 x i8] c"fp80 bitcast ok\00"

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
  %exp = call i64 @exponent(x86_fp80 0xKC001A3456789ABCDEF01)
  %sig = call i64 @significand(x86_fp80 0xKC001A3456789ABCDEF01)
  %exp_ok = icmp eq i64 %exp, 16385
  %sig_ok = icmp eq i64 %sig, u0xA3456789ABCDEF01
  %decoded = and i1 %exp_ok, %sig_ok
  call void @check(i1 %decoded, ptr @decode)

  %value = call x86_fp80 @from_bits(i64 u0x8000000000000001, i16 16383)
  %encoded = fcmp oeq x86_fp80 %value, 0xK3FFF8000000000000001
  call void @check(i1 %encoded, ptr @encode)

  %bytes = alloca [16 x i8], align 8
  call void @raw_bits(ptr %bytes, i64 u0x0123456789ABCDEF, i16 -2)
  %lo = load i64, ptr %bytes, align 8
  %hi_addr = getelementptr i8, ptr %bytes, i64 8
  %hi = load i16, ptr %hi_addr, align 2
  %lo_ok = icmp eq i64 %lo, u0x0123456789ABCDEF
  %hi_ok = icmp eq i16 %hi, -2
  %raw_ok = and i1 %lo_ok, %hi_ok
  call void @check(i1 %raw_ok, ptr @raw)

  %result = load i32, ptr @failures
  %passed = icmp eq i32 %result, 0
  br i1 %passed, label %success, label %done
success:
  call i32 @puts(ptr @ok)
  br label %done
done:
  ret i32 %result
}
