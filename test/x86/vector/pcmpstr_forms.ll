; The SSE4.2 string comparisons for pcmpstr_check.ll: for each immediate of
; `@forms_immediates`, a function computing all seven results of both
; families, each call on its own, and storing them as the checker's
; reference does: the index, CF, ZF, SF, OF and "above" as i32 at offsets 0
; to 20, then the mask at 24. The 32 immediates take each aggregation and
; polarity with two element types and both output selections; bit 7 is set
; in some. Even-numbered functions load the second string for each call,
; which becomes its memory operand; odd ones load it once, so the calls of a
; family share a register operand and, for equal results, an instruction.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@forms_immediates = constant [32 x i32] [i32 0, i32 81, i32 34, i32 115, i32 5, i32 86, i32 39, i32 116, i32 10, i32 91, i32 40, i32 121, i32 15, i32 92, i32 45, i32 126, i32 66, i32 147, i32 96, i32 177, i32 199, i32 20, i32 229, i32 54, i32 72, i32 153, i32 106, i32 187, i32 205, i32 30, i32 239, i32 60]
@forms_table = constant [32 x ptr] [ptr @forms_0, ptr @forms_1, ptr @forms_2, ptr @forms_3, ptr @forms_4, ptr @forms_5, ptr @forms_6, ptr @forms_7, ptr @forms_8, ptr @forms_9, ptr @forms_10, ptr @forms_11, ptr @forms_12, ptr @forms_13, ptr @forms_14, ptr @forms_15, ptr @forms_16, ptr @forms_17, ptr @forms_18, ptr @forms_19, ptr @forms_20, ptr @forms_21, ptr @forms_22, ptr @forms_23, ptr @forms_24, ptr @forms_25, ptr @forms_26, ptr @forms_27, ptr @forms_28, ptr @forms_29, ptr @forms_30, ptr @forms_31]

