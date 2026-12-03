; The SSE4.2 packed string comparisons, as clang's _mm_cmpestr*/_mm_cmpistr*
; call them: PCMPESTRI/M with the lengths in EAX and EDX, PCMPISTRI/M with
; implicit lengths, the index in ECX, the mask in XMM0 and the five flag
; projections as SETcc of the instruction's flags. A load of the second
; string that only the call reads is the memory operand, at any alignment;
; the first string has no memory form. Projections of the same operands and
; immediate share one instruction. AVX functions get the VEX forms.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i32 @estri(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 12)
  ret i32 %r
}

define <16 x i8> @estrm(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb) #0 {
  %r = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 72)
  ret <16 x i8> %r
}

define i32 @estria(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 0)
  ret i32 %r
}

define i32 @estric(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 0)
  ret i32 %r
}

define i32 @estrio(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 0)
  ret i32 %r
}

define i32 @estris(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 0)
  ret i32 %r
}

define i32 @estriz(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 0)
  ret i32 %r
}

define i32 @istri(<16 x i8> %a, <16 x i8> %b) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 12)
  ret i32 %r
}

define <16 x i8> @istrm(<16 x i8> %a, <16 x i8> %b) #0 {
  %r = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 64)
  ret <16 x i8> %r
}

define i32 @istria(<16 x i8> %a, <16 x i8> %b) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 4)
  ret i32 %r
}

define i32 @istric(<16 x i8> %a, <16 x i8> %b) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 4)
  ret i32 %r
}

define i32 @istrio(<16 x i8> %a, <16 x i8> %b) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 4)
  ret i32 %r
}

define i32 @istris(<16 x i8> %a, <16 x i8> %b) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 4)
  ret i32 %r
}

define i32 @istriz(<16 x i8> %a, <16 x i8> %b) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 4)
  ret i32 %r
}

; Immediate boundaries: all bits clear and all bits set.
define i32 @istri_imm0(<16 x i8> %a, <16 x i8> %b) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 0)
  ret i32 %r
}

define i32 @istri_imm255(<16 x i8> %a, <16 x i8> %b) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 -1)
  ret i32 %r
}

; Constant lengths go to EAX and EDX like any other.
define i32 @estri_constant_lengths(<16 x i8> %a, <16 x i8> %b) #0 {
  %r = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 16, <16 x i8> %b, i32 -5, i8 1)
  ret i32 %r
}

; The second string's load is the memory operand, unaligned too.
define i32 @istri_load(<16 x i8> %a, ptr %p) #0 {
  %b = load <16 x i8>, ptr %p, align 1
  %r = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 12)
  ret i32 %r
}

define <16 x i8> @estrm_load(<16 x i8> %a, i32 %la, ptr %p, i32 %lb) #0 {
  %b = load <16 x i8>, ptr %p, align 1
  %r = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 8)
  ret <16 x i8> %r
}

define i32 @estriz_load(<16 x i8> %a, i32 %la, ptr %p, i32 %lb) #0 {
  %b = load <16 x i8>, ptr %p, align 16
  %r = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 0)
  ret i32 %r
}

; The first string has no memory form, and the operands do not commute.
define i32 @istri_first_load(ptr %p, <16 x i8> %b) #0 {
  %a = load <16 x i8>, ptr %p, align 1
  %r = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 12)
  ret i32 %r
}

; A volatile load stays a load of its own.
define i32 @istri_volatile(<16 x i8> %a, ptr %p) #0 {
  %b = load volatile <16 x i8>, ptr %p, align 1
  %r = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 12)
  ret i32 %r
}

; A store between the load and the call: the load folds before it.
define i32 @istri_store_between(<16 x i8> %a, ptr %p) #0 {
  %b = load <16 x i8>, ptr %p, align 1
  store <16 x i8> zeroinitializer, ptr %p, align 1
  %r = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 12)
  ret i32 %r
}

; The index and two flag projections of the same operands and immediate are
; one PCMPISTRI.
define i32 @istri_shared(<16 x i8> %a, <16 x i8> %b) #0 {
  %i = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 12)
  %z = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 12)
  %c = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 12)
  %s1 = add i32 %i, %z
  %s2 = mul i32 %s1, %c
  ret i32 %s2
}

; The mask and a flag projection are one PCMPESTRM.
define <16 x i8> @estrm_shared(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, ptr %flag) #0 {
  %m = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 64)
  %c = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 64)
  store i32 %c, ptr %flag
  ret <16 x i8> %m
}

; An index and a mask need both forms; a different immediate a third.
define i32 @istr_index_and_mask(<16 x i8> %a, <16 x i8> %b, ptr %mask) #0 {
  %i = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 12)
  %m = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 12)
  %j = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 76)
  store <16 x i8> %m, ptr %mask
  %s = add i32 %i, %j
  ret i32 %s
}

; A branch on a flag projection: strchr's loop over 16-byte blocks.
define ptr @find_byte(ptr %s, <16 x i8> %needle) #0 {
entry:
  br label %loop

loop:
  %p = phi ptr [ %s, %entry ], [ %next, %loop ]
  %block = load <16 x i8>, ptr %p, align 1
  %found = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %needle, <16 x i8> %block, i8 0)
  %next = getelementptr i8, ptr %p, i64 16
  %again = icmp eq i32 %found, 0
  br i1 %again, label %loop, label %done

done:
  %index = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %needle, <16 x i8> %block, i8 0)
  %offset = zext i32 %index to i64
  %at = getelementptr i8, ptr %p, i64 %offset
  ret ptr %at
}

define i32 @istri_avx(<16 x i8> %a, <16 x i8> %b) #1 {
  %r = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 12)
  ret i32 %r
}

define <16 x i8> @istrm_avx(<16 x i8> %a, ptr %p) #1 {
  %b = load <16 x i8>, ptr %p, align 1
  %r = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 64)
  ret <16 x i8> %r
}

define i32 @estri_avx(<16 x i8> %a, i32 %la, ptr %p, i32 %lb) #1 {
  %b = load <16 x i8>, ptr %p, align 1
  %r = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 12)
  ret i32 %r
}

define <16 x i8> @estrm_avx(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb) #1 {
  %r = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 72)
  ret <16 x i8> %r
}

declare i32 @llvm.x86.sse42.pcmpestri128(<16 x i8>, i32, <16 x i8>, i32, i8 immarg)
declare <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8>, i32, <16 x i8>, i32, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpestria128(<16 x i8>, i32, <16 x i8>, i32, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpestric128(<16 x i8>, i32, <16 x i8>, i32, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8>, i32, <16 x i8>, i32, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpestris128(<16 x i8>, i32, <16 x i8>, i32, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8>, i32, <16 x i8>, i32, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpistri128(<16 x i8>, <16 x i8>, i8 immarg)
declare <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8>, <16 x i8>, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpistria128(<16 x i8>, <16 x i8>, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpistric128(<16 x i8>, <16 x i8>, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8>, <16 x i8>, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpistris128(<16 x i8>, <16 x i8>, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8>, <16 x i8>, i8 immarg)

attributes #0 = { nounwind "target-features"="+sse4.2" }
attributes #1 = { nounwind "target-features"="+avx,+sse4.2" }
