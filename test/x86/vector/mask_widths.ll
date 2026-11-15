; The lane width of a mask made from masks of different widths. A mask
; takes the lanes of the compare that makes it; one that combines a qword
; compare with a dword compare has to settle on one of them, and takes the
; width that needs the fewest conversions, counting what its readers take
; it at (isel/vector_masks.py, `_settle_widths()`). ReedSolomon's decoder
; combines the tail mask of a folded loop, a compare of qword indices, with
; a compare of the dwords a masked load read under it, for a masked store
; of dwords: the tail mask is narrowed for the load anyway, so the two
; dword masks combine with one `vandps`.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare <8 x i32> @llvm.masked.load.v8i32.p0(ptr, <8 x i1>, <8 x i32>)
declare void @llvm.masked.store.v8i32.p0(<8 x i32>, ptr, <8 x i1>)

; Qword mask first, dword readers: one vandps of dword masks.
define void @narrow_and(ptr %p, ptr %indexes, ptr %lasts, ptr %steps) #0 {
  %index = load <8 x i64>, ptr %indexes, align 8
  %last = load <8 x i64>, ptr %lasts, align 8
  %step = load <8 x i32>, ptr %steps, align 4
  %active = icmp ule <8 x i64> %index, %last
  %old = call <8 x i32> @llvm.masked.load.v8i32.p0(ptr align 4 %p, <8 x i1> %active, <8 x i32> poison)
  %valid = icmp ne <8 x i32> %old, splat (i32 -1)
  %both = select <8 x i1> %active, <8 x i1> %valid, <8 x i1> zeroinitializer
  %new = add <8 x i32> %old, %step
  call void @llvm.masked.store.v8i32.p0(<8 x i32> %new, ptr align 4 %p, <8 x i1> %both)
  ret void
}

; The same through a chain of mask operations: the `and` and its `freeze`
; take dword lanes together, where each alone would keep the qword lanes.
define void @narrow_chain(ptr %p, ptr %indexes, ptr %lasts, ptr %steps) #0 {
  %index = load <8 x i64>, ptr %indexes, align 8
  %last = load <8 x i64>, ptr %lasts, align 8
  %step = load <8 x i32>, ptr %steps, align 4
  %active = icmp ule <8 x i64> %index, %last
  %old = call <8 x i32> @llvm.masked.load.v8i32.p0(ptr align 4 %p, <8 x i1> %active, <8 x i32> poison)
  %valid = icmp ne <8 x i32> %old, splat (i32 -1)
  %both = and <8 x i1> %active, %valid
  %frozen = freeze <8 x i1> %both
  %new = add <8 x i32> %old, %step
  call void @llvm.masked.store.v8i32.p0(<8 x i32> %new, ptr align 4 %p, <8 x i1> %frozen)
  ret void
}

; Dword mask first, qword readers: the dword mask is widened once, and
; nothing is narrowed.
define void @wide_and(ptr %o, ptr %a, ptr %b, ptr %x, ptr %y, ptr %u, ptr %v) #0 {
  %va = load <8 x i32>, ptr %a, align 4
  %vb = load <8 x i32>, ptr %b, align 4
  %vx = load <8 x i64>, ptr %x, align 8
  %vy = load <8 x i64>, ptr %y, align 8
  %vu = load <8 x i64>, ptr %u, align 8
  %vv = load <8 x i64>, ptr %v, align 8
  %narrow = icmp slt <8 x i32> %va, %vb
  %wide = icmp slt <8 x i64> %vx, %vy
  %both = and <8 x i1> %narrow, %wide
  %r = select <8 x i1> %both, <8 x i64> %vu, <8 x i64> %vv
  store <8 x i64> %r, ptr %o, align 8
  ret void
}

; Readers of both widths: neither width saves a conversion, and the mask
; keeps the lanes of its first source, the qword compare. Its lanes are all
; sign bits, through the shuffles that split the widened dword mask into
; pieces as well (`num_sign_bits()`), so the dword reader gets them through
; `vpackssdw` and `vpermq`.
define void @both_widths(ptr %o, ptr %o32, ptr %a, ptr %b, ptr %x, ptr %y, ptr %u, ptr %v) #0 {
  %va = load <8 x i32>, ptr %a, align 4
  %vb = load <8 x i32>, ptr %b, align 4
  %vx = load <8 x i64>, ptr %x, align 8
  %vy = load <8 x i64>, ptr %y, align 8
  %vu = load <8 x i64>, ptr %u, align 8
  %vv = load <8 x i64>, ptr %v, align 8
  %wide = icmp slt <8 x i64> %vx, %vy
  %narrow = icmp slt <8 x i32> %va, %vb
  %both = or <8 x i1> %wide, %narrow
  %r = select <8 x i1> %both, <8 x i64> %vu, <8 x i64> %vv
  store <8 x i64> %r, ptr %o, align 8
  %r32 = select <8 x i1> %both, <8 x i32> %va, <8 x i32> %vb
  store <8 x i32> %r32, ptr %o32, align 4
  ret void
}

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
