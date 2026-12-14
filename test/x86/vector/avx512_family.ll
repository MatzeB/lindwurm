target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @t_pmov_qb_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmov.qb.128(<2 x i64> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmov.qb.128(<2 x i64> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmov.qb.128(<2 x i64> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.qb.mem.128(ptr %out3, <2 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.qb.mem.128(ptr %out4, <2 x i64> %x, i8 -1)
  ret void
}

define void @t_pmov_qb_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmov.qb.256(<4 x i64> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmov.qb.256(<4 x i64> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmov.qb.256(<4 x i64> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.qb.mem.256(ptr %out3, <4 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.qb.mem.256(ptr %out4, <4 x i64> %x, i8 -1)
  ret void
}

define void @t_pmov_qb_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmov.qb.512(<8 x i64> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmov.qb.512(<8 x i64> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmov.qb.512(<8 x i64> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.qb.mem.512(ptr %out3, <8 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.qb.mem.512(ptr %out4, <8 x i64> %x, i8 -1)
  ret void
}

define void @t_pmov_qw_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmov.qw.128(<2 x i64> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmov.qw.128(<2 x i64> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmov.qw.128(<2 x i64> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.qw.mem.128(ptr %out3, <2 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.qw.mem.128(ptr %out4, <2 x i64> %x, i8 -1)
  ret void
}

define void @t_pmov_qw_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmov.qw.256(<4 x i64> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmov.qw.256(<4 x i64> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmov.qw.256(<4 x i64> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.qw.mem.256(ptr %out3, <4 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.qw.mem.256(ptr %out4, <4 x i64> %x, i8 -1)
  ret void
}

define void @t_pmov_qw_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmov.qw.512(<8 x i64> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmov.qw.512(<8 x i64> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmov.qw.512(<8 x i64> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.qw.mem.512(ptr %out3, <8 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.qw.mem.512(ptr %out4, <8 x i64> %x, i8 -1)
  ret void
}

define void @t_pmov_qd_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <4 x i32> @llvm.x86.avx512.mask.pmov.qd.128(<2 x i64> %x, <4 x i32> poison, i8 -1)
  %b = call <4 x i32> @llvm.x86.avx512.mask.pmov.qd.128(<2 x i64> %x, <4 x i32> zeroinitializer, i8 %m)
  %c = call <4 x i32> @llvm.x86.avx512.mask.pmov.qd.128(<2 x i64> %x, <4 x i32> %y, i8 %m)
  store <4 x i32> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x i32> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <4 x i32> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.qd.mem.128(ptr %out3, <2 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.qd.mem.128(ptr %out4, <2 x i64> %x, i8 -1)
  ret void
}

define void @t_pmov_qd_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <4 x i32> @llvm.x86.avx512.mask.pmov.qd.256(<4 x i64> %x, <4 x i32> poison, i8 -1)
  %b = call <4 x i32> @llvm.x86.avx512.mask.pmov.qd.256(<4 x i64> %x, <4 x i32> zeroinitializer, i8 %m)
  %c = call <4 x i32> @llvm.x86.avx512.mask.pmov.qd.256(<4 x i64> %x, <4 x i32> %y, i8 %m)
  store <4 x i32> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x i32> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <4 x i32> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.qd.mem.256(ptr %out3, <4 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.qd.mem.256(ptr %out4, <4 x i64> %x, i8 -1)
  ret void
}

define void @t_pmov_qd_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i32>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i32> @llvm.x86.avx512.mask.pmov.qd.512(<8 x i64> %x, <8 x i32> poison, i8 -1)
  %b = call <8 x i32> @llvm.x86.avx512.mask.pmov.qd.512(<8 x i64> %x, <8 x i32> zeroinitializer, i8 %m)
  %c = call <8 x i32> @llvm.x86.avx512.mask.pmov.qd.512(<8 x i64> %x, <8 x i32> %y, i8 %m)
  store <8 x i32> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i32> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i32> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.qd.mem.512(ptr %out3, <8 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.qd.mem.512(ptr %out4, <8 x i64> %x, i8 -1)
  ret void
}

define void @t_pmov_db_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmov.db.128(<4 x i32> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmov.db.128(<4 x i32> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmov.db.128(<4 x i32> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.db.mem.128(ptr %out3, <4 x i32> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.db.mem.128(ptr %out4, <4 x i32> %x, i8 -1)
  ret void
}

define void @t_pmov_db_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmov.db.256(<8 x i32> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmov.db.256(<8 x i32> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmov.db.256(<8 x i32> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.db.mem.256(ptr %out3, <8 x i32> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.db.mem.256(ptr %out4, <8 x i32> %x, i8 -1)
  ret void
}

define void @t_pmov_db_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i16, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmov.db.512(<16 x i32> %x, <16 x i8> poison, i16 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmov.db.512(<16 x i32> %x, <16 x i8> zeroinitializer, i16 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmov.db.512(<16 x i32> %x, <16 x i8> %y, i16 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.db.mem.512(ptr %out3, <16 x i32> %x, i16 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.db.mem.512(ptr %out4, <16 x i32> %x, i16 -1)
  ret void
}

define void @t_pmov_dw_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmov.dw.128(<4 x i32> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmov.dw.128(<4 x i32> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmov.dw.128(<4 x i32> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.dw.mem.128(ptr %out3, <4 x i32> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.dw.mem.128(ptr %out4, <4 x i32> %x, i8 -1)
  ret void
}

define void @t_pmov_dw_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmov.dw.256(<8 x i32> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmov.dw.256(<8 x i32> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmov.dw.256(<8 x i32> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.dw.mem.256(ptr %out3, <8 x i32> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.dw.mem.256(ptr %out4, <8 x i32> %x, i8 -1)
  ret void
}

define void @t_pmov_dw_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i16, ptr %m.p, align 1
  %a = call <16 x i16> @llvm.x86.avx512.mask.pmov.dw.512(<16 x i32> %x, <16 x i16> poison, i16 -1)
  %b = call <16 x i16> @llvm.x86.avx512.mask.pmov.dw.512(<16 x i32> %x, <16 x i16> zeroinitializer, i16 %m)
  %c = call <16 x i16> @llvm.x86.avx512.mask.pmov.dw.512(<16 x i32> %x, <16 x i16> %y, i16 %m)
  store <16 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.dw.mem.512(ptr %out3, <16 x i32> %x, i16 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.dw.mem.512(ptr %out4, <16 x i32> %x, i16 -1)
  ret void
}

define void @t_pmov_wb_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmov.wb.128(<8 x i16> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmov.wb.128(<8 x i16> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmov.wb.128(<8 x i16> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.wb.mem.128(ptr %out3, <8 x i16> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.wb.mem.128(ptr %out4, <8 x i16> %x, i8 -1)
  ret void
}

define void @t_pmov_wb_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i16, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmov.wb.256(<16 x i16> %x, <16 x i8> poison, i16 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmov.wb.256(<16 x i16> %x, <16 x i8> zeroinitializer, i16 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmov.wb.256(<16 x i16> %x, <16 x i8> %y, i16 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.wb.mem.256(ptr %out3, <16 x i16> %x, i16 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.wb.mem.256(ptr %out4, <16 x i16> %x, i16 -1)
  ret void
}

define void @t_pmov_wb_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i32, ptr %m.p, align 1
  %a = call <32 x i8> @llvm.x86.avx512.mask.pmov.wb.512(<32 x i16> %x, <32 x i8> poison, i32 -1)
  %b = call <32 x i8> @llvm.x86.avx512.mask.pmov.wb.512(<32 x i16> %x, <32 x i8> zeroinitializer, i32 %m)
  %c = call <32 x i8> @llvm.x86.avx512.mask.pmov.wb.512(<32 x i16> %x, <32 x i8> %y, i32 %m)
  store <32 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <32 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <32 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmov.wb.mem.512(ptr %out3, <32 x i16> %x, i32 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmov.wb.mem.512(ptr %out4, <32 x i16> %x, i32 -1)
  ret void
}

define void @t_pmovs_qb_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovs.qb.128(<2 x i64> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovs.qb.128(<2 x i64> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovs.qb.128(<2 x i64> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.qb.mem.128(ptr %out3, <2 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.qb.mem.128(ptr %out4, <2 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovs_qb_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovs.qb.256(<4 x i64> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovs.qb.256(<4 x i64> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovs.qb.256(<4 x i64> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.qb.mem.256(ptr %out3, <4 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.qb.mem.256(ptr %out4, <4 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovs_qb_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovs.qb.512(<8 x i64> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovs.qb.512(<8 x i64> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovs.qb.512(<8 x i64> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.qb.mem.512(ptr %out3, <8 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.qb.mem.512(ptr %out4, <8 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovs_qw_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmovs.qw.128(<2 x i64> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmovs.qw.128(<2 x i64> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmovs.qw.128(<2 x i64> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.qw.mem.128(ptr %out3, <2 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.qw.mem.128(ptr %out4, <2 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovs_qw_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmovs.qw.256(<4 x i64> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmovs.qw.256(<4 x i64> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmovs.qw.256(<4 x i64> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.qw.mem.256(ptr %out3, <4 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.qw.mem.256(ptr %out4, <4 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovs_qw_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmovs.qw.512(<8 x i64> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmovs.qw.512(<8 x i64> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmovs.qw.512(<8 x i64> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.qw.mem.512(ptr %out3, <8 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.qw.mem.512(ptr %out4, <8 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovs_qd_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <4 x i32> @llvm.x86.avx512.mask.pmovs.qd.128(<2 x i64> %x, <4 x i32> poison, i8 -1)
  %b = call <4 x i32> @llvm.x86.avx512.mask.pmovs.qd.128(<2 x i64> %x, <4 x i32> zeroinitializer, i8 %m)
  %c = call <4 x i32> @llvm.x86.avx512.mask.pmovs.qd.128(<2 x i64> %x, <4 x i32> %y, i8 %m)
  store <4 x i32> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x i32> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <4 x i32> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.qd.mem.128(ptr %out3, <2 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.qd.mem.128(ptr %out4, <2 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovs_qd_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <4 x i32> @llvm.x86.avx512.mask.pmovs.qd.256(<4 x i64> %x, <4 x i32> poison, i8 -1)
  %b = call <4 x i32> @llvm.x86.avx512.mask.pmovs.qd.256(<4 x i64> %x, <4 x i32> zeroinitializer, i8 %m)
  %c = call <4 x i32> @llvm.x86.avx512.mask.pmovs.qd.256(<4 x i64> %x, <4 x i32> %y, i8 %m)
  store <4 x i32> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x i32> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <4 x i32> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.qd.mem.256(ptr %out3, <4 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.qd.mem.256(ptr %out4, <4 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovs_qd_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i32>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i32> @llvm.x86.avx512.mask.pmovs.qd.512(<8 x i64> %x, <8 x i32> poison, i8 -1)
  %b = call <8 x i32> @llvm.x86.avx512.mask.pmovs.qd.512(<8 x i64> %x, <8 x i32> zeroinitializer, i8 %m)
  %c = call <8 x i32> @llvm.x86.avx512.mask.pmovs.qd.512(<8 x i64> %x, <8 x i32> %y, i8 %m)
  store <8 x i32> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i32> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i32> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.qd.mem.512(ptr %out3, <8 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.qd.mem.512(ptr %out4, <8 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovs_db_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovs.db.128(<4 x i32> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovs.db.128(<4 x i32> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovs.db.128(<4 x i32> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.db.mem.128(ptr %out3, <4 x i32> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.db.mem.128(ptr %out4, <4 x i32> %x, i8 -1)
  ret void
}

define void @t_pmovs_db_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovs.db.256(<8 x i32> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovs.db.256(<8 x i32> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovs.db.256(<8 x i32> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.db.mem.256(ptr %out3, <8 x i32> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.db.mem.256(ptr %out4, <8 x i32> %x, i8 -1)
  ret void
}

define void @t_pmovs_db_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i16, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovs.db.512(<16 x i32> %x, <16 x i8> poison, i16 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovs.db.512(<16 x i32> %x, <16 x i8> zeroinitializer, i16 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovs.db.512(<16 x i32> %x, <16 x i8> %y, i16 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.db.mem.512(ptr %out3, <16 x i32> %x, i16 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.db.mem.512(ptr %out4, <16 x i32> %x, i16 -1)
  ret void
}

define void @t_pmovs_dw_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmovs.dw.128(<4 x i32> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmovs.dw.128(<4 x i32> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmovs.dw.128(<4 x i32> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.dw.mem.128(ptr %out3, <4 x i32> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.dw.mem.128(ptr %out4, <4 x i32> %x, i8 -1)
  ret void
}

define void @t_pmovs_dw_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmovs.dw.256(<8 x i32> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmovs.dw.256(<8 x i32> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmovs.dw.256(<8 x i32> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.dw.mem.256(ptr %out3, <8 x i32> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.dw.mem.256(ptr %out4, <8 x i32> %x, i8 -1)
  ret void
}

define void @t_pmovs_dw_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i16, ptr %m.p, align 1
  %a = call <16 x i16> @llvm.x86.avx512.mask.pmovs.dw.512(<16 x i32> %x, <16 x i16> poison, i16 -1)
  %b = call <16 x i16> @llvm.x86.avx512.mask.pmovs.dw.512(<16 x i32> %x, <16 x i16> zeroinitializer, i16 %m)
  %c = call <16 x i16> @llvm.x86.avx512.mask.pmovs.dw.512(<16 x i32> %x, <16 x i16> %y, i16 %m)
  store <16 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.dw.mem.512(ptr %out3, <16 x i32> %x, i16 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.dw.mem.512(ptr %out4, <16 x i32> %x, i16 -1)
  ret void
}

define void @t_pmovs_wb_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovs.wb.128(<8 x i16> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovs.wb.128(<8 x i16> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovs.wb.128(<8 x i16> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.wb.mem.128(ptr %out3, <8 x i16> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.wb.mem.128(ptr %out4, <8 x i16> %x, i8 -1)
  ret void
}

define void @t_pmovs_wb_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i16, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovs.wb.256(<16 x i16> %x, <16 x i8> poison, i16 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovs.wb.256(<16 x i16> %x, <16 x i8> zeroinitializer, i16 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovs.wb.256(<16 x i16> %x, <16 x i8> %y, i16 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.wb.mem.256(ptr %out3, <16 x i16> %x, i16 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.wb.mem.256(ptr %out4, <16 x i16> %x, i16 -1)
  ret void
}

define void @t_pmovs_wb_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i32, ptr %m.p, align 1
  %a = call <32 x i8> @llvm.x86.avx512.mask.pmovs.wb.512(<32 x i16> %x, <32 x i8> poison, i32 -1)
  %b = call <32 x i8> @llvm.x86.avx512.mask.pmovs.wb.512(<32 x i16> %x, <32 x i8> zeroinitializer, i32 %m)
  %c = call <32 x i8> @llvm.x86.avx512.mask.pmovs.wb.512(<32 x i16> %x, <32 x i8> %y, i32 %m)
  store <32 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <32 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <32 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovs.wb.mem.512(ptr %out3, <32 x i16> %x, i32 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovs.wb.mem.512(ptr %out4, <32 x i16> %x, i32 -1)
  ret void
}

define void @t_pmovus_qb_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovus.qb.128(<2 x i64> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovus.qb.128(<2 x i64> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovus.qb.128(<2 x i64> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.qb.mem.128(ptr %out3, <2 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.qb.mem.128(ptr %out4, <2 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovus_qb_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovus.qb.256(<4 x i64> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovus.qb.256(<4 x i64> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovus.qb.256(<4 x i64> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.qb.mem.256(ptr %out3, <4 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.qb.mem.256(ptr %out4, <4 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovus_qb_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovus.qb.512(<8 x i64> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovus.qb.512(<8 x i64> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovus.qb.512(<8 x i64> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.qb.mem.512(ptr %out3, <8 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.qb.mem.512(ptr %out4, <8 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovus_qw_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmovus.qw.128(<2 x i64> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmovus.qw.128(<2 x i64> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmovus.qw.128(<2 x i64> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.qw.mem.128(ptr %out3, <2 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.qw.mem.128(ptr %out4, <2 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovus_qw_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmovus.qw.256(<4 x i64> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmovus.qw.256(<4 x i64> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmovus.qw.256(<4 x i64> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.qw.mem.256(ptr %out3, <4 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.qw.mem.256(ptr %out4, <4 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovus_qw_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmovus.qw.512(<8 x i64> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmovus.qw.512(<8 x i64> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmovus.qw.512(<8 x i64> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.qw.mem.512(ptr %out3, <8 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.qw.mem.512(ptr %out4, <8 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovus_qd_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <4 x i32> @llvm.x86.avx512.mask.pmovus.qd.128(<2 x i64> %x, <4 x i32> poison, i8 -1)
  %b = call <4 x i32> @llvm.x86.avx512.mask.pmovus.qd.128(<2 x i64> %x, <4 x i32> zeroinitializer, i8 %m)
  %c = call <4 x i32> @llvm.x86.avx512.mask.pmovus.qd.128(<2 x i64> %x, <4 x i32> %y, i8 %m)
  store <4 x i32> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x i32> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <4 x i32> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.qd.mem.128(ptr %out3, <2 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.qd.mem.128(ptr %out4, <2 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovus_qd_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <4 x i32> @llvm.x86.avx512.mask.pmovus.qd.256(<4 x i64> %x, <4 x i32> poison, i8 -1)
  %b = call <4 x i32> @llvm.x86.avx512.mask.pmovus.qd.256(<4 x i64> %x, <4 x i32> zeroinitializer, i8 %m)
  %c = call <4 x i32> @llvm.x86.avx512.mask.pmovus.qd.256(<4 x i64> %x, <4 x i32> %y, i8 %m)
  store <4 x i32> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x i32> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <4 x i32> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.qd.mem.256(ptr %out3, <4 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.qd.mem.256(ptr %out4, <4 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovus_qd_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i32>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i32> @llvm.x86.avx512.mask.pmovus.qd.512(<8 x i64> %x, <8 x i32> poison, i8 -1)
  %b = call <8 x i32> @llvm.x86.avx512.mask.pmovus.qd.512(<8 x i64> %x, <8 x i32> zeroinitializer, i8 %m)
  %c = call <8 x i32> @llvm.x86.avx512.mask.pmovus.qd.512(<8 x i64> %x, <8 x i32> %y, i8 %m)
  store <8 x i32> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i32> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i32> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.qd.mem.512(ptr %out3, <8 x i64> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.qd.mem.512(ptr %out4, <8 x i64> %x, i8 -1)
  ret void
}

define void @t_pmovus_db_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovus.db.128(<4 x i32> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovus.db.128(<4 x i32> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovus.db.128(<4 x i32> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.db.mem.128(ptr %out3, <4 x i32> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.db.mem.128(ptr %out4, <4 x i32> %x, i8 -1)
  ret void
}

define void @t_pmovus_db_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovus.db.256(<8 x i32> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovus.db.256(<8 x i32> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovus.db.256(<8 x i32> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.db.mem.256(ptr %out3, <8 x i32> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.db.mem.256(ptr %out4, <8 x i32> %x, i8 -1)
  ret void
}

define void @t_pmovus_db_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i16, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovus.db.512(<16 x i32> %x, <16 x i8> poison, i16 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovus.db.512(<16 x i32> %x, <16 x i8> zeroinitializer, i16 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovus.db.512(<16 x i32> %x, <16 x i8> %y, i16 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.db.mem.512(ptr %out3, <16 x i32> %x, i16 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.db.mem.512(ptr %out4, <16 x i32> %x, i16 -1)
  ret void
}

define void @t_pmovus_dw_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmovus.dw.128(<4 x i32> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmovus.dw.128(<4 x i32> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmovus.dw.128(<4 x i32> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.dw.mem.128(ptr %out3, <4 x i32> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.dw.mem.128(ptr %out4, <4 x i32> %x, i8 -1)
  ret void
}

define void @t_pmovus_dw_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <8 x i16> @llvm.x86.avx512.mask.pmovus.dw.256(<8 x i32> %x, <8 x i16> poison, i8 -1)
  %b = call <8 x i16> @llvm.x86.avx512.mask.pmovus.dw.256(<8 x i32> %x, <8 x i16> zeroinitializer, i8 %m)
  %c = call <8 x i16> @llvm.x86.avx512.mask.pmovus.dw.256(<8 x i32> %x, <8 x i16> %y, i8 %m)
  store <8 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.dw.mem.256(ptr %out3, <8 x i32> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.dw.mem.256(ptr %out4, <8 x i32> %x, i8 -1)
  ret void
}

define void @t_pmovus_dw_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i16>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i16, ptr %m.p, align 1
  %a = call <16 x i16> @llvm.x86.avx512.mask.pmovus.dw.512(<16 x i32> %x, <16 x i16> poison, i16 -1)
  %b = call <16 x i16> @llvm.x86.avx512.mask.pmovus.dw.512(<16 x i32> %x, <16 x i16> zeroinitializer, i16 %m)
  %c = call <16 x i16> @llvm.x86.avx512.mask.pmovus.dw.512(<16 x i32> %x, <16 x i16> %y, i16 %m)
  store <16 x i16> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i16> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i16> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.dw.mem.512(ptr %out3, <16 x i32> %x, i16 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.dw.mem.512(ptr %out4, <16 x i32> %x, i16 -1)
  ret void
}

define void @t_pmovus_wb_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i8, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovus.wb.128(<8 x i16> %x, <16 x i8> poison, i8 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovus.wb.128(<8 x i16> %x, <16 x i8> zeroinitializer, i8 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovus.wb.128(<8 x i16> %x, <16 x i8> %y, i8 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.wb.mem.128(ptr %out3, <8 x i16> %x, i8 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.wb.mem.128(ptr %out4, <8 x i16> %x, i8 -1)
  ret void
}

define void @t_pmovus_wb_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i16, ptr %m.p, align 1
  %a = call <16 x i8> @llvm.x86.avx512.mask.pmovus.wb.256(<16 x i16> %x, <16 x i8> poison, i16 -1)
  %b = call <16 x i8> @llvm.x86.avx512.mask.pmovus.wb.256(<16 x i16> %x, <16 x i8> zeroinitializer, i16 %m)
  %c = call <16 x i8> @llvm.x86.avx512.mask.pmovus.wb.256(<16 x i16> %x, <16 x i8> %y, i16 %m)
  store <16 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <16 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <16 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.wb.mem.256(ptr %out3, <16 x i16> %x, i16 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.wb.mem.256(ptr %out4, <16 x i16> %x, i16 -1)
  ret void
}

define void @t_pmovus_wb_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i8>, ptr %y.p, align 1
  %m.p = getelementptr i8, ptr %in, i64 128
  %m = load i32, ptr %m.p, align 1
  %a = call <32 x i8> @llvm.x86.avx512.mask.pmovus.wb.512(<32 x i16> %x, <32 x i8> poison, i32 -1)
  %b = call <32 x i8> @llvm.x86.avx512.mask.pmovus.wb.512(<32 x i16> %x, <32 x i8> zeroinitializer, i32 %m)
  %c = call <32 x i8> @llvm.x86.avx512.mask.pmovus.wb.512(<32 x i16> %x, <32 x i8> %y, i32 %m)
  store <32 x i8> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <32 x i8> %b, ptr %out1, align 1
  %out2 = getelementptr i8, ptr %out, i64 128
  store <32 x i8> %c, ptr %out2, align 1
  %out3 = getelementptr i8, ptr %out, i64 192
  call void @llvm.x86.avx512.mask.pmovus.wb.mem.512(ptr %out3, <32 x i16> %x, i32 %m)
  %out4 = getelementptr i8, ptr %out, i64 256
  call void @llvm.x86.avx512.mask.pmovus.wb.mem.512(ptr %out4, <32 x i16> %x, i32 -1)
  ret void
}

define void @t_scatter_dps(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <16 x i32>, ptr %j.p, align 1
  %i = and <16 x i32> %j, splat (i32 63)
  %k = sub <16 x i32> %i, splat (i32 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <16 x float>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load i16, ptr %mi.p, align 1
  %m = bitcast i16 %mi to <16 x i1>
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatter.dps.512(ptr %base, <16 x i1> %m, <16 x i32> %k, <16 x float> %x, i32 1)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatter.dps.512(ptr %whole, <16 x i1> splat (i1 true), <16 x i32> %k, <16 x float> %x, i32 1)
  ret void
}

define void @t_scatter_dpi(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <16 x i32>, ptr %j.p, align 1
  %i = and <16 x i32> %j, splat (i32 63)
  %k = sub <16 x i32> %i, splat (i32 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <16 x i32>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load i16, ptr %mi.p, align 1
  %m = bitcast i16 %mi to <16 x i1>
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatter.dpi.512(ptr %base, <16 x i1> %m, <16 x i32> %k, <16 x i32> %x, i32 2)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatter.dpi.512(ptr %whole, <16 x i1> splat (i1 true), <16 x i32> %k, <16 x i32> %x, i32 2)
  ret void
}

define void @t_scatter_dpd(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <8 x i32>, ptr %j.p, align 1
  %i = and <8 x i32> %j, splat (i32 63)
  %k = sub <8 x i32> %i, splat (i32 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <8 x double>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load i8, ptr %mi.p, align 1
  %m = bitcast i8 %mi to <8 x i1>
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatter.dpd.512(ptr %base, <8 x i1> %m, <8 x i32> %k, <8 x double> %x, i32 4)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatter.dpd.512(ptr %whole, <8 x i1> splat (i1 true), <8 x i32> %k, <8 x double> %x, i32 4)
  ret void
}

define void @t_scatter_dpq(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <8 x i32>, ptr %j.p, align 1
  %i = and <8 x i32> %j, splat (i32 63)
  %k = sub <8 x i32> %i, splat (i32 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <8 x i64>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load i8, ptr %mi.p, align 1
  %m = bitcast i8 %mi to <8 x i1>
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatter.dpq.512(ptr %base, <8 x i1> %m, <8 x i32> %k, <8 x i64> %x, i32 8)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatter.dpq.512(ptr %whole, <8 x i1> splat (i1 true), <8 x i32> %k, <8 x i64> %x, i32 8)
  ret void
}

define void @t_scatter_qps(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <8 x i64>, ptr %j.p, align 1
  %i = and <8 x i64> %j, splat (i64 63)
  %k = sub <8 x i64> %i, splat (i64 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <8 x float>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load i8, ptr %mi.p, align 1
  %m = bitcast i8 %mi to <8 x i1>
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatter.qps.512(ptr %base, <8 x i1> %m, <8 x i64> %k, <8 x float> %x, i32 1)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatter.qps.512(ptr %whole, <8 x i1> splat (i1 true), <8 x i64> %k, <8 x float> %x, i32 1)
  ret void
}

define void @t_scatter_qpi(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <8 x i64>, ptr %j.p, align 1
  %i = and <8 x i64> %j, splat (i64 63)
  %k = sub <8 x i64> %i, splat (i64 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <8 x i32>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load i8, ptr %mi.p, align 1
  %m = bitcast i8 %mi to <8 x i1>
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatter.qpi.512(ptr %base, <8 x i1> %m, <8 x i64> %k, <8 x i32> %x, i32 2)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatter.qpi.512(ptr %whole, <8 x i1> splat (i1 true), <8 x i64> %k, <8 x i32> %x, i32 2)
  ret void
}

define void @t_scatter_qpd(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <8 x i64>, ptr %j.p, align 1
  %i = and <8 x i64> %j, splat (i64 63)
  %k = sub <8 x i64> %i, splat (i64 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <8 x double>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load i8, ptr %mi.p, align 1
  %m = bitcast i8 %mi to <8 x i1>
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatter.qpd.512(ptr %base, <8 x i1> %m, <8 x i64> %k, <8 x double> %x, i32 4)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatter.qpd.512(ptr %whole, <8 x i1> splat (i1 true), <8 x i64> %k, <8 x double> %x, i32 4)
  ret void
}

define void @t_scatter_qpq(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <8 x i64>, ptr %j.p, align 1
  %i = and <8 x i64> %j, splat (i64 63)
  %k = sub <8 x i64> %i, splat (i64 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <8 x i64>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load i8, ptr %mi.p, align 1
  %m = bitcast i8 %mi to <8 x i1>
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatter.qpq.512(ptr %base, <8 x i1> %m, <8 x i64> %k, <8 x i64> %x, i32 8)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatter.qpq.512(ptr %whole, <8 x i1> splat (i1 true), <8 x i64> %k, <8 x i64> %x, i32 8)
  ret void
}

define void @t_scattersiv4_sf(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i32>, ptr %j.p, align 1
  %i = and <4 x i32> %j, splat (i32 63)
  %k = sub <4 x i32> %i, splat (i32 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <4 x float>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scattersiv4.sf(ptr %base, <4 x i1> %m, <4 x i32> %k, <4 x float> %x, i32 1)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scattersiv4.sf(ptr %whole, <4 x i1> splat (i1 true), <4 x i32> %k, <4 x float> %x, i32 1)
  ret void
}

define void @t_gather3siv4_sf(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i32>, ptr %j.p, align 1
  %i = and <4 x i32> %j, splat (i32 63)
  %k = sub <4 x i32> %i, splat (i32 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x float>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <4 x float> @llvm.x86.avx512.mask.gather3siv4.sf(<4 x float> %y, ptr %base, <4 x i32> %k, <4 x i1> %m, i32 2)
  %b = call <4 x float> @llvm.x86.avx512.mask.gather3siv4.sf(<4 x float> zeroinitializer, ptr %base, <4 x i32> %k, <4 x i1> splat (i1 true), i32 2)
  store <4 x float> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %b, ptr %out1, align 1
  ret void
}

define void @t_scattersiv8_sf(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <8 x i32>, ptr %j.p, align 1
  %i = and <8 x i32> %j, splat (i32 63)
  %k = sub <8 x i32> %i, splat (i32 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <8 x float>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load i8, ptr %mi.p, align 1
  %m = bitcast i8 %mi to <8 x i1>
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scattersiv8.sf(ptr %base, <8 x i1> %m, <8 x i32> %k, <8 x float> %x, i32 2)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scattersiv8.sf(ptr %whole, <8 x i1> splat (i1 true), <8 x i32> %k, <8 x float> %x, i32 2)
  ret void
}

define void @t_gather3siv8_sf(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <8 x i32>, ptr %j.p, align 1
  %i = and <8 x i32> %j, splat (i32 63)
  %k = sub <8 x i32> %i, splat (i32 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x float>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load i8, ptr %mi.p, align 1
  %m = bitcast i8 %mi to <8 x i1>
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <8 x float> @llvm.x86.avx512.mask.gather3siv8.sf(<8 x float> %y, ptr %base, <8 x i32> %k, <8 x i1> %m, i32 4)
  %b = call <8 x float> @llvm.x86.avx512.mask.gather3siv8.sf(<8 x float> zeroinitializer, ptr %base, <8 x i32> %k, <8 x i1> splat (i1 true), i32 4)
  store <8 x float> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %b, ptr %out1, align 1
  ret void
}

define void @t_scattersiv4_si(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i32>, ptr %j.p, align 1
  %i = and <4 x i32> %j, splat (i32 63)
  %k = sub <4 x i32> %i, splat (i32 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <4 x i32>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scattersiv4.si(ptr %base, <4 x i1> %m, <4 x i32> %k, <4 x i32> %x, i32 4)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scattersiv4.si(ptr %whole, <4 x i1> splat (i1 true), <4 x i32> %k, <4 x i32> %x, i32 4)
  ret void
}

define void @t_gather3siv4_si(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i32>, ptr %j.p, align 1
  %i = and <4 x i32> %j, splat (i32 63)
  %k = sub <4 x i32> %i, splat (i32 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <4 x i32> @llvm.x86.avx512.mask.gather3siv4.si(<4 x i32> %y, ptr %base, <4 x i32> %k, <4 x i1> %m, i32 8)
  %b = call <4 x i32> @llvm.x86.avx512.mask.gather3siv4.si(<4 x i32> zeroinitializer, ptr %base, <4 x i32> %k, <4 x i1> splat (i1 true), i32 8)
  store <4 x i32> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x i32> %b, ptr %out1, align 1
  ret void
}

define void @t_scattersiv8_si(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <8 x i32>, ptr %j.p, align 1
  %i = and <8 x i32> %j, splat (i32 63)
  %k = sub <8 x i32> %i, splat (i32 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <8 x i32>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load i8, ptr %mi.p, align 1
  %m = bitcast i8 %mi to <8 x i1>
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scattersiv8.si(ptr %base, <8 x i1> %m, <8 x i32> %k, <8 x i32> %x, i32 8)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scattersiv8.si(ptr %whole, <8 x i1> splat (i1 true), <8 x i32> %k, <8 x i32> %x, i32 8)
  ret void
}

define void @t_gather3siv8_si(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <8 x i32>, ptr %j.p, align 1
  %i = and <8 x i32> %j, splat (i32 63)
  %k = sub <8 x i32> %i, splat (i32 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i32>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load i8, ptr %mi.p, align 1
  %m = bitcast i8 %mi to <8 x i1>
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <8 x i32> @llvm.x86.avx512.mask.gather3siv8.si(<8 x i32> %y, ptr %base, <8 x i32> %k, <8 x i1> %m, i32 1)
  %b = call <8 x i32> @llvm.x86.avx512.mask.gather3siv8.si(<8 x i32> zeroinitializer, ptr %base, <8 x i32> %k, <8 x i1> splat (i1 true), i32 1)
  store <8 x i32> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i32> %b, ptr %out1, align 1
  ret void
}

define void @t_scattersiv2_df(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i32>, ptr %j.p, align 1
  %i = and <4 x i32> %j, splat (i32 63)
  %k = sub <4 x i32> %i, splat (i32 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <2 x double>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <2 x i32>, ptr %mi.p, align 1
  %m = icmp slt <2 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scattersiv2.df(ptr %base, <2 x i1> %m, <4 x i32> %k, <2 x double> %x, i32 1)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scattersiv2.df(ptr %whole, <2 x i1> splat (i1 true), <4 x i32> %k, <2 x double> %x, i32 1)
  ret void
}

define void @t_gather3siv2_df(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i32>, ptr %j.p, align 1
  %i = and <4 x i32> %j, splat (i32 63)
  %k = sub <4 x i32> %i, splat (i32 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <2 x double>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <2 x i32>, ptr %mi.p, align 1
  %m = icmp slt <2 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <2 x double> @llvm.x86.avx512.mask.gather3siv2.df(<2 x double> %y, ptr %base, <4 x i32> %k, <2 x i1> %m, i32 2)
  %b = call <2 x double> @llvm.x86.avx512.mask.gather3siv2.df(<2 x double> zeroinitializer, ptr %base, <4 x i32> %k, <2 x i1> splat (i1 true), i32 2)
  store <2 x double> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %b, ptr %out1, align 1
  ret void
}

define void @t_scattersiv4_df(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i32>, ptr %j.p, align 1
  %i = and <4 x i32> %j, splat (i32 63)
  %k = sub <4 x i32> %i, splat (i32 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <4 x double>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scattersiv4.df(ptr %base, <4 x i1> %m, <4 x i32> %k, <4 x double> %x, i32 2)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scattersiv4.df(ptr %whole, <4 x i1> splat (i1 true), <4 x i32> %k, <4 x double> %x, i32 2)
  ret void
}

define void @t_gather3siv4_df(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i32>, ptr %j.p, align 1
  %i = and <4 x i32> %j, splat (i32 63)
  %k = sub <4 x i32> %i, splat (i32 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x double>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <4 x double> @llvm.x86.avx512.mask.gather3siv4.df(<4 x double> %y, ptr %base, <4 x i32> %k, <4 x i1> %m, i32 4)
  %b = call <4 x double> @llvm.x86.avx512.mask.gather3siv4.df(<4 x double> zeroinitializer, ptr %base, <4 x i32> %k, <4 x i1> splat (i1 true), i32 4)
  store <4 x double> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %b, ptr %out1, align 1
  ret void
}

define void @t_scattersiv2_di(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i32>, ptr %j.p, align 1
  %i = and <4 x i32> %j, splat (i32 63)
  %k = sub <4 x i32> %i, splat (i32 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <2 x i64>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <2 x i32>, ptr %mi.p, align 1
  %m = icmp slt <2 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scattersiv2.di(ptr %base, <2 x i1> %m, <4 x i32> %k, <2 x i64> %x, i32 4)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scattersiv2.di(ptr %whole, <2 x i1> splat (i1 true), <4 x i32> %k, <2 x i64> %x, i32 4)
  ret void
}

define void @t_gather3siv2_di(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i32>, ptr %j.p, align 1
  %i = and <4 x i32> %j, splat (i32 63)
  %k = sub <4 x i32> %i, splat (i32 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <2 x i64>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <2 x i32>, ptr %mi.p, align 1
  %m = icmp slt <2 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <2 x i64> @llvm.x86.avx512.mask.gather3siv2.di(<2 x i64> %y, ptr %base, <4 x i32> %k, <2 x i1> %m, i32 8)
  %b = call <2 x i64> @llvm.x86.avx512.mask.gather3siv2.di(<2 x i64> zeroinitializer, ptr %base, <4 x i32> %k, <2 x i1> splat (i1 true), i32 8)
  store <2 x i64> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <2 x i64> %b, ptr %out1, align 1
  ret void
}

define void @t_scattersiv4_di(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i32>, ptr %j.p, align 1
  %i = and <4 x i32> %j, splat (i32 63)
  %k = sub <4 x i32> %i, splat (i32 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <4 x i64>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scattersiv4.di(ptr %base, <4 x i1> %m, <4 x i32> %k, <4 x i64> %x, i32 8)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scattersiv4.di(ptr %whole, <4 x i1> splat (i1 true), <4 x i32> %k, <4 x i64> %x, i32 8)
  ret void
}

define void @t_gather3siv4_di(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i32>, ptr %j.p, align 1
  %i = and <4 x i32> %j, splat (i32 63)
  %k = sub <4 x i32> %i, splat (i32 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i64>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <4 x i64> @llvm.x86.avx512.mask.gather3siv4.di(<4 x i64> %y, ptr %base, <4 x i32> %k, <4 x i1> %m, i32 1)
  %b = call <4 x i64> @llvm.x86.avx512.mask.gather3siv4.di(<4 x i64> zeroinitializer, ptr %base, <4 x i32> %k, <4 x i1> splat (i1 true), i32 1)
  store <4 x i64> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x i64> %b, ptr %out1, align 1
  ret void
}

define void @t_scatterdiv4_sf(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <2 x i64>, ptr %j.p, align 1
  %i = and <2 x i64> %j, splat (i64 63)
  %k = sub <2 x i64> %i, splat (i64 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <4 x float>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <2 x i32>, ptr %mi.p, align 1
  %m = icmp slt <2 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatterdiv4.sf(ptr %base, <2 x i1> %m, <2 x i64> %k, <4 x float> %x, i32 1)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatterdiv4.sf(ptr %whole, <2 x i1> splat (i1 true), <2 x i64> %k, <4 x float> %x, i32 1)
  ret void
}

define void @t_gather3div4_sf(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <2 x i64>, ptr %j.p, align 1
  %i = and <2 x i64> %j, splat (i64 63)
  %k = sub <2 x i64> %i, splat (i64 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x float>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <2 x i32>, ptr %mi.p, align 1
  %m = icmp slt <2 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <4 x float> @llvm.x86.avx512.mask.gather3div4.sf(<4 x float> %y, ptr %base, <2 x i64> %k, <2 x i1> %m, i32 2)
  %b = call <4 x float> @llvm.x86.avx512.mask.gather3div4.sf(<4 x float> zeroinitializer, ptr %base, <2 x i64> %k, <2 x i1> splat (i1 true), i32 2)
  store <4 x float> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %b, ptr %out1, align 1
  ret void
}

define void @t_scatterdiv8_sf(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i64>, ptr %j.p, align 1
  %i = and <4 x i64> %j, splat (i64 63)
  %k = sub <4 x i64> %i, splat (i64 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <4 x float>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatterdiv8.sf(ptr %base, <4 x i1> %m, <4 x i64> %k, <4 x float> %x, i32 2)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatterdiv8.sf(ptr %whole, <4 x i1> splat (i1 true), <4 x i64> %k, <4 x float> %x, i32 2)
  ret void
}

define void @t_gather3div8_sf(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i64>, ptr %j.p, align 1
  %i = and <4 x i64> %j, splat (i64 63)
  %k = sub <4 x i64> %i, splat (i64 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x float>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <4 x float> @llvm.x86.avx512.mask.gather3div8.sf(<4 x float> %y, ptr %base, <4 x i64> %k, <4 x i1> %m, i32 4)
  %b = call <4 x float> @llvm.x86.avx512.mask.gather3div8.sf(<4 x float> zeroinitializer, ptr %base, <4 x i64> %k, <4 x i1> splat (i1 true), i32 4)
  store <4 x float> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %b, ptr %out1, align 1
  ret void
}

define void @t_scatterdiv4_si(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <2 x i64>, ptr %j.p, align 1
  %i = and <2 x i64> %j, splat (i64 63)
  %k = sub <2 x i64> %i, splat (i64 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <4 x i32>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <2 x i32>, ptr %mi.p, align 1
  %m = icmp slt <2 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatterdiv4.si(ptr %base, <2 x i1> %m, <2 x i64> %k, <4 x i32> %x, i32 4)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatterdiv4.si(ptr %whole, <2 x i1> splat (i1 true), <2 x i64> %k, <4 x i32> %x, i32 4)
  ret void
}

define void @t_gather3div4_si(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <2 x i64>, ptr %j.p, align 1
  %i = and <2 x i64> %j, splat (i64 63)
  %k = sub <2 x i64> %i, splat (i64 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <2 x i32>, ptr %mi.p, align 1
  %m = icmp slt <2 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <4 x i32> @llvm.x86.avx512.mask.gather3div4.si(<4 x i32> %y, ptr %base, <2 x i64> %k, <2 x i1> %m, i32 8)
  %b = call <4 x i32> @llvm.x86.avx512.mask.gather3div4.si(<4 x i32> zeroinitializer, ptr %base, <2 x i64> %k, <2 x i1> splat (i1 true), i32 8)
  store <4 x i32> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x i32> %b, ptr %out1, align 1
  ret void
}

define void @t_scatterdiv8_si(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i64>, ptr %j.p, align 1
  %i = and <4 x i64> %j, splat (i64 63)
  %k = sub <4 x i64> %i, splat (i64 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <4 x i32>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatterdiv8.si(ptr %base, <4 x i1> %m, <4 x i64> %k, <4 x i32> %x, i32 8)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatterdiv8.si(ptr %whole, <4 x i1> splat (i1 true), <4 x i64> %k, <4 x i32> %x, i32 8)
  ret void
}

define void @t_gather3div8_si(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i64>, ptr %j.p, align 1
  %i = and <4 x i64> %j, splat (i64 63)
  %k = sub <4 x i64> %i, splat (i64 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <4 x i32> @llvm.x86.avx512.mask.gather3div8.si(<4 x i32> %y, ptr %base, <4 x i64> %k, <4 x i1> %m, i32 1)
  %b = call <4 x i32> @llvm.x86.avx512.mask.gather3div8.si(<4 x i32> zeroinitializer, ptr %base, <4 x i64> %k, <4 x i1> splat (i1 true), i32 1)
  store <4 x i32> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x i32> %b, ptr %out1, align 1
  ret void
}

define void @t_scatterdiv2_df(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <2 x i64>, ptr %j.p, align 1
  %i = and <2 x i64> %j, splat (i64 63)
  %k = sub <2 x i64> %i, splat (i64 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <2 x double>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <2 x i32>, ptr %mi.p, align 1
  %m = icmp slt <2 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatterdiv2.df(ptr %base, <2 x i1> %m, <2 x i64> %k, <2 x double> %x, i32 1)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatterdiv2.df(ptr %whole, <2 x i1> splat (i1 true), <2 x i64> %k, <2 x double> %x, i32 1)
  ret void
}

define void @t_gather3div2_df(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <2 x i64>, ptr %j.p, align 1
  %i = and <2 x i64> %j, splat (i64 63)
  %k = sub <2 x i64> %i, splat (i64 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <2 x double>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <2 x i32>, ptr %mi.p, align 1
  %m = icmp slt <2 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <2 x double> @llvm.x86.avx512.mask.gather3div2.df(<2 x double> %y, ptr %base, <2 x i64> %k, <2 x i1> %m, i32 2)
  %b = call <2 x double> @llvm.x86.avx512.mask.gather3div2.df(<2 x double> zeroinitializer, ptr %base, <2 x i64> %k, <2 x i1> splat (i1 true), i32 2)
  store <2 x double> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %b, ptr %out1, align 1
  ret void
}

define void @t_scatterdiv4_df(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i64>, ptr %j.p, align 1
  %i = and <4 x i64> %j, splat (i64 63)
  %k = sub <4 x i64> %i, splat (i64 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <4 x double>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatterdiv4.df(ptr %base, <4 x i1> %m, <4 x i64> %k, <4 x double> %x, i32 2)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatterdiv4.df(ptr %whole, <4 x i1> splat (i1 true), <4 x i64> %k, <4 x double> %x, i32 2)
  ret void
}

define void @t_gather3div4_df(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i64>, ptr %j.p, align 1
  %i = and <4 x i64> %j, splat (i64 63)
  %k = sub <4 x i64> %i, splat (i64 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x double>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <4 x double> @llvm.x86.avx512.mask.gather3div4.df(<4 x double> %y, ptr %base, <4 x i64> %k, <4 x i1> %m, i32 4)
  %b = call <4 x double> @llvm.x86.avx512.mask.gather3div4.df(<4 x double> zeroinitializer, ptr %base, <4 x i64> %k, <4 x i1> splat (i1 true), i32 4)
  store <4 x double> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %b, ptr %out1, align 1
  ret void
}

define void @t_scatterdiv2_di(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <2 x i64>, ptr %j.p, align 1
  %i = and <2 x i64> %j, splat (i64 63)
  %k = sub <2 x i64> %i, splat (i64 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <2 x i64>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <2 x i32>, ptr %mi.p, align 1
  %m = icmp slt <2 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatterdiv2.di(ptr %base, <2 x i1> %m, <2 x i64> %k, <2 x i64> %x, i32 4)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatterdiv2.di(ptr %whole, <2 x i1> splat (i1 true), <2 x i64> %k, <2 x i64> %x, i32 4)
  ret void
}

define void @t_gather3div2_di(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <2 x i64>, ptr %j.p, align 1
  %i = and <2 x i64> %j, splat (i64 63)
  %k = sub <2 x i64> %i, splat (i64 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <2 x i64>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <2 x i32>, ptr %mi.p, align 1
  %m = icmp slt <2 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <2 x i64> @llvm.x86.avx512.mask.gather3div2.di(<2 x i64> %y, ptr %base, <2 x i64> %k, <2 x i1> %m, i32 8)
  %b = call <2 x i64> @llvm.x86.avx512.mask.gather3div2.di(<2 x i64> zeroinitializer, ptr %base, <2 x i64> %k, <2 x i1> splat (i1 true), i32 8)
  store <2 x i64> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <2 x i64> %b, ptr %out1, align 1
  ret void
}

define void @t_scatterdiv4_di(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i64>, ptr %j.p, align 1
  %i = and <4 x i64> %j, splat (i64 63)
  %k = sub <4 x i64> %i, splat (i64 32)
  %x.p = getelementptr i8, ptr %in, i64 64
  %x = load <4 x i64>, ptr %x.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %out, i64 512
  call void @llvm.x86.avx512.mask.scatterdiv4.di(ptr %base, <4 x i1> %m, <4 x i64> %k, <4 x i64> %x, i32 8)
  %whole = getelementptr i8, ptr %out, i64 1536
  call void @llvm.x86.avx512.mask.scatterdiv4.di(ptr %whole, <4 x i1> splat (i1 true), <4 x i64> %k, <4 x i64> %x, i32 8)
  ret void
}

define void @t_gather3div4_di(ptr %in, ptr %out) #0 {
  %j.p = getelementptr i8, ptr %in, i64 0
  %j = load <4 x i64>, ptr %j.p, align 1
  %i = and <4 x i64> %j, splat (i64 63)
  %k = sub <4 x i64> %i, splat (i64 32)
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i64>, ptr %y.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 128
  %mi = load <4 x i32>, ptr %mi.p, align 1
  %m = icmp slt <4 x i32> %mi, zeroinitializer
  %base = getelementptr i8, ptr %in, i64 512
  %a = call <4 x i64> @llvm.x86.avx512.mask.gather3div4.di(<4 x i64> %y, ptr %base, <4 x i64> %k, <4 x i1> %m, i32 1)
  %b = call <4 x i64> @llvm.x86.avx512.mask.gather3div4.di(<4 x i64> zeroinitializer, ptr %base, <4 x i64> %k, <4 x i1> splat (i1 true), i32 1)
  store <4 x i64> %a, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <4 x i64> %b, ptr %out1, align 1
  ret void
}

define void @t_gf2p8mulb_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %a = call <16 x i8> @llvm.x86.vgf2p8mulb.128(<16 x i8> %x, <16 x i8> %y)
  store <16 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_gf2p8affineqb_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %a = call <16 x i8> @llvm.x86.vgf2p8affineqb.128(<16 x i8> %x, <16 x i8> %y, i8 99)
  store <16 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_gf2p8affineinvqb_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %a = call <16 x i8> @llvm.x86.vgf2p8affineinvqb.128(<16 x i8> %x, <16 x i8> %y, i8 -59)
  store <16 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_gf2p8mulb_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i8>, ptr %y.p, align 1
  %a = call <32 x i8> @llvm.x86.vgf2p8mulb.256(<32 x i8> %x, <32 x i8> %y)
  store <32 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_gf2p8affineqb_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i8>, ptr %y.p, align 1
  %a = call <32 x i8> @llvm.x86.vgf2p8affineqb.256(<32 x i8> %x, <32 x i8> %y, i8 99)
  store <32 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_gf2p8affineinvqb_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i8>, ptr %y.p, align 1
  %a = call <32 x i8> @llvm.x86.vgf2p8affineinvqb.256(<32 x i8> %x, <32 x i8> %y, i8 -59)
  store <32 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_gf2p8mulb_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <64 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <64 x i8>, ptr %y.p, align 1
  %a = call <64 x i8> @llvm.x86.vgf2p8mulb.512(<64 x i8> %x, <64 x i8> %y)
  store <64 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_gf2p8affineqb_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <64 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <64 x i8>, ptr %y.p, align 1
  %a = call <64 x i8> @llvm.x86.vgf2p8affineqb.512(<64 x i8> %x, <64 x i8> %y, i8 99)
  store <64 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_gf2p8affineinvqb_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <64 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <64 x i8>, ptr %y.p, align 1
  %a = call <64 x i8> @llvm.x86.vgf2p8affineinvqb.512(<64 x i8> %x, <64 x i8> %y, i8 -59)
  store <64 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_0(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 0)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_1(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 1)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_2(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 2)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_3(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 3)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_4(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 4)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_5(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 5)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_6(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 6)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_7(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 7)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_8(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 8)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_9(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 9)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_10(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 10)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_11(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 11)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_12(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 12)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_13(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 13)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_14(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 14)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_15(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 15)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_16(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 16)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_17(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 17)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_18(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 18)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_19(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 19)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_20(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 20)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_21(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 21)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_22(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 22)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_23(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 23)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_24(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 24)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_25(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 25)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_26(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 26)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_27(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 27)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_28(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 28)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_29(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 29)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_30(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 30)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_ps_256_31(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %a = call <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float> %x, <8 x float> %y, i8 31)
  store <8 x float> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_pd_256_0(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %a = call <4 x double> @llvm.x86.avx.cmp.pd.256(<4 x double> %x, <4 x double> %y, i8 0)
  store <4 x double> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_pd_256_5(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %a = call <4 x double> @llvm.x86.avx.cmp.pd.256(<4 x double> %x, <4 x double> %y, i8 5)
  store <4 x double> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_pd_256_9(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %a = call <4 x double> @llvm.x86.avx.cmp.pd.256(<4 x double> %x, <4 x double> %y, i8 9)
  store <4 x double> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_pd_256_11(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %a = call <4 x double> @llvm.x86.avx.cmp.pd.256(<4 x double> %x, <4 x double> %y, i8 11)
  store <4 x double> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_pd_256_14(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %a = call <4 x double> @llvm.x86.avx.cmp.pd.256(<4 x double> %x, <4 x double> %y, i8 14)
  store <4 x double> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_pd_256_15(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %a = call <4 x double> @llvm.x86.avx.cmp.pd.256(<4 x double> %x, <4 x double> %y, i8 15)
  store <4 x double> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_pd_256_20(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %a = call <4 x double> @llvm.x86.avx.cmp.pd.256(<4 x double> %x, <4 x double> %y, i8 20)
  store <4 x double> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_pd_256_27(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %a = call <4 x double> @llvm.x86.avx.cmp.pd.256(<4 x double> %x, <4 x double> %y, i8 27)
  store <4 x double> %a, ptr %out, align 1
  ret void
}

define void @t_avx_cmp_pd_256_31(ptr %in, ptr %out) #1 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %a = call <4 x double> @llvm.x86.avx.cmp.pd.256(<4 x double> %x, <4 x double> %y, i8 31)
  store <4 x double> %a, ptr %out, align 1
  ret void
}

define void @t_sse_cmp_ps_0(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %a = call <4 x float> @llvm.x86.sse.cmp.ps(<4 x float> %x, <4 x float> %y, i8 0)
  store <4 x float> %a, ptr %out, align 1
  ret void
}

define void @t_sse_cmp_ps_1(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %a = call <4 x float> @llvm.x86.sse.cmp.ps(<4 x float> %x, <4 x float> %y, i8 1)
  store <4 x float> %a, ptr %out, align 1
  ret void
}

define void @t_sse_cmp_ps_2(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %a = call <4 x float> @llvm.x86.sse.cmp.ps(<4 x float> %x, <4 x float> %y, i8 2)
  store <4 x float> %a, ptr %out, align 1
  ret void
}

define void @t_sse_cmp_ps_3(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %a = call <4 x float> @llvm.x86.sse.cmp.ps(<4 x float> %x, <4 x float> %y, i8 3)
  store <4 x float> %a, ptr %out, align 1
  ret void
}

define void @t_sse_cmp_ps_4(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %a = call <4 x float> @llvm.x86.sse.cmp.ps(<4 x float> %x, <4 x float> %y, i8 4)
  store <4 x float> %a, ptr %out, align 1
  ret void
}

define void @t_sse_cmp_ps_5(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %a = call <4 x float> @llvm.x86.sse.cmp.ps(<4 x float> %x, <4 x float> %y, i8 5)
  store <4 x float> %a, ptr %out, align 1
  ret void
}

define void @t_sse_cmp_ps_6(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %a = call <4 x float> @llvm.x86.sse.cmp.ps(<4 x float> %x, <4 x float> %y, i8 6)
  store <4 x float> %a, ptr %out, align 1
  ret void
}

define void @t_sse_cmp_ps_7(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %a = call <4 x float> @llvm.x86.sse.cmp.ps(<4 x float> %x, <4 x float> %y, i8 7)
  store <4 x float> %a, ptr %out, align 1
  ret void
}

define void @t_sse2_cmp_pd_0(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %a = call <2 x double> @llvm.x86.sse2.cmp.pd(<2 x double> %x, <2 x double> %y, i8 0)
  store <2 x double> %a, ptr %out, align 1
  ret void
}

define void @t_sse2_cmp_pd_1(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %a = call <2 x double> @llvm.x86.sse2.cmp.pd(<2 x double> %x, <2 x double> %y, i8 1)
  store <2 x double> %a, ptr %out, align 1
  ret void
}

define void @t_sse2_cmp_pd_2(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %a = call <2 x double> @llvm.x86.sse2.cmp.pd(<2 x double> %x, <2 x double> %y, i8 2)
  store <2 x double> %a, ptr %out, align 1
  ret void
}

define void @t_sse2_cmp_pd_3(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %a = call <2 x double> @llvm.x86.sse2.cmp.pd(<2 x double> %x, <2 x double> %y, i8 3)
  store <2 x double> %a, ptr %out, align 1
  ret void
}

define void @t_sse2_cmp_pd_4(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %a = call <2 x double> @llvm.x86.sse2.cmp.pd(<2 x double> %x, <2 x double> %y, i8 4)
  store <2 x double> %a, ptr %out, align 1
  ret void
}

define void @t_sse2_cmp_pd_5(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %a = call <2 x double> @llvm.x86.sse2.cmp.pd(<2 x double> %x, <2 x double> %y, i8 5)
  store <2 x double> %a, ptr %out, align 1
  ret void
}

define void @t_sse2_cmp_pd_6(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %a = call <2 x double> @llvm.x86.sse2.cmp.pd(<2 x double> %x, <2 x double> %y, i8 6)
  store <2 x double> %a, ptr %out, align 1
  ret void
}

define void @t_sse2_cmp_pd_7(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %a = call <2 x double> @llvm.x86.sse2.cmp.pd(<2 x double> %x, <2 x double> %y, i8 7)
  store <2 x double> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_16x8_8(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %a = call <16 x i8> @llvm.scmp.v16i8.v16i8(<16 x i8> %x, <16 x i8> %y)
  store <16 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_16x8_8_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %a = call <16 x i8> @llvm.scmp.v16i8.v16i8(<16 x i8> %x, <16 x i8> %y)
  store <16 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_8x16_16(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %a = call <8 x i16> @llvm.scmp.v8i16.v8i16(<8 x i16> %x, <8 x i16> %y)
  store <8 x i16> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_8x16_16_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %a = call <8 x i16> @llvm.scmp.v8i16.v8i16(<8 x i16> %x, <8 x i16> %y)
  store <8 x i16> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_4x32_32(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %a = call <4 x i32> @llvm.scmp.v4i32.v4i32(<4 x i32> %x, <4 x i32> %y)
  store <4 x i32> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_4x32_32_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %a = call <4 x i32> @llvm.scmp.v4i32.v4i32(<4 x i32> %x, <4 x i32> %y)
  store <4 x i32> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_2x64_64(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <2 x i64>, ptr %y.p, align 1
  %a = call <2 x i64> @llvm.scmp.v2i64.v2i64(<2 x i64> %x, <2 x i64> %y)
  store <2 x i64> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_2x64_64_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <2 x i64>, ptr %y.p, align 1
  %a = call <2 x i64> @llvm.scmp.v2i64.v2i64(<2 x i64> %x, <2 x i64> %y)
  store <2 x i64> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_8x8_32(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i8>, ptr %y.p, align 1
  %a = call <8 x i32> @llvm.scmp.v8i32.v8i8(<8 x i8> %x, <8 x i8> %y)
  store <8 x i32> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_8x8_32_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i8>, ptr %y.p, align 1
  %a = call <8 x i32> @llvm.scmp.v8i32.v8i8(<8 x i8> %x, <8 x i8> %y)
  store <8 x i32> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_4x64_8(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i64>, ptr %y.p, align 1
  %a = call <4 x i8> @llvm.scmp.v4i8.v4i64(<4 x i64> %x, <4 x i64> %y)
  store <4 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_4x64_8_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i64>, ptr %y.p, align 1
  %a = call <4 x i8> @llvm.scmp.v4i8.v4i64(<4 x i64> %x, <4 x i64> %y)
  store <4 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_8x32_16(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i32>, ptr %y.p, align 1
  %a = call <8 x i16> @llvm.scmp.v8i16.v8i32(<8 x i32> %x, <8 x i32> %y)
  store <8 x i16> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_8x32_16_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i32>, ptr %y.p, align 1
  %a = call <8 x i16> @llvm.scmp.v8i16.v8i32(<8 x i32> %x, <8 x i32> %y)
  store <8 x i16> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_32x8_8(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i8>, ptr %y.p, align 1
  %a = call <32 x i8> @llvm.scmp.v32i8.v32i8(<32 x i8> %x, <32 x i8> %y)
  store <32 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_32x8_8_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i8>, ptr %y.p, align 1
  %a = call <32 x i8> @llvm.scmp.v32i8.v32i8(<32 x i8> %x, <32 x i8> %y)
  store <32 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_16x32_8(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i32>, ptr %y.p, align 1
  %a = call <16 x i8> @llvm.scmp.v16i8.v16i32(<16 x i32> %x, <16 x i32> %y)
  store <16 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_16x32_8_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i32>, ptr %y.p, align 1
  %a = call <16 x i8> @llvm.scmp.v16i8.v16i32(<16 x i32> %x, <16 x i32> %y)
  store <16 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_8x64_64(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i64>, ptr %y.p, align 1
  %a = call <8 x i64> @llvm.scmp.v8i64.v8i64(<8 x i64> %x, <8 x i64> %y)
  store <8 x i64> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_8x64_64_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i64>, ptr %y.p, align 1
  %a = call <8 x i64> @llvm.scmp.v8i64.v8i64(<8 x i64> %x, <8 x i64> %y)
  store <8 x i64> %a, ptr %out, align 1
  ret void
}

define void @t_scmp_4x32_2(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %a = call <4 x i2> @llvm.scmp.v4i2.v4i32(<4 x i32> %x, <4 x i32> %y)
  %w = sext <4 x i2> %a to <4 x i8>
  store <4 x i8> %w, ptr %out, align 1
  ret void
}

define void @t_scmp_4x32_2_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %a = call <4 x i2> @llvm.scmp.v4i2.v4i32(<4 x i32> %x, <4 x i32> %y)
  %w = sext <4 x i2> %a to <4 x i8>
  store <4 x i8> %w, ptr %out, align 1
  ret void
}

define void @t_ucmp_16x8_8(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %a = call <16 x i8> @llvm.ucmp.v16i8.v16i8(<16 x i8> %x, <16 x i8> %y)
  store <16 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_16x8_8_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %a = call <16 x i8> @llvm.ucmp.v16i8.v16i8(<16 x i8> %x, <16 x i8> %y)
  store <16 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_8x16_16(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %a = call <8 x i16> @llvm.ucmp.v8i16.v8i16(<8 x i16> %x, <8 x i16> %y)
  store <8 x i16> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_8x16_16_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %a = call <8 x i16> @llvm.ucmp.v8i16.v8i16(<8 x i16> %x, <8 x i16> %y)
  store <8 x i16> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_4x32_32(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %a = call <4 x i32> @llvm.ucmp.v4i32.v4i32(<4 x i32> %x, <4 x i32> %y)
  store <4 x i32> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_4x32_32_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %a = call <4 x i32> @llvm.ucmp.v4i32.v4i32(<4 x i32> %x, <4 x i32> %y)
  store <4 x i32> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_2x64_64(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <2 x i64>, ptr %y.p, align 1
  %a = call <2 x i64> @llvm.ucmp.v2i64.v2i64(<2 x i64> %x, <2 x i64> %y)
  store <2 x i64> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_2x64_64_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <2 x i64>, ptr %y.p, align 1
  %a = call <2 x i64> @llvm.ucmp.v2i64.v2i64(<2 x i64> %x, <2 x i64> %y)
  store <2 x i64> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_8x8_32(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i8>, ptr %y.p, align 1
  %a = call <8 x i32> @llvm.ucmp.v8i32.v8i8(<8 x i8> %x, <8 x i8> %y)
  store <8 x i32> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_8x8_32_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i8>, ptr %y.p, align 1
  %a = call <8 x i32> @llvm.ucmp.v8i32.v8i8(<8 x i8> %x, <8 x i8> %y)
  store <8 x i32> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_4x64_8(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i64>, ptr %y.p, align 1
  %a = call <4 x i8> @llvm.ucmp.v4i8.v4i64(<4 x i64> %x, <4 x i64> %y)
  store <4 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_4x64_8_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i64>, ptr %y.p, align 1
  %a = call <4 x i8> @llvm.ucmp.v4i8.v4i64(<4 x i64> %x, <4 x i64> %y)
  store <4 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_8x32_16(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i32>, ptr %y.p, align 1
  %a = call <8 x i16> @llvm.ucmp.v8i16.v8i32(<8 x i32> %x, <8 x i32> %y)
  store <8 x i16> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_8x32_16_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i32>, ptr %y.p, align 1
  %a = call <8 x i16> @llvm.ucmp.v8i16.v8i32(<8 x i32> %x, <8 x i32> %y)
  store <8 x i16> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_32x8_8(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i8>, ptr %y.p, align 1
  %a = call <32 x i8> @llvm.ucmp.v32i8.v32i8(<32 x i8> %x, <32 x i8> %y)
  store <32 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_32x8_8_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i8>, ptr %y.p, align 1
  %a = call <32 x i8> @llvm.ucmp.v32i8.v32i8(<32 x i8> %x, <32 x i8> %y)
  store <32 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_16x32_8(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i32>, ptr %y.p, align 1
  %a = call <16 x i8> @llvm.ucmp.v16i8.v16i32(<16 x i32> %x, <16 x i32> %y)
  store <16 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_16x32_8_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i32>, ptr %y.p, align 1
  %a = call <16 x i8> @llvm.ucmp.v16i8.v16i32(<16 x i32> %x, <16 x i32> %y)
  store <16 x i8> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_8x64_64(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i64>, ptr %y.p, align 1
  %a = call <8 x i64> @llvm.ucmp.v8i64.v8i64(<8 x i64> %x, <8 x i64> %y)
  store <8 x i64> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_8x64_64_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i64>, ptr %y.p, align 1
  %a = call <8 x i64> @llvm.ucmp.v8i64.v8i64(<8 x i64> %x, <8 x i64> %y)
  store <8 x i64> %a, ptr %out, align 1
  ret void
}

define void @t_ucmp_4x32_2(ptr %in, ptr %out) #2 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %a = call <4 x i2> @llvm.ucmp.v4i2.v4i32(<4 x i32> %x, <4 x i32> %y)
  %w = sext <4 x i2> %a to <4 x i8>
  store <4 x i8> %w, ptr %out, align 1
  ret void
}

define void @t_ucmp_4x32_2_avx2(ptr %in, ptr %out) #3 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i32>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i32>, ptr %y.p, align 1
  %a = call <4 x i2> @llvm.ucmp.v4i2.v4i32(<4 x i32> %x, <4 x i32> %y)
  %w = sext <4 x i2> %a to <4 x i8>
  store <4 x i8> %w, ptr %out, align 1
  ret void
}

declare <16 x i8> @llvm.x86.avx512.mask.pmov.qb.128(<2 x i64>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmov.qb.mem.128(ptr, <2 x i64>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmov.qb.256(<4 x i64>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmov.qb.mem.256(ptr, <4 x i64>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmov.qb.512(<8 x i64>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmov.qb.mem.512(ptr, <8 x i64>, i8)
declare <8 x i16> @llvm.x86.avx512.mask.pmov.qw.128(<2 x i64>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmov.qw.mem.128(ptr, <2 x i64>, i8)
declare <8 x i16> @llvm.x86.avx512.mask.pmov.qw.256(<4 x i64>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmov.qw.mem.256(ptr, <4 x i64>, i8)
declare <8 x i16> @llvm.x86.avx512.mask.pmov.qw.512(<8 x i64>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmov.qw.mem.512(ptr, <8 x i64>, i8)
declare <4 x i32> @llvm.x86.avx512.mask.pmov.qd.128(<2 x i64>, <4 x i32>, i8)
declare void @llvm.x86.avx512.mask.pmov.qd.mem.128(ptr, <2 x i64>, i8)
declare <4 x i32> @llvm.x86.avx512.mask.pmov.qd.256(<4 x i64>, <4 x i32>, i8)
declare void @llvm.x86.avx512.mask.pmov.qd.mem.256(ptr, <4 x i64>, i8)
declare <8 x i32> @llvm.x86.avx512.mask.pmov.qd.512(<8 x i64>, <8 x i32>, i8)
declare void @llvm.x86.avx512.mask.pmov.qd.mem.512(ptr, <8 x i64>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmov.db.128(<4 x i32>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmov.db.mem.128(ptr, <4 x i32>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmov.db.256(<8 x i32>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmov.db.mem.256(ptr, <8 x i32>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmov.db.512(<16 x i32>, <16 x i8>, i16)
declare void @llvm.x86.avx512.mask.pmov.db.mem.512(ptr, <16 x i32>, i16)
declare <8 x i16> @llvm.x86.avx512.mask.pmov.dw.128(<4 x i32>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmov.dw.mem.128(ptr, <4 x i32>, i8)
declare <8 x i16> @llvm.x86.avx512.mask.pmov.dw.256(<8 x i32>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmov.dw.mem.256(ptr, <8 x i32>, i8)
declare <16 x i16> @llvm.x86.avx512.mask.pmov.dw.512(<16 x i32>, <16 x i16>, i16)
declare void @llvm.x86.avx512.mask.pmov.dw.mem.512(ptr, <16 x i32>, i16)
declare <16 x i8> @llvm.x86.avx512.mask.pmov.wb.128(<8 x i16>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmov.wb.mem.128(ptr, <8 x i16>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmov.wb.256(<16 x i16>, <16 x i8>, i16)
declare void @llvm.x86.avx512.mask.pmov.wb.mem.256(ptr, <16 x i16>, i16)
declare <32 x i8> @llvm.x86.avx512.mask.pmov.wb.512(<32 x i16>, <32 x i8>, i32)
declare void @llvm.x86.avx512.mask.pmov.wb.mem.512(ptr, <32 x i16>, i32)
declare <16 x i8> @llvm.x86.avx512.mask.pmovs.qb.128(<2 x i64>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmovs.qb.mem.128(ptr, <2 x i64>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmovs.qb.256(<4 x i64>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmovs.qb.mem.256(ptr, <4 x i64>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmovs.qb.512(<8 x i64>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmovs.qb.mem.512(ptr, <8 x i64>, i8)
declare <8 x i16> @llvm.x86.avx512.mask.pmovs.qw.128(<2 x i64>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmovs.qw.mem.128(ptr, <2 x i64>, i8)
declare <8 x i16> @llvm.x86.avx512.mask.pmovs.qw.256(<4 x i64>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmovs.qw.mem.256(ptr, <4 x i64>, i8)
declare <8 x i16> @llvm.x86.avx512.mask.pmovs.qw.512(<8 x i64>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmovs.qw.mem.512(ptr, <8 x i64>, i8)
declare <4 x i32> @llvm.x86.avx512.mask.pmovs.qd.128(<2 x i64>, <4 x i32>, i8)
declare void @llvm.x86.avx512.mask.pmovs.qd.mem.128(ptr, <2 x i64>, i8)
declare <4 x i32> @llvm.x86.avx512.mask.pmovs.qd.256(<4 x i64>, <4 x i32>, i8)
declare void @llvm.x86.avx512.mask.pmovs.qd.mem.256(ptr, <4 x i64>, i8)
declare <8 x i32> @llvm.x86.avx512.mask.pmovs.qd.512(<8 x i64>, <8 x i32>, i8)
declare void @llvm.x86.avx512.mask.pmovs.qd.mem.512(ptr, <8 x i64>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmovs.db.128(<4 x i32>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmovs.db.mem.128(ptr, <4 x i32>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmovs.db.256(<8 x i32>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmovs.db.mem.256(ptr, <8 x i32>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmovs.db.512(<16 x i32>, <16 x i8>, i16)
declare void @llvm.x86.avx512.mask.pmovs.db.mem.512(ptr, <16 x i32>, i16)
declare <8 x i16> @llvm.x86.avx512.mask.pmovs.dw.128(<4 x i32>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmovs.dw.mem.128(ptr, <4 x i32>, i8)
declare <8 x i16> @llvm.x86.avx512.mask.pmovs.dw.256(<8 x i32>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmovs.dw.mem.256(ptr, <8 x i32>, i8)
declare <16 x i16> @llvm.x86.avx512.mask.pmovs.dw.512(<16 x i32>, <16 x i16>, i16)
declare void @llvm.x86.avx512.mask.pmovs.dw.mem.512(ptr, <16 x i32>, i16)
declare <16 x i8> @llvm.x86.avx512.mask.pmovs.wb.128(<8 x i16>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmovs.wb.mem.128(ptr, <8 x i16>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmovs.wb.256(<16 x i16>, <16 x i8>, i16)
declare void @llvm.x86.avx512.mask.pmovs.wb.mem.256(ptr, <16 x i16>, i16)
declare <32 x i8> @llvm.x86.avx512.mask.pmovs.wb.512(<32 x i16>, <32 x i8>, i32)
declare void @llvm.x86.avx512.mask.pmovs.wb.mem.512(ptr, <32 x i16>, i32)
declare <16 x i8> @llvm.x86.avx512.mask.pmovus.qb.128(<2 x i64>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmovus.qb.mem.128(ptr, <2 x i64>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmovus.qb.256(<4 x i64>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmovus.qb.mem.256(ptr, <4 x i64>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmovus.qb.512(<8 x i64>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmovus.qb.mem.512(ptr, <8 x i64>, i8)
declare <8 x i16> @llvm.x86.avx512.mask.pmovus.qw.128(<2 x i64>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmovus.qw.mem.128(ptr, <2 x i64>, i8)
declare <8 x i16> @llvm.x86.avx512.mask.pmovus.qw.256(<4 x i64>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmovus.qw.mem.256(ptr, <4 x i64>, i8)
declare <8 x i16> @llvm.x86.avx512.mask.pmovus.qw.512(<8 x i64>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmovus.qw.mem.512(ptr, <8 x i64>, i8)
declare <4 x i32> @llvm.x86.avx512.mask.pmovus.qd.128(<2 x i64>, <4 x i32>, i8)
declare void @llvm.x86.avx512.mask.pmovus.qd.mem.128(ptr, <2 x i64>, i8)
declare <4 x i32> @llvm.x86.avx512.mask.pmovus.qd.256(<4 x i64>, <4 x i32>, i8)
declare void @llvm.x86.avx512.mask.pmovus.qd.mem.256(ptr, <4 x i64>, i8)
declare <8 x i32> @llvm.x86.avx512.mask.pmovus.qd.512(<8 x i64>, <8 x i32>, i8)
declare void @llvm.x86.avx512.mask.pmovus.qd.mem.512(ptr, <8 x i64>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmovus.db.128(<4 x i32>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmovus.db.mem.128(ptr, <4 x i32>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmovus.db.256(<8 x i32>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmovus.db.mem.256(ptr, <8 x i32>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmovus.db.512(<16 x i32>, <16 x i8>, i16)
declare void @llvm.x86.avx512.mask.pmovus.db.mem.512(ptr, <16 x i32>, i16)
declare <8 x i16> @llvm.x86.avx512.mask.pmovus.dw.128(<4 x i32>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmovus.dw.mem.128(ptr, <4 x i32>, i8)
declare <8 x i16> @llvm.x86.avx512.mask.pmovus.dw.256(<8 x i32>, <8 x i16>, i8)
declare void @llvm.x86.avx512.mask.pmovus.dw.mem.256(ptr, <8 x i32>, i8)
declare <16 x i16> @llvm.x86.avx512.mask.pmovus.dw.512(<16 x i32>, <16 x i16>, i16)
declare void @llvm.x86.avx512.mask.pmovus.dw.mem.512(ptr, <16 x i32>, i16)
declare <16 x i8> @llvm.x86.avx512.mask.pmovus.wb.128(<8 x i16>, <16 x i8>, i8)
declare void @llvm.x86.avx512.mask.pmovus.wb.mem.128(ptr, <8 x i16>, i8)
declare <16 x i8> @llvm.x86.avx512.mask.pmovus.wb.256(<16 x i16>, <16 x i8>, i16)
declare void @llvm.x86.avx512.mask.pmovus.wb.mem.256(ptr, <16 x i16>, i16)
declare <32 x i8> @llvm.x86.avx512.mask.pmovus.wb.512(<32 x i16>, <32 x i8>, i32)
declare void @llvm.x86.avx512.mask.pmovus.wb.mem.512(ptr, <32 x i16>, i32)
declare void @llvm.x86.avx512.mask.scatter.dps.512(ptr, <16 x i1>, <16 x i32>, <16 x float>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatter.dpi.512(ptr, <16 x i1>, <16 x i32>, <16 x i32>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatter.dpd.512(ptr, <8 x i1>, <8 x i32>, <8 x double>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatter.dpq.512(ptr, <8 x i1>, <8 x i32>, <8 x i64>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatter.qps.512(ptr, <8 x i1>, <8 x i64>, <8 x float>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatter.qpi.512(ptr, <8 x i1>, <8 x i64>, <8 x i32>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatter.qpd.512(ptr, <8 x i1>, <8 x i64>, <8 x double>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatter.qpq.512(ptr, <8 x i1>, <8 x i64>, <8 x i64>, i32 immarg)
declare void @llvm.x86.avx512.mask.scattersiv4.sf(ptr, <4 x i1>, <4 x i32>, <4 x float>, i32 immarg)
declare <4 x float> @llvm.x86.avx512.mask.gather3siv4.sf(<4 x float>, ptr, <4 x i32>, <4 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scattersiv8.sf(ptr, <8 x i1>, <8 x i32>, <8 x float>, i32 immarg)
declare <8 x float> @llvm.x86.avx512.mask.gather3siv8.sf(<8 x float>, ptr, <8 x i32>, <8 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scattersiv4.si(ptr, <4 x i1>, <4 x i32>, <4 x i32>, i32 immarg)
declare <4 x i32> @llvm.x86.avx512.mask.gather3siv4.si(<4 x i32>, ptr, <4 x i32>, <4 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scattersiv8.si(ptr, <8 x i1>, <8 x i32>, <8 x i32>, i32 immarg)
declare <8 x i32> @llvm.x86.avx512.mask.gather3siv8.si(<8 x i32>, ptr, <8 x i32>, <8 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scattersiv2.df(ptr, <2 x i1>, <4 x i32>, <2 x double>, i32 immarg)
declare <2 x double> @llvm.x86.avx512.mask.gather3siv2.df(<2 x double>, ptr, <4 x i32>, <2 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scattersiv4.df(ptr, <4 x i1>, <4 x i32>, <4 x double>, i32 immarg)
declare <4 x double> @llvm.x86.avx512.mask.gather3siv4.df(<4 x double>, ptr, <4 x i32>, <4 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scattersiv2.di(ptr, <2 x i1>, <4 x i32>, <2 x i64>, i32 immarg)
declare <2 x i64> @llvm.x86.avx512.mask.gather3siv2.di(<2 x i64>, ptr, <4 x i32>, <2 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scattersiv4.di(ptr, <4 x i1>, <4 x i32>, <4 x i64>, i32 immarg)
declare <4 x i64> @llvm.x86.avx512.mask.gather3siv4.di(<4 x i64>, ptr, <4 x i32>, <4 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatterdiv4.sf(ptr, <2 x i1>, <2 x i64>, <4 x float>, i32 immarg)
declare <4 x float> @llvm.x86.avx512.mask.gather3div4.sf(<4 x float>, ptr, <2 x i64>, <2 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatterdiv8.sf(ptr, <4 x i1>, <4 x i64>, <4 x float>, i32 immarg)
declare <4 x float> @llvm.x86.avx512.mask.gather3div8.sf(<4 x float>, ptr, <4 x i64>, <4 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatterdiv4.si(ptr, <2 x i1>, <2 x i64>, <4 x i32>, i32 immarg)
declare <4 x i32> @llvm.x86.avx512.mask.gather3div4.si(<4 x i32>, ptr, <2 x i64>, <2 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatterdiv8.si(ptr, <4 x i1>, <4 x i64>, <4 x i32>, i32 immarg)
declare <4 x i32> @llvm.x86.avx512.mask.gather3div8.si(<4 x i32>, ptr, <4 x i64>, <4 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatterdiv2.df(ptr, <2 x i1>, <2 x i64>, <2 x double>, i32 immarg)
declare <2 x double> @llvm.x86.avx512.mask.gather3div2.df(<2 x double>, ptr, <2 x i64>, <2 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatterdiv4.df(ptr, <4 x i1>, <4 x i64>, <4 x double>, i32 immarg)
declare <4 x double> @llvm.x86.avx512.mask.gather3div4.df(<4 x double>, ptr, <4 x i64>, <4 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatterdiv2.di(ptr, <2 x i1>, <2 x i64>, <2 x i64>, i32 immarg)
declare <2 x i64> @llvm.x86.avx512.mask.gather3div2.di(<2 x i64>, ptr, <2 x i64>, <2 x i1>, i32 immarg)
declare void @llvm.x86.avx512.mask.scatterdiv4.di(ptr, <4 x i1>, <4 x i64>, <4 x i64>, i32 immarg)
declare <4 x i64> @llvm.x86.avx512.mask.gather3div4.di(<4 x i64>, ptr, <4 x i64>, <4 x i1>, i32 immarg)
declare <16 x i8> @llvm.x86.vgf2p8mulb.128(<16 x i8>, <16 x i8>)
declare <16 x i8> @llvm.x86.vgf2p8affineqb.128(<16 x i8>, <16 x i8>, i8 immarg)
declare <16 x i8> @llvm.x86.vgf2p8affineinvqb.128(<16 x i8>, <16 x i8>, i8 immarg)
declare <32 x i8> @llvm.x86.vgf2p8mulb.256(<32 x i8>, <32 x i8>)
declare <32 x i8> @llvm.x86.vgf2p8affineqb.256(<32 x i8>, <32 x i8>, i8 immarg)
declare <32 x i8> @llvm.x86.vgf2p8affineinvqb.256(<32 x i8>, <32 x i8>, i8 immarg)
declare <64 x i8> @llvm.x86.vgf2p8mulb.512(<64 x i8>, <64 x i8>)
declare <64 x i8> @llvm.x86.vgf2p8affineqb.512(<64 x i8>, <64 x i8>, i8 immarg)
declare <64 x i8> @llvm.x86.vgf2p8affineinvqb.512(<64 x i8>, <64 x i8>, i8 immarg)
declare <8 x float> @llvm.x86.avx.cmp.ps.256(<8 x float>, <8 x float>, i8 immarg)
declare <4 x double> @llvm.x86.avx.cmp.pd.256(<4 x double>, <4 x double>, i8 immarg)
declare <4 x float> @llvm.x86.sse.cmp.ps(<4 x float>, <4 x float>, i8 immarg)
declare <2 x double> @llvm.x86.sse2.cmp.pd(<2 x double>, <2 x double>, i8 immarg)
declare <16 x i8> @llvm.scmp.v16i8.v16i8(<16 x i8>, <16 x i8>)
declare <8 x i16> @llvm.scmp.v8i16.v8i16(<8 x i16>, <8 x i16>)
declare <4 x i32> @llvm.scmp.v4i32.v4i32(<4 x i32>, <4 x i32>)
declare <2 x i64> @llvm.scmp.v2i64.v2i64(<2 x i64>, <2 x i64>)
declare <8 x i32> @llvm.scmp.v8i32.v8i8(<8 x i8>, <8 x i8>)
declare <4 x i8> @llvm.scmp.v4i8.v4i64(<4 x i64>, <4 x i64>)
declare <8 x i16> @llvm.scmp.v8i16.v8i32(<8 x i32>, <8 x i32>)
declare <32 x i8> @llvm.scmp.v32i8.v32i8(<32 x i8>, <32 x i8>)
declare <16 x i8> @llvm.scmp.v16i8.v16i32(<16 x i32>, <16 x i32>)
declare <8 x i64> @llvm.scmp.v8i64.v8i64(<8 x i64>, <8 x i64>)
declare <4 x i2> @llvm.scmp.v4i2.v4i32(<4 x i32>, <4 x i32>)
declare <16 x i8> @llvm.ucmp.v16i8.v16i8(<16 x i8>, <16 x i8>)
declare <8 x i16> @llvm.ucmp.v8i16.v8i16(<8 x i16>, <8 x i16>)
declare <4 x i32> @llvm.ucmp.v4i32.v4i32(<4 x i32>, <4 x i32>)
declare <2 x i64> @llvm.ucmp.v2i64.v2i64(<2 x i64>, <2 x i64>)
declare <8 x i32> @llvm.ucmp.v8i32.v8i8(<8 x i8>, <8 x i8>)
declare <4 x i8> @llvm.ucmp.v4i8.v4i64(<4 x i64>, <4 x i64>)
declare <8 x i16> @llvm.ucmp.v8i16.v8i32(<8 x i32>, <8 x i32>)
declare <32 x i8> @llvm.ucmp.v32i8.v32i8(<32 x i8>, <32 x i8>)
declare <16 x i8> @llvm.ucmp.v16i8.v16i32(<16 x i32>, <16 x i32>)
declare <8 x i64> @llvm.ucmp.v8i64.v8i64(<8 x i64>, <8 x i64>)
declare <4 x i2> @llvm.ucmp.v4i2.v4i32(<4 x i32>, <4 x i32>)

attributes #0 = { nounwind "target-features"="+avx512f,+avx512bw,+avx512dq,+avx512vl,+gfni,+avx,+avx2" }
attributes #1 = { nounwind "target-features"="+avx" }
attributes #2 = { nounwind }
attributes #3 = { nounwind "target-features"="+avx2" }
