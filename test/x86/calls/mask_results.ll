; Functions that return masks `<N x i1>`: each lane is returned in a lane of a
; 128-bit vector, whatever the width of the compare that made it. A received
; one is read from there, after an invoke on its normal edge only.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @__gxx_personality_v0(...)

define <8 x i1> @from_dwords(<8 x i32> %a) #0 {
  %c = icmp eq <8 x i32> %a, zeroinitializer
  ret <8 x i1> %c
}

define <4 x i1> @from_words(<4 x i16> %a) #0 {
  %c = icmp eq <4 x i16> %a, zeroinitializer
  ret <4 x i1> %c
}

define <8 x i1> @zero() #0 {
  ret <8 x i1> zeroinitializer
}

define <8 x i1> @constant() #0 {
  ret <8 x i1> <i1 1, i1 0, i1 1, i1 0, i1 0, i1 0, i1 1, i1 1>
}

define <4 x i1> @either(i1 %c, <4 x i1> %m) #0 {
  br i1 %c, label %given, label %fixed

given:
  ret <4 x i1> %m

fixed:
  ret <4 x i1> <i1 0, i1 1, i1 1, i1 0>
}

define i8 @invoked(<8 x i32> %a) #0 personality ptr @__gxx_personality_v0 {
  %m = invoke <8 x i1> @from_dwords(<8 x i32> %a)
          to label %normal unwind label %pad

normal:
  %bits = bitcast <8 x i1> %m to i8
  ret i8 %bits

pad:
  %l = landingpad { ptr, i32 }
          cleanup
  ret i8 1
}

; The normal destination has another predecessor: the edge is split.
define i8 @invoked_join(i1 %c, <8 x i32> %a) #0 personality ptr @__gxx_personality_v0 {
  br i1 %c, label %do, label %join

do:
  %m = invoke <8 x i1> @from_dwords(<8 x i32> %a)
          to label %join unwind label %pad

join:
  %p = phi <8 x i1> [ zeroinitializer, %0 ], [ %m, %do ]
  %bits = bitcast <8 x i1> %p to i8
  ret i8 %bits

pad:
  %l = landingpad { ptr, i32 }
          cleanup
  ret i8 1
}

attributes #0 = { noinline "target-cpu"="haswell" }
