; Pieces of a split vector load whose lanes nobody reads: none of them is
; loaded. Unread scalar loads go too, unless they are volatile.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; 462.libquantum's quantum_toffoli: the second field of 16-byte records,
; the even lanes of a wide load. Where the record matches the mask, its
; field is flipped in place.
define void @toffoli_v3(ptr %p, i64 %m, i64 %x) #1 {
  %v = load <8 x i64>, ptr %p, align 8
  %e = shufflevector <8 x i64> %v, <8 x i64> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %s = insertelement <4 x i64> poison, i64 %m, i64 0
  %b = shufflevector <4 x i64> %s, <4 x i64> poison, <4 x i32> zeroinitializer
  %a = and <4 x i64> %e, %b
  %c = icmp eq <4 x i64> %a, %b
  %c0 = extractelement <4 x i1> %c, i64 0
  br i1 %c0, label %t0, label %d0
t0:
  %l0 = extractelement <8 x i64> %v, i64 0
  %y0 = xor i64 %l0, %x
  store i64 %y0, ptr %p, align 8
  br label %d0
d0:
  %c1 = extractelement <4 x i1> %c, i64 1
  br i1 %c1, label %t1, label %d1
t1:
  %l2 = extractelement <8 x i64> %v, i64 2
  %y2 = xor i64 %l2, %x
  %p2 = getelementptr inbounds i8, ptr %p, i64 16
  store i64 %y2, ptr %p2, align 8
  br label %d1
d1:
  %c2 = extractelement <4 x i1> %c, i64 2
  br i1 %c2, label %t2, label %d2
t2:
  %l4 = extractelement <8 x i64> %v, i64 4
  %y4 = xor i64 %l4, %x
  %p4 = getelementptr inbounds i8, ptr %p, i64 32
  store i64 %y4, ptr %p4, align 8
  br label %d2
d2:
  %c3 = extractelement <4 x i1> %c, i64 3
  br i1 %c3, label %t3, label %d3
t3:
  %l6 = extractelement <8 x i64> %v, i64 6
  %y6 = xor i64 %l6, %x
  %p6 = getelementptr inbounds i8, ptr %p, i64 48
  store i64 %y6, ptr %p6, align 8
  br label %d3
d3:
  ret void
}

; The same on SSE2, comparing the first two records only: lanes 4 and 6
; feed compares nobody reads.
define void @toffoli_two(ptr %p, i64 %m, i64 %x) #0 {
  %v = load <8 x i64>, ptr %p, align 8
  %e = shufflevector <8 x i64> %v, <8 x i64> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %s = insertelement <4 x i64> poison, i64 %m, i64 0
  %b = shufflevector <4 x i64> %s, <4 x i64> poison, <4 x i32> zeroinitializer
  %a = and <4 x i64> %e, %b
  %c = icmp eq <4 x i64> %a, %b
  %c0 = extractelement <4 x i1> %c, i64 0
  br i1 %c0, label %t0, label %d0
t0:
  %l0 = extractelement <8 x i64> %v, i64 0
  %y0 = xor i64 %l0, %x
  store i64 %y0, ptr %p, align 8
  br label %d0
d0:
  %c1 = extractelement <4 x i1> %c, i64 1
  br i1 %c1, label %t1, label %d1
t1:
  %l2 = extractelement <8 x i64> %v, i64 2
  %y2 = xor i64 %l2, %x
  %p2 = getelementptr inbounds i8, ptr %p, i64 16
  store i64 %y2, ptr %p2, align 8
  br label %d1
d1:
  ret void
}

; An unread load goes, a volatile one stays.
define void @unread(ptr %p) #0 {
  %a = load i32, ptr %p, align 4
  %b = load volatile i32, ptr %p, align 4
  ret void
}

; Only the first record's compare is read, after a store to the memory the
; load read: its field is loaded before the store, the others not at all.
define i1 @before_store(ptr %p, i64 %m) #0 {
  %v = load <8 x i64>, ptr %p, align 8
  store i64 0, ptr %p, align 8
  %e = shufflevector <8 x i64> %v, <8 x i64> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %s = insertelement <4 x i64> poison, i64 %m, i64 0
  %b = shufflevector <4 x i64> %s, <4 x i64> poison, <4 x i32> zeroinitializer
  %a = and <4 x i64> %e, %b
  %c = icmp eq <4 x i64> %a, %b
  %c0 = extractelement <4 x i1> %c, i64 0
  ret i1 %c0
}

attributes #0 = { nounwind "target-cpu"="x86-64" }
attributes #1 = { nounwind "target-cpu"="x86-64-v3" }