; 0x00: memory operands
define void @forms_0(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 0)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 0)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 0)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 0)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 0)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 0)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 0)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 0)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 0)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 0)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 0)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 0)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 0)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 0)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x51
define void @forms_1(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 81)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 81)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 81)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 81)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 81)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 81)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 81)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 81)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 81)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 81)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 81)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 81)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 81)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 81)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x22: memory operands
define void @forms_2(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 34)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 34)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 34)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 34)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 34)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 34)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 34)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 34)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 34)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 34)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 34)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 34)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 34)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 34)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x73
define void @forms_3(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 115)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 115)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 115)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 115)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 115)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 115)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 115)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 115)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 115)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 115)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 115)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 115)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 115)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 115)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x05: memory operands
define void @forms_4(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 5)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 5)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 5)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 5)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 5)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 5)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 5)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 5)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 5)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 5)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 5)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 5)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 5)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 5)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x56
define void @forms_5(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 86)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 86)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 86)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 86)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 86)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 86)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 86)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 86)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 86)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 86)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 86)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 86)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 86)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 86)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x27: memory operands
define void @forms_6(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 39)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 39)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 39)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 39)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 39)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 39)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 39)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 39)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 39)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 39)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 39)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 39)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 39)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 39)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x74
define void @forms_7(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 116)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 116)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 116)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 116)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 116)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 116)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 116)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 116)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 116)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 116)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 116)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 116)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 116)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 116)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x0a: memory operands
define void @forms_8(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 10)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 10)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 10)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 10)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 10)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 10)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 10)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 10)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 10)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 10)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 10)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 10)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 10)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 10)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x5b
define void @forms_9(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 91)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 91)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 91)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 91)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 91)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 91)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 91)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 91)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 91)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 91)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 91)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 91)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 91)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 91)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x28: memory operands
define void @forms_10(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 40)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 40)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 40)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 40)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 40)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 40)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 40)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 40)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 40)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 40)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 40)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 40)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 40)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 40)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x79
define void @forms_11(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 121)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 121)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 121)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 121)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 121)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 121)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 121)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 121)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 121)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 121)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 121)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 121)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 121)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 121)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x0f: memory operands
define void @forms_12(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 15)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 15)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 15)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 15)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 15)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 15)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 15)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 15)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 15)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 15)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 15)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 15)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 15)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 15)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x5c
define void @forms_13(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 92)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 92)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 92)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 92)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 92)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 92)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 92)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 92)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 92)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 92)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 92)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 92)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 92)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 92)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x2d: memory operands
define void @forms_14(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 45)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 45)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 45)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 45)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 45)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 45)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 45)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 45)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 45)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 45)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 45)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 45)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 45)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 45)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x7e
define void @forms_15(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 126)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 126)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 126)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 126)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 126)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 126)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 126)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 126)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 126)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 126)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 126)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 126)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 126)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 126)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x42: memory operands
define void @forms_16(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 66)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 66)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 66)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 66)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 66)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 66)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 66)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 66)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 66)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 66)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 66)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 66)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 66)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 66)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x93
define void @forms_17(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -109)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -109)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -109)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -109)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -109)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -109)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -109)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 -109)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 -109)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 -109)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 -109)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 -109)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 -109)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 -109)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x60: memory operands
define void @forms_18(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 96)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 96)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 96)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 96)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 96)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 96)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 96)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 96)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 96)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 96)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 96)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 96)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 96)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 96)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0xb1
define void @forms_19(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -79)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -79)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -79)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -79)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -79)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -79)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -79)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 -79)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 -79)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 -79)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 -79)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 -79)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 -79)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 -79)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0xc7: memory operands
define void @forms_20(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 -57)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 -57)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 -57)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 -57)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 -57)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 -57)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 -57)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 -57)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 -57)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 -57)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 -57)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 -57)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 -57)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 -57)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x14
define void @forms_21(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 20)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 20)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 20)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 20)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 20)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 20)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 20)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 20)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 20)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 20)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 20)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 20)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 20)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 20)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0xe5: memory operands
define void @forms_22(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 -27)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 -27)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 -27)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 -27)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 -27)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 -27)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 -27)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 -27)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 -27)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 -27)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 -27)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 -27)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 -27)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 -27)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x36
define void @forms_23(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 54)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 54)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 54)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 54)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 54)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 54)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 54)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 54)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 54)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 54)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 54)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 54)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 54)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 54)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x48: memory operands
define void @forms_24(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 72)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 72)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 72)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 72)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 72)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 72)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 72)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 72)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 72)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 72)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 72)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 72)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 72)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 72)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x99
define void @forms_25(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -103)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -103)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -103)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -103)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -103)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -103)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -103)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 -103)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 -103)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 -103)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 -103)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 -103)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 -103)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 -103)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x6a: memory operands
define void @forms_26(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 106)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 106)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 106)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 106)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 106)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 106)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 106)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 106)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 106)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 106)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 106)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 106)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 106)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 106)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0xbb
define void @forms_27(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -69)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -69)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -69)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -69)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -69)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -69)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 -69)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 -69)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 -69)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 -69)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 -69)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 -69)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 -69)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 -69)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0xcd: memory operands
define void @forms_28(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 -51)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 -51)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 -51)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 -51)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 -51)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 -51)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 -51)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 -51)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 -51)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 -51)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 -51)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 -51)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 -51)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 -51)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x1e
define void @forms_29(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 30)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 30)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 30)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 30)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 30)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 30)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 30)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 30)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 30)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 30)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 30)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 30)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 30)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 30)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0xef: memory operands
define void @forms_30(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %bei = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %bei, i32 %lb, i8 -17)
  store i32 %ei, ptr %oe
  %bec = load <16 x i8>, ptr %pb, align 1
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %bec, i32 %lb, i8 -17)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %bez = load <16 x i8>, ptr %pb, align 1
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %bez, i32 %lb, i8 -17)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %bes = load <16 x i8>, ptr %pb, align 1
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %bes, i32 %lb, i8 -17)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %beo = load <16 x i8>, ptr %pb, align 1
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %beo, i32 %lb, i8 -17)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %bea = load <16 x i8>, ptr %pb, align 1
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %bea, i32 %lb, i8 -17)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %bem = load <16 x i8>, ptr %pb, align 1
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %bem, i32 %lb, i8 -17)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %bii = load <16 x i8>, ptr %pb, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %bii, i8 -17)
  store i32 %ii, ptr %oi
  %bic = load <16 x i8>, ptr %pb, align 1
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %bic, i8 -17)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %biz = load <16 x i8>, ptr %pb, align 1
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %biz, i8 -17)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %bis = load <16 x i8>, ptr %pb, align 1
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %bis, i8 -17)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %bio = load <16 x i8>, ptr %pb, align 1
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %bio, i8 -17)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %bia = load <16 x i8>, ptr %pb, align 1
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %bia, i8 -17)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %bim = load <16 x i8>, ptr %pb, align 1
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %bim, i8 -17)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

