target triple = "x86_64-unknown-linux-gnu"

@words = private constant <16 x i32> splat (i32 -2147450880)
@bytes = private constant <16 x i32> splat (i32 -1)
@ok = private constant [18 x i8] c"LLVM 21 VNNI okay\00"
@bad0 = private constant [21 x i8] c"vpdpbusd 128 VEX bad\00"
@bad1 = private constant [22 x i8] c"vpdpbusds 256 VEX bad\00"
@bad2 = private constant [22 x i8] c"vpdpwssd 256 EVEX bad\00"
@bad3 = private constant [23 x i8] c"vpdpwssds 512 EVEX bad\00"

declare i32 @puts(ptr)

declare <4 x i32> @vpdpbusd_128_vex(<4 x i32>, <4 x i32>, <4 x i32>)
declare <8 x i32> @vpdpbusds_256_vex(<8 x i32>, <8 x i32>, ptr)
declare <8 x i32> @vpdpwssd_256_evex(<8 x i32>, <8 x i32>, <8 x i32>)
declare <16 x i32> @vpdpwssds_512_wide(<16 x i32>, <16 x i32>, ptr)

define internal i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %message)
  ret i32 1
}

define i32 @main() #0 {
  %r0 = call <4 x i32> @vpdpbusd_128_vex(<4 x i32> splat (i32 2000), <4 x i32> splat (i32 -1), <4 x i32> splat (i32 -1))
  %eq0 = icmp eq <4 x i32> %r0, splat (i32 980)
  %bits0 = bitcast <4 x i1> %eq0 to i4
  %ok0 = icmp eq i4 %bits0, -1
  %r1 = call <8 x i32> @vpdpbusds_256_vex(<8 x i32> splat (i32 -2147483648), <8 x i32> splat (i32 -1), ptr @bytes)
  %eq1 = icmp eq <8 x i32> %r1, splat (i32 -2147483648)
  %bits1 = bitcast <8 x i1> %eq1 to i8
  %ok1 = icmp eq i8 %bits1, -1
  %r2 = call <8 x i32> @vpdpwssd_256_evex(<8 x i32> splat (i32 1), <8 x i32> splat (i32 -2147450880), <8 x i32> splat (i32 -2147450880))
  %eq2 = icmp eq <8 x i32> %r2, splat (i32 -2147483647)
  %bits2 = bitcast <8 x i1> %eq2 to i8
  %ok2 = icmp eq i8 %bits2, -1
  %r3 = call <16 x i32> @vpdpwssds_512_wide(<16 x i32> splat (i32 1), <16 x i32> splat (i32 -2147450880), ptr @words)
  %eq3 = icmp eq <16 x i32> %r3, splat (i32 2147483647)
  %bits3 = bitcast <16 x i1> %eq3 to i16
  %ok3 = icmp eq i16 %bits3, -1
  %f0 = call i32 @check(i1 %ok0, ptr @bad0)
  %f1 = call i32 @check(i1 %ok1, ptr @bad1)
  %f2 = call i32 @check(i1 %ok2, ptr @bad2)
  %f3 = call i32 @check(i1 %ok3, ptr @bad3)
  %ab = add i32 %f0, %f1
  %cd = add i32 %f2, %f3
  %status = add i32 %ab, %cd
  %all = icmp eq i32 %status, 0
  br i1 %all, label %success, label %done
success:
  call i32 @puts(ptr @ok)
  br label %done
done:
  ret i32 %status
}

attributes #0 = { "target-features"="+avx512f,+avx512vl,+avx512vnni,+avxvnni" }
