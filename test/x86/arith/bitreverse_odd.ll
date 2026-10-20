; Odd-width scalar bitreverse, reduced from SPEC gcc's tree.c.
; The i64 wrappers also exercise truncation with nonzero upper input bits.
target triple = "x86_64-unknown-linux-gnu"

declare i1 @llvm.bitreverse.i1(i1)
define i64 @reverse1(i64 %x) #0 {
  %narrow = trunc i64 %x to i1
  %r = call i1 @llvm.bitreverse.i1(i1 %narrow)
  %wide = zext i1 %r to i64
  ret i64 %wide
}

declare i3 @llvm.bitreverse.i3(i3)
define i64 @reverse3(i64 %x) #0 {
  %narrow = trunc i64 %x to i3
  %r = call i3 @llvm.bitreverse.i3(i3 %narrow)
  %wide = zext i3 %r to i64
  ret i64 %wide
}

declare i7 @llvm.bitreverse.i7(i7)
define i64 @reverse7(i64 %x) #0 {
  %narrow = trunc i64 %x to i7
  %r = call i7 @llvm.bitreverse.i7(i7 %narrow)
  %wide = zext i7 %r to i64
  ret i64 %wide
}

declare i9 @llvm.bitreverse.i9(i9)
define i64 @reverse9(i64 %x) #0 {
  %narrow = trunc i64 %x to i9
  %r = call i9 @llvm.bitreverse.i9(i9 %narrow)
  %wide = zext i9 %r to i64
  ret i64 %wide
}

declare i13 @llvm.bitreverse.i13(i13)
define i64 @reverse13(i64 %x) #0 {
  %narrow = trunc i64 %x to i13
  %r = call i13 @llvm.bitreverse.i13(i13 %narrow)
  %wide = zext i13 %r to i64
  ret i64 %wide
}

declare i17 @llvm.bitreverse.i17(i17)
define i64 @reverse17(i64 %x) #0 {
  %narrow = trunc i64 %x to i17
  %r = call i17 @llvm.bitreverse.i17(i17 %narrow)
  %wide = zext i17 %r to i64
  ret i64 %wide
}

declare i31 @llvm.bitreverse.i31(i31)
define i64 @reverse31(i64 %x) #0 {
  %narrow = trunc i64 %x to i31
  %r = call i31 @llvm.bitreverse.i31(i31 %narrow)
  %wide = zext i31 %r to i64
  ret i64 %wide
}

declare i33 @llvm.bitreverse.i33(i33)
define i64 @reverse33(i64 %x) #0 {
  %narrow = trunc i64 %x to i33
  %r = call i33 @llvm.bitreverse.i33(i33 %narrow)
  %wide = zext i33 %r to i64
  ret i64 %wide
}

declare i63 @llvm.bitreverse.i63(i63)
define i64 @reverse63(i64 %x) #0 {
  %narrow = trunc i64 %x to i63
  %r = call i63 @llvm.bitreverse.i63(i63 %narrow)
  %wide = zext i63 %r to i64
  ret i64 %wide
}

attributes #0 = { "target-features"="+sse2" }