; 0x3c
define void @forms_31(ptr %pa, i32 %la, ptr %pb, i32 %lb, ptr %oe, ptr %oi) #0 {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %ei = call i32 @llvm.x86.sse42.pcmpestri128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 60)
  store i32 %ei, ptr %oe
  %ec = call i32 @llvm.x86.sse42.pcmpestric128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 60)
  %ec.p = getelementptr i8, ptr %oe, i64 4
  store i32 %ec, ptr %ec.p
  %ez = call i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 60)
  %ez.p = getelementptr i8, ptr %oe, i64 8
  store i32 %ez, ptr %ez.p
  %es = call i32 @llvm.x86.sse42.pcmpestris128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 60)
  %es.p = getelementptr i8, ptr %oe, i64 12
  store i32 %es, ptr %es.p
  %eo = call i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 60)
  %eo.p = getelementptr i8, ptr %oe, i64 16
  store i32 %eo, ptr %eo.p
  %ea = call i32 @llvm.x86.sse42.pcmpestria128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 60)
  %ea.p = getelementptr i8, ptr %oe, i64 20
  store i32 %ea, ptr %ea.p
  %em = call <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8> %a, i32 %la, <16 x i8> %b, i32 %lb, i8 60)
  %em.p = getelementptr i8, ptr %oe, i64 24
  store <16 x i8> %em, ptr %em.p, align 1
  %ii = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %a, <16 x i8> %b, i8 60)
  store i32 %ii, ptr %oi
  %ic = call i32 @llvm.x86.sse42.pcmpistric128(<16 x i8> %a, <16 x i8> %b, i8 60)
  %ic.p = getelementptr i8, ptr %oi, i64 4
  store i32 %ic, ptr %ic.p
  %iz = call i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8> %a, <16 x i8> %b, i8 60)
  %iz.p = getelementptr i8, ptr %oi, i64 8
  store i32 %iz, ptr %iz.p
  %is = call i32 @llvm.x86.sse42.pcmpistris128(<16 x i8> %a, <16 x i8> %b, i8 60)
  %is.p = getelementptr i8, ptr %oi, i64 12
  store i32 %is, ptr %is.p
  %io = call i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8> %a, <16 x i8> %b, i8 60)
  %io.p = getelementptr i8, ptr %oi, i64 16
  store i32 %io, ptr %io.p
  %ia = call i32 @llvm.x86.sse42.pcmpistria128(<16 x i8> %a, <16 x i8> %b, i8 60)
  %ia.p = getelementptr i8, ptr %oi, i64 20
  store i32 %ia, ptr %ia.p
  %im = call <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8> %a, <16 x i8> %b, i8 60)
  %im.p = getelementptr i8, ptr %oi, i64 24
  store <16 x i8> %im, ptr %im.p, align 1
  ret void
}

declare i32 @llvm.x86.sse42.pcmpestri128(<16 x i8>, i32, <16 x i8>, i32, i8 immarg)
declare <16 x i8> @llvm.x86.sse42.pcmpestrm128(<16 x i8>, i32, <16 x i8>, i32, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpestric128(<16 x i8>, i32, <16 x i8>, i32, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpestriz128(<16 x i8>, i32, <16 x i8>, i32, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpestris128(<16 x i8>, i32, <16 x i8>, i32, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpestrio128(<16 x i8>, i32, <16 x i8>, i32, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpestria128(<16 x i8>, i32, <16 x i8>, i32, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpistri128(<16 x i8>, <16 x i8>, i8 immarg)
declare <16 x i8> @llvm.x86.sse42.pcmpistrm128(<16 x i8>, <16 x i8>, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpistric128(<16 x i8>, <16 x i8>, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpistriz128(<16 x i8>, <16 x i8>, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpistris128(<16 x i8>, <16 x i8>, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpistrio128(<16 x i8>, <16 x i8>, i8 immarg)
declare i32 @llvm.x86.sse42.pcmpistria128(<16 x i8>, <16 x i8>, i8 immarg)

attributes #0 = { nounwind "target-features"="+sse4.2" }
