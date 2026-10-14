; Gathers and scatters a mask may turn lanes off of, as clang's vectorizer
; makes them for conditional indexed loads (espresso, ispell, SPASS).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Load table[index[i]] where index[i] is not negative, -1 elsewhere.
define void @gather_where(ptr %table, ptr %index, ptr %out) {
  %indices = load <4 x i32>, ptr %index, align 4
  %valid = icmp sgt <4 x i32> %indices, splat (i32 -1)
  %wide = sext <4 x i32> %indices to <4 x i64>
  %pointers = getelementptr inbounds i32, ptr %table, <4 x i64> %wide
  %values = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %pointers, i32 4, <4 x i1> %valid, <4 x i32> splat (i32 -1))
  store <4 x i32> %values, ptr %out, align 4
  ret void
}

; Every other lane, with zeros elsewhere.
define void @gather_even(ptr %table, ptr %index, ptr %out) {
  %indices = load <4 x i64>, ptr %index, align 8
  %pointers = getelementptr inbounds i32, ptr %table, <4 x i64> %indices
  %values = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %pointers, i32 4, <4 x i1> <i1 true, i1 false, i1 true, i1 false>, <4 x i32> zeroinitializer)
  store <4 x i32> %values, ptr %out, align 4
  ret void
}

; Every lane: vector legalization takes it apart.
define void @gather_all(ptr %table, ptr %index, ptr %out) {
  %indices = load <2 x i64>, ptr %index, align 8
  %pointers = getelementptr inbounds double, ptr %table, <2 x i64> %indices
  %values = call <2 x double> @llvm.masked.gather.v2f64.v2p0(<2 x ptr> %pointers, i32 8, <2 x i1> splat (i1 true), <2 x double> poison)
  store <2 x double> %values, ptr %out, align 8
  ret void
}

; Store value[i] to table[index[i]] where it is not zero.
define void @scatter_nonzero(ptr %table, ptr %index, ptr %value) {
  %indices = load <2 x i64>, ptr %index, align 8
  %values = load <2 x i64>, ptr %value, align 8
  %pointers = getelementptr inbounds i64, ptr %table, <2 x i64> %indices
  %nonzero = icmp ne <2 x i64> %values, zeroinitializer
  call void @llvm.masked.scatter.v2i64.v2p0(<2 x i64> %values, <2 x ptr> %pointers, i32 8, <2 x i1> %nonzero)
  ret void
}

declare <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr>, i32, <4 x i1>, <4 x i32>)
declare <2 x double> @llvm.masked.gather.v2f64.v2p0(<2 x ptr>, i32, <2 x i1>, <2 x double>)
declare void @llvm.masked.scatter.v2i64.v2p0(<2 x i64>, <2 x ptr>, i32, <2 x i1>)
