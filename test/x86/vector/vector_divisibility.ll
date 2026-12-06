target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare <8 x i64> @llvm.masked.gather.v8i64.v8p0(<8 x ptr>, <8 x i1>, <8 x i64>)
declare i64 @llvm.vector.reduce.add.v8i64(<8 x i64>)
declare i32 @llvm.vector.reduce.add.v8i32(<8 x i32>)
declare i16 @llvm.vector.reduce.add.v8i16(<8 x i16>)

define i64 @gather_divisible(ptr %base, ptr %indices, ptr %limits, ptr %prior) #0 {
  %index = load <8 x i64>, ptr %indices, align 8
  %limit = load <8 x i64>, ptr %limits, align 8
  %acc = load <8 x i64>, ptr %prior, align 8
  %active = icmp ult <8 x i64> %index, %limit
  %ptrs = getelementptr i64, ptr %base, <8 x i64> %index
  %values = call <8 x i64> @llvm.masked.gather.v8i64.v8p0(<8 x ptr> align 8 %ptrs, <8 x i1> %active, <8 x i64> splat (i64 1))
  %remainder = urem <8 x i64> %values, splat (i64 1000003)
  %multiple = icmp eq <8 x i64> %remainder, zeroinitializer
  %delta = zext <8 x i1> %multiple to <8 x i64>
  %new = add <8 x i64> %acc, %delta
  %ret = call i64 @llvm.vector.reduce.add.v8i64(<8 x i64> %new)
  ret i64 %ret
}

define i64 @gather_constant_mask(ptr %base, ptr %indices, ptr %prior) #0 {
  %index = load <8 x i64>, ptr %indices, align 8
  %input = load <8 x i64>, ptr %prior, align 8
  %ptrs = getelementptr i64, ptr %base, <8 x i64> %index
  %values = call <8 x i64> @llvm.masked.gather.v8i64.v8p0(<8 x ptr> align 8 %ptrs, <8 x i1> <i1 true, i1 false, i1 true, i1 false, i1 true, i1 false, i1 true, i1 false>, <8 x i64> %input)
  %ret = call i64 @llvm.vector.reduce.add.v8i64(<8 x i64> %values)
  ret i64 %ret
}

define i32 @divisible_dwords(ptr %p) #0 {
  %x = load <8 x i32>, ptr %p, align 4
  %r = urem <8 x i32> %x, splat (i32 11)
  %ne = icmp ne <8 x i32> %r, splat (i32 5)
  %v = zext <8 x i1> %ne to <8 x i32>
  %n = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %v)
  ret i32 %n
}

define i16 @divisible_words(ptr %p) #0 {
  %x = load <8 x i16>, ptr %p, align 2
  %r = srem <8 x i16> %x, splat (i16 -7)
  %eq = icmp eq <8 x i16> zeroinitializer, %r
  %v = zext <8 x i1> %eq to <8 x i16>
  %n = call i16 @llvm.vector.reduce.add.v8i16(<8 x i16> %v)
  ret i16 %n
}

define void @quot_rem_gather(ptr %base, ptr %indices, ptr %limits, ptr %out) #0 {
  %index = load <8 x i64>, ptr %indices, align 8
  %limit = load <8 x i64>, ptr %limits, align 8
  %active = icmp ult <8 x i64> %index, %limit
  %ptrs = getelementptr i64, ptr %base, <8 x i64> %index
  %values = call <8 x i64> @llvm.masked.gather.v8i64.v8p0(<8 x ptr> align 8 %ptrs, <8 x i1> %active, <8 x i64> splat (i64 -1))
  %quot = udiv <8 x i64> %values, splat (i64 1000003)
  %rem = urem <8 x i64> %values, splat (i64 1000002)
  %second = getelementptr i64, ptr %out, i64 8
  store <8 x i64> %quot, ptr %out, align 8
  store <8 x i64> %rem, ptr %second, align 8
  ret void
}

define i32 @count_multiples(ptr %p) #0 {
  %x = load <8 x i32>, ptr %p, align 4
  %r5 = urem <8 x i32> %x, splat (i32 5)
  %r11 = urem <8 x i32> %x, splat (i32 11)
  %m5 = icmp eq <8 x i32> %r5, zeroinitializer
  %m11 = icmp eq <8 x i32> %r11, zeroinitializer
  %mask = or <8 x i1> %m5, %m11
  %selected = select <8 x i1> %mask, <8 x i32> splat (i32 1), <8 x i32> zeroinitializer
  %count = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %selected)
  ret i32 %count
}

attributes #0 = { "target-cpu"="znver5" }
