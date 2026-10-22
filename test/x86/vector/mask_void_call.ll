; Reduced from CLAMR PowerParser::get_rb_satsize with llvm-reduce.
; Lane-bound mask analysis visits the scalar users of an extracted mask lane.
; Void calls must not be mistaken for vector min/max calls with a result.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @llvm.assume(i1)
declare void @observe(i1)
declare void @pure_observe(i1) memory(none)

define void @assume_lane(ptr %source) {
  %values = load <4 x i64>, ptr %source, align 8
  %mask = icmp ne <4 x i64> %values, zeroinitializer
  %lane = extractelement <4 x i1> %mask, i64 0
  call void @llvm.assume(i1 %lane)
  ret void
}

define void @observe_lane(ptr %source) {
  %values = load <4 x i64>, ptr %source, align 8
  %mask = icmp ne <4 x i64> %values, zeroinitializer
  %lane = extractelement <4 x i1> %mask, i64 1
  call void @observe(i1 %lane)
  ret void
}

define void @pure_observe_lane(ptr %source) {
  %values = load <4 x i64>, ptr %source, align 8
  %mask = icmp ne <4 x i64> %values, zeroinitializer
  %lane = extractelement <4 x i1> %mask, i64 2
  call void @pure_observe(i1 %lane)
  ret void
}
