; Compares of vectors of an odd lane count, or one that is no power of
; two, and a select under their masks. A mask is legal as it is only where
; the compare's sign extension reads it, and goes in the chunks of the
; extension's pieces, which widening pads: the mask of a <3 x i32>
; compare is made as one of <4 x i32> pieces, never in chunks of three
; lanes (`_chunked()` in isel/vector_legalize.py). odd_masks_lanes.ll has
; all of them for the runtime check.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @slt_3xi16(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <3 x i16>, ptr %p, align 1
  %b = load <3 x i16>, ptr %q, align 1
  %c = icmp slt <3 x i16> %a, %b
  %s = select <3 x i1> %c, <3 x i16> %a, <3 x i16> %b
  store <3 x i16> %s, ptr %o, align 1
  ret void
}

define void @slt_3xi32(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %c = icmp slt <3 x i32> %a, %b
  %s = select <3 x i1> %c, <3 x i32> %a, <3 x i32> %b
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

define void @ugt_5xi8(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <5 x i8>, ptr %p, align 1
  %b = load <5 x i8>, ptr %q, align 1
  %c = icmp ugt <5 x i8> %a, %b
  %s = select <5 x i1> %c, <5 x i8> %a, <5 x i8> %b
  store <5 x i8> %s, ptr %o, align 1
  ret void
}

define void @slt_6xi16(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <6 x i16>, ptr %p, align 1
  %b = load <6 x i16>, ptr %q, align 1
  %c = icmp slt <6 x i16> %a, %b
  %s = select <6 x i1> %c, <6 x i16> %a, <6 x i16> %b
  store <6 x i16> %s, ptr %o, align 1
  ret void
}

define void @ugt_7xi16(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <7 x i16>, ptr %p, align 1
  %b = load <7 x i16>, ptr %q, align 1
  %c = icmp ugt <7 x i16> %a, %b
  %s = select <7 x i1> %c, <7 x i16> %a, <7 x i16> %b
  store <7 x i16> %s, ptr %o, align 1
  ret void
}

define void @slt_12xi8(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <12 x i8>, ptr %p, align 1
  %b = load <12 x i8>, ptr %q, align 1
  %c = icmp slt <12 x i8> %a, %b
  %s = select <12 x i1> %c, <12 x i8> %a, <12 x i8> %b
  store <12 x i8> %s, ptr %o, align 1
  ret void
}

attributes #0 = { nounwind "target-cpu"="x86-64" }
attributes #1 = { nounwind "target-cpu"="x86-64-v2" }
attributes #2 = { nounwind "target-cpu"="x86-64-v3" }
