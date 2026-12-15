; ModuleID = 'f.cpp'
source_filename = "f.cpp"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%struct.DD = type { %struct.A1.base, [4 x i8], %struct.A2.base, i32, %struct.VB, %struct.VC }
%struct.A1.base = type <{ ptr, i32 }>
%struct.A2.base = type <{ ptr, i32 }>
%struct.VB = type { ptr, i64 }
%struct.VC = type { i32 }
%class.K = type { %union.anon, %struct.anon.0, %struct.anon.1, i32, i64, i8, i8, i8, [21 x i8], i32, i32, [24 x i8] }
%union.anon = type { i32 }
%struct.anon.0 = type { i32, i64 }
%struct.anon.1 = type { i32 }
%"struct.ns::v1::In" = type { i64 }
%struct.Loc = type { i32, [3 x i32] }

$_ZN2DDD1Ev = comdat any

$_Z2tfIiLi3EJlcEET_S0_PKcDpT1_ = comdat any

$_Z2vaIiEiT_z = comdat any

$_ZN2ns2v12InIlE2meIiEET_S4_l = comdat any

$_ZN2A1D1Ev = comdat any

$_ZN2A1D0Ev = comdat any

$_ZTv0_n24_N2A1D1Ev = comdat any

$_ZTv0_n24_N2A1D0Ev = comdat any

$_ZN2A2D1Ev = comdat any

$_ZN2A2D0Ev = comdat any

$_ZTv0_n24_N2A2D1Ev = comdat any

$_ZTv0_n24_N2A2D0Ev = comdat any

$_ZN2DDD0Ev = comdat any

$_ZThn16_N2DDD1Ev = comdat any

$_ZThn16_N2DDD0Ev = comdat any

$_ZTv0_n24_N2DDD1Ev = comdat any

$_ZTv0_n24_N2DDD0Ev = comdat any

$_ZTI2A1 = comdat any

$_ZTS2A1 = comdat any

$_ZTI2A2 = comdat any

$_ZTS2A2 = comdat any

$_ZTI2VC = comdat any

$_ZTS2VC = comdat any

@dd = local_unnamed_addr global %struct.DD { %struct.A1.base <{ ptr getelementptr inbounds nuw inrange(-32, 24) (i8, ptr @_ZTV2DD, i64 32), i32 0 }>, [4 x i8] zeroinitializer, %struct.A2.base <{ ptr getelementptr inbounds nuw inrange(-32, 16) (i8, ptr @_ZTV2DD, i64 88), i32 0 }>, i32 0, %struct.VB { ptr getelementptr inbounds nuw inrange(-24, 16) (i8, ptr @_ZTV2DD, i64 128), i64 0 }, %struct.VC zeroinitializer }, align 8, !dbg !0
@k = local_unnamed_addr global %class.K zeroinitializer, align 32, !dbg !117
@_ZN1K2stE = local_unnamed_addr global i32 9, align 4, !dbg !119
@in1 = global %"struct.ns::v1::In" zeroinitializer, align 8, !dbg !121
@arr = local_unnamed_addr global [3 x [4 x i32]] zeroinitializer, align 16, !dbg !123
@flex = local_unnamed_addr global [2 x i32] [i32 1, i32 2], align 4, !dbg !128
@fp = local_unnamed_addr global ptr null, align 8, !dbg !133
@e3 = local_unnamed_addr global i16 0, align 2, !dbg !138
@at = local_unnamed_addr global i32 0, align 4, !dbg !140
@i128 = local_unnamed_addr global i128 0, align 16, !dbg !143
@vec = local_unnamed_addr global <4 x float> zeroinitializer, align 16, !dbg !145
@_ZGR2rr_ = internal global i32 3, align 4
@rr = local_unnamed_addr constant ptr @_ZGR2rr_, align 8, !dbg !148
@pm = local_unnamed_addr global i64 -1, align 8, !dbg !151
@cd = local_unnamed_addr global { double, double } zeroinitializer, align 8, !dbg !190
@.str = private unnamed_addr constant [2 x i8] c"a\00", align 1, !dbg !193
@_ZTV2VB = unnamed_addr constant { [4 x ptr] } { [4 x ptr] [ptr null, ptr @_ZTI2VB, ptr @_ZN2VBD1Ev, ptr @_ZN2VBD0Ev] }, align 8, !dbg !197
@_ZTI2VB = constant { ptr, ptr } { ptr getelementptr inbounds (ptr, ptr @_ZTVN10__cxxabiv117__class_type_infoE, i64 2), ptr @_ZTS2VB }, align 8
@_ZTVN10__cxxabiv117__class_type_infoE = external global [0 x ptr]
@_ZTS2VB = constant [4 x i8] c"2VB\00", align 1
@_ZTV2DD = unnamed_addr constant { [7 x ptr], [6 x ptr], [5 x ptr] } { [7 x ptr] [ptr inttoptr (i64 48 to ptr), ptr inttoptr (i64 32 to ptr), ptr null, ptr @_ZTI2DD, ptr @_ZN2DDD1Ev, ptr @_ZN2DDD0Ev, ptr @_ZN2DD1qEv], [6 x ptr] [ptr inttoptr (i64 32 to ptr), ptr inttoptr (i64 16 to ptr), ptr inttoptr (i64 -16 to ptr), ptr @_ZTI2DD, ptr @_ZThn16_N2DDD1Ev, ptr @_ZThn16_N2DDD0Ev], [5 x ptr] [ptr inttoptr (i64 -32 to ptr), ptr inttoptr (i64 -32 to ptr), ptr @_ZTI2DD, ptr @_ZTv0_n24_N2DDD1Ev, ptr @_ZTv0_n24_N2DDD0Ev] }, align 8, !dbg !201
@_ZTT2DD = unnamed_addr constant [7 x ptr] [ptr getelementptr inbounds inrange(-32, 24) ({ [7 x ptr], [6 x ptr], [5 x ptr] }, ptr @_ZTV2DD, i32 0, i32 0, i32 4), ptr getelementptr inbounds inrange(-24, 16) ({ [5 x ptr], [5 x ptr] }, ptr @_ZTC2DD0_2A1, i32 0, i32 0, i32 3), ptr getelementptr inbounds inrange(-24, 16) ({ [5 x ptr], [5 x ptr] }, ptr @_ZTC2DD0_2A1, i32 0, i32 1, i32 3), ptr getelementptr inbounds inrange(-32, 16) ({ [6 x ptr], [5 x ptr] }, ptr @_ZTC2DD16_2A2, i32 0, i32 0, i32 4), ptr getelementptr inbounds inrange(-24, 16) ({ [6 x ptr], [5 x ptr] }, ptr @_ZTC2DD16_2A2, i32 0, i32 1, i32 3), ptr getelementptr inbounds inrange(-24, 16) ({ [7 x ptr], [6 x ptr], [5 x ptr] }, ptr @_ZTV2DD, i32 0, i32 2, i32 3), ptr getelementptr inbounds inrange(-32, 16) ({ [7 x ptr], [6 x ptr], [5 x ptr] }, ptr @_ZTV2DD, i32 0, i32 1, i32 4)], align 8
@_ZTC2DD0_2A1 = unnamed_addr constant { [5 x ptr], [5 x ptr] } { [5 x ptr] [ptr inttoptr (i64 32 to ptr), ptr null, ptr @_ZTI2A1, ptr @_ZN2A1D1Ev, ptr @_ZN2A1D0Ev], [5 x ptr] [ptr inttoptr (i64 -32 to ptr), ptr inttoptr (i64 -32 to ptr), ptr @_ZTI2A1, ptr @_ZTv0_n24_N2A1D1Ev, ptr @_ZTv0_n24_N2A1D0Ev] }, align 8
@_ZTI2A1 = linkonce_odr constant { ptr, ptr, i32, i32, ptr, i64 } { ptr getelementptr inbounds (ptr, ptr @_ZTVN10__cxxabiv121__vmi_class_type_infoE, i64 2), ptr @_ZTS2A1, i32 0, i32 1, ptr @_ZTI2VB, i64 -6141 }, comdat, align 8
@_ZTVN10__cxxabiv121__vmi_class_type_infoE = external global [0 x ptr]
@_ZTS2A1 = linkonce_odr constant [4 x i8] c"2A1\00", comdat, align 1
@_ZTC2DD16_2A2 = unnamed_addr constant { [6 x ptr], [5 x ptr] } { [6 x ptr] [ptr inttoptr (i64 32 to ptr), ptr inttoptr (i64 16 to ptr), ptr null, ptr @_ZTI2A2, ptr @_ZN2A2D1Ev, ptr @_ZN2A2D0Ev], [5 x ptr] [ptr inttoptr (i64 -16 to ptr), ptr inttoptr (i64 -16 to ptr), ptr @_ZTI2A2, ptr @_ZTv0_n24_N2A2D1Ev, ptr @_ZTv0_n24_N2A2D0Ev] }, align 8
@_ZTI2A2 = linkonce_odr constant { ptr, ptr, i32, i32, ptr, i64, ptr, i64 } { ptr getelementptr inbounds (ptr, ptr @_ZTVN10__cxxabiv121__vmi_class_type_infoE, i64 2), ptr @_ZTS2A2, i32 0, i32 2, ptr @_ZTI2VB, i64 -6141, ptr @_ZTI2VC, i64 -8191 }, comdat, align 8
@_ZTS2A2 = linkonce_odr constant [4 x i8] c"2A2\00", comdat, align 1
@_ZTI2VC = linkonce_odr constant { ptr, ptr } { ptr getelementptr inbounds (ptr, ptr @_ZTVN10__cxxabiv117__class_type_infoE, i64 2), ptr @_ZTS2VC }, comdat, align 8
@_ZTS2VC = linkonce_odr constant [4 x i8] c"2VC\00", comdat, align 1
@_ZTI2DD = constant { ptr, ptr, i32, i32, ptr, i64, ptr, i64, ptr, i64 } { ptr getelementptr inbounds (ptr, ptr @_ZTVN10__cxxabiv121__vmi_class_type_infoE, i64 2), ptr @_ZTS2DD, i32 2, i32 3, ptr @_ZTI2A1, i64 2, ptr @_ZTI2A2, i64 4096, ptr @_ZTI2VC, i64 -8189 }, align 8
@_ZTS2DD = constant [4 x i8] c"2DD\00", align 1
@llvm.global_ctors = appending global [0 x { i32, ptr, ptr }] zeroinitializer

@_ZN2VBD1Ev = unnamed_addr alias void (ptr), ptr @_ZN2VBD2Ev

; Function Attrs: mustprogress nofree norecurse nosync nounwind sspstrong willreturn memory(none) uwtable
define void @_ZN2VBD2Ev(ptr nonnull readnone align 8 captures(none) %0) unnamed_addr #0 align 2 !dbg !218 {
    #dbg_value(ptr poison, !220, !DIExpression(), !222)
  ret void, !dbg !223
}

; Function Attrs: mustprogress nounwind sspstrong uwtable
define void @_ZN2VBD0Ev(ptr noundef nonnull align 8 dereferenceable(16) %0) unnamed_addr #1 align 2 !dbg !224 {
    #dbg_value(ptr %0, !226, !DIExpression(), !227)
  tail call void @_ZN2VBD1Ev(ptr noundef nonnull align 8 dereferenceable(16) %0) #8, !dbg !228
  tail call void @_ZdlPvm(ptr noundef %0, i64 noundef 16) #9, !dbg !228
  ret void, !dbg !229
}

; Function Attrs: nobuiltin nounwind
declare void @_ZdlPvm(ptr noundef, i64 noundef) local_unnamed_addr #2

; Function Attrs: mustprogress nofree norecurse nosync nounwind sspstrong willreturn memory(none) uwtable
define void @_ZN2DD1qEv(ptr nonnull readnone align 8 captures(none) %0) unnamed_addr #0 align 2 !dbg !230 {
    #dbg_value(ptr poison, !232, !DIExpression(), !234)
  ret void, !dbg !235
}

; Function Attrs: inlinehint mustprogress nounwind sspstrong uwtable
define linkonce_odr void @_ZN2DDD1Ev(ptr noundef nonnull align 8 dereferenceable(32) %0) unnamed_addr #3 comdat align 2 !dbg !236 {
    #dbg_value(ptr %0, !239, !DIExpression(), !240)
  ret void, !dbg !241
}

; Function Attrs: mustprogress nounwind sspstrong uwtable
define noundef i32 @_Z3usei(i32 noundef %0) local_unnamed_addr #1 !dbg !242 {
    #dbg_value(i32 %0, !246, !DIExpression(), !247)
  %2 = tail call noundef i32 @_Z2tfIiLi3EJlcEET_S0_PKcDpT1_(i32 noundef %0, ptr noundef nonnull @.str, i64 noundef 1, i8 noundef signext 99), !dbg !248
  %3 = tail call noundef i32 (i32, ...) @_Z2vaIiEiT_z(i32 noundef %0, i32 noundef 2), !dbg !249
  %4 = tail call noundef i32 @_ZN2ns2v12InIlE2meIiEET_S4_l(ptr noundef nonnull align 8 dereferenceable(8) @in1, i32 noundef %0, i64 noundef 4), !dbg !250
  %5 = add i32 %2, 4, !dbg !251
  %6 = add i32 %5, %3, !dbg !252
  %7 = add i32 %6, %4, !dbg !253
  ret i32 %7, !dbg !254
}

; Function Attrs: mustprogress noinline nounwind sspstrong uwtable
define linkonce_odr noundef i32 @_Z2tfIiLi3EJlcEET_S0_PKcDpT1_(i32 noundef %0, ptr noundef %1, i64 noundef %2, i8 noundef signext %3) local_unnamed_addr #4 comdat !dbg !255 {
  %5 = alloca %struct.Loc, align 4, !DIAssignID !278
    #dbg_assign(i1 poison, !264, !DIExpression(), !278, ptr %5, !DIExpression(), !279)
    #dbg_value(i32 %0, !260, !DIExpression(), !279)
    #dbg_value(ptr %1, !261, !DIExpression(), !279)
    #dbg_value(i64 %2, !262, !DIExpression(), !279)
    #dbg_value(i8 %3, !263, !DIExpression(), !279)
  call void @llvm.lifetime.start.p0(i64 16, ptr nonnull %5) #8, !dbg !280
  store i32 %0, ptr %5, align 4, !dbg !281, !tbaa !282, !DIAssignID !287
    #dbg_assign(i32 %0, !264, !DIExpression(DW_OP_LLVM_fragment, 0, 32), !287, ptr %5, !DIExpression(), !279)
  %6 = getelementptr inbounds nuw i8, ptr %5, i64 4, !dbg !288
  call void @llvm.memset.p0.i64(ptr noundef nonnull align 4 dereferenceable(12) %6, i8 0, i64 12, i1 false), !dbg !288, !tbaa !289
  call void asm sideeffect "", "r,~{dirflag},~{fpsr},~{flags}"(ptr nonnull %5) #8, !dbg !290, !srcloc !291
  %7 = load i32, ptr %5, align 4, !dbg !292, !tbaa !282
  %8 = add i32 %7, 2, !dbg !293
  call void @llvm.lifetime.end.p0(i64 16, ptr nonnull %5) #8, !dbg !294
  ret i32 %8, !dbg !295
}

; Function Attrs: mustprogress noinline nounwind sspstrong uwtable
define linkonce_odr noundef i32 @_Z2vaIiEiT_z(i32 noundef %0, ...) local_unnamed_addr #4 comdat !dbg !296 {
    #dbg_value(i32 %0, !298, !DIExpression(), !300)
  tail call void asm sideeffect "", "~{dirflag},~{fpsr},~{flags}"() #8, !dbg !301, !srcloc !302
  ret i32 3, !dbg !303
}

; Function Attrs: mustprogress noinline nounwind sspstrong uwtable
define linkonce_odr noundef i32 @_ZN2ns2v12InIlE2meIiEET_S4_l(ptr noundef nonnull align 8 dereferenceable(8) %0, i32 noundef %1, i64 noundef %2) local_unnamed_addr #4 comdat align 2 !dbg !304 {
    #dbg_value(ptr %0, !311, !DIExpression(), !315)
    #dbg_value(i32 %1, !313, !DIExpression(), !315)
    #dbg_value(i64 %2, !314, !DIExpression(), !315)
  tail call void asm sideeffect "", "~{dirflag},~{fpsr},~{flags}"() #8, !dbg !316, !srcloc !317
  ret i32 %1, !dbg !318
}

; Function Attrs: inlinehint mustprogress nounwind sspstrong uwtable
define linkonce_odr void @_ZN2A1D1Ev(ptr noundef nonnull align 8 dereferenceable(12) %0) unnamed_addr #3 comdat align 2 !dbg !319 {
    #dbg_value(ptr %0, !325, !DIExpression(), !327)
  ret void, !dbg !328
}

; Function Attrs: inlinehint mustprogress nounwind sspstrong uwtable
define linkonce_odr void @_ZN2A1D0Ev(ptr noundef nonnull align 8 dereferenceable(12) %0) unnamed_addr #3 comdat align 2 !dbg !329 {
    #dbg_value(ptr %0, !331, !DIExpression(), !332)
  tail call void @_ZdlPvm(ptr noundef %0, i64 noundef 32) #9, !dbg !333
  ret void, !dbg !333
}

; Function Attrs: inlinehint nounwind sspstrong uwtable
define linkonce_odr void @_ZTv0_n24_N2A1D1Ev(ptr noundef %0) unnamed_addr #5 comdat align 2 !dbg !334 {
  ret void, !dbg !337
}

; Function Attrs: inlinehint nounwind sspstrong uwtable
define linkonce_odr void @_ZTv0_n24_N2A1D0Ev(ptr noundef %0) unnamed_addr #5 comdat align 2 !dbg !338 {
  %2 = load ptr, ptr %0, align 8, !dbg !339, !tbaa !340
  %3 = getelementptr inbounds i8, ptr %2, i64 -24, !dbg !339
  %4 = load i64, ptr %3, align 8, !dbg !339
  %5 = getelementptr inbounds i8, ptr %0, i64 %4, !dbg !339
    #dbg_value(ptr %5, !331, !DIExpression(), !342)
  tail call void @_ZdlPvm(ptr noundef nonnull align 8 dereferenceable(12) %5, i64 noundef 32) #9, !dbg !344
  ret void, !dbg !339
}

; Function Attrs: inlinehint mustprogress nounwind sspstrong uwtable
define linkonce_odr void @_ZN2A2D1Ev(ptr noundef nonnull align 8 dereferenceable(12) %0) unnamed_addr #3 comdat align 2 !dbg !345 {
    #dbg_value(ptr %0, !351, !DIExpression(), !353)
  ret void, !dbg !354
}

; Function Attrs: inlinehint mustprogress nounwind sspstrong uwtable
define linkonce_odr void @_ZN2A2D0Ev(ptr noundef nonnull align 8 dereferenceable(12) %0) unnamed_addr #3 comdat align 2 !dbg !355 {
    #dbg_value(ptr %0, !357, !DIExpression(), !358)
  tail call void @_ZdlPvm(ptr noundef %0, i64 noundef 40) #9, !dbg !359
  ret void, !dbg !359
}

; Function Attrs: inlinehint nounwind sspstrong uwtable
define linkonce_odr void @_ZTv0_n24_N2A2D1Ev(ptr noundef %0) unnamed_addr #5 comdat align 2 !dbg !360 {
  ret void, !dbg !361
}

; Function Attrs: inlinehint nounwind sspstrong uwtable
define linkonce_odr void @_ZTv0_n24_N2A2D0Ev(ptr noundef %0) unnamed_addr #5 comdat align 2 !dbg !362 {
  %2 = load ptr, ptr %0, align 8, !dbg !363, !tbaa !340
  %3 = getelementptr inbounds i8, ptr %2, i64 -24, !dbg !363
  %4 = load i64, ptr %3, align 8, !dbg !363
  %5 = getelementptr inbounds i8, ptr %0, i64 %4, !dbg !363
    #dbg_value(ptr %5, !357, !DIExpression(), !364)
  tail call void @_ZdlPvm(ptr noundef nonnull align 8 dereferenceable(12) %5, i64 noundef 40) #9, !dbg !366
  ret void, !dbg !363
}

; Function Attrs: inlinehint mustprogress nounwind sspstrong uwtable
define linkonce_odr void @_ZN2DDD0Ev(ptr noundef nonnull align 8 dereferenceable(32) %0) unnamed_addr #3 comdat align 2 !dbg !367 {
    #dbg_value(ptr %0, !369, !DIExpression(), !370)
  tail call void @_ZdlPvm(ptr noundef %0, i64 noundef 56) #9, !dbg !371
  ret void, !dbg !371
}

; Function Attrs: inlinehint nounwind sspstrong uwtable
define linkonce_odr void @_ZThn16_N2DDD1Ev(ptr noundef %0) unnamed_addr #5 comdat align 2 !dbg !372 {
  ret void, !dbg !373
}

; Function Attrs: inlinehint nounwind sspstrong uwtable
define linkonce_odr void @_ZThn16_N2DDD0Ev(ptr noundef %0) unnamed_addr #5 comdat align 2 !dbg !374 {
  %2 = getelementptr inbounds i8, ptr %0, i64 -16, !dbg !375
    #dbg_value(ptr %2, !369, !DIExpression(), !376)
  tail call void @_ZdlPvm(ptr noundef nonnull align 8 dereferenceable(32) %2, i64 noundef 56) #9, !dbg !378
  ret void, !dbg !375
}

; Function Attrs: inlinehint nounwind sspstrong uwtable
define linkonce_odr void @_ZTv0_n24_N2DDD1Ev(ptr noundef %0) unnamed_addr #5 comdat align 2 !dbg !379 {
  ret void, !dbg !380
}

; Function Attrs: inlinehint nounwind sspstrong uwtable
define linkonce_odr void @_ZTv0_n24_N2DDD0Ev(ptr noundef %0) unnamed_addr #5 comdat align 2 !dbg !381 {
  %2 = load ptr, ptr %0, align 8, !dbg !382, !tbaa !340
  %3 = getelementptr inbounds i8, ptr %2, i64 -24, !dbg !382
  %4 = load i64, ptr %3, align 8, !dbg !382
  %5 = getelementptr inbounds i8, ptr %0, i64 %4, !dbg !382
    #dbg_value(ptr %5, !369, !DIExpression(), !383)
  tail call void @_ZdlPvm(ptr noundef nonnull align 8 dereferenceable(32) %5, i64 noundef 56) #9, !dbg !385
  ret void, !dbg !382
}

; Function Attrs: mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.start.p0(i64 immarg, ptr captures(none)) #6

; Function Attrs: mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.end.p0(i64 immarg, ptr captures(none)) #6

; Function Attrs: nocallback nofree nounwind willreturn memory(argmem: write)
declare void @llvm.memset.p0.i64(ptr writeonly captures(none), i8, i64, i1 immarg) #7

attributes #0 = { mustprogress nofree norecurse nosync nounwind sspstrong willreturn memory(none) uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="4" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" "zero-call-used-regs"="used-gpr" }
attributes #1 = { mustprogress nounwind sspstrong uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="4" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" "zero-call-used-regs"="used-gpr" }
attributes #2 = { nobuiltin nounwind "frame-pointer"="all" "no-trapping-math"="true" "stack-protector-buffer-size"="4" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" "zero-call-used-regs"="used-gpr" }
attributes #3 = { inlinehint mustprogress nounwind sspstrong uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="4" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" "zero-call-used-regs"="used-gpr" }
attributes #4 = { mustprogress noinline nounwind sspstrong uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="4" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" "zero-call-used-regs"="used-gpr" }
attributes #5 = { inlinehint nounwind sspstrong uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="4" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" "zero-call-used-regs"="used-gpr" }
attributes #6 = { mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }
attributes #7 = { nocallback nofree nounwind willreturn memory(argmem: write) }
attributes #8 = { nounwind }
attributes #9 = { builtin nounwind }

!llvm.dbg.cu = !{!2}
!llvm.module.flags = !{!210, !211, !212, !213, !214, !215, !216}

!0 = !DIGlobalVariableExpression(var: !1, expr: !DIExpression())
!1 = distinct !DIGlobalVariable(name: "dd", scope: !2, file: !3, line: 11, type: !154, isLocal: false, isDefinition: true)
!2 = distinct !DICompileUnit(language: DW_LANG_C_plus_plus_14, file: !3, producer: "clang version 21.1.8", isOptimized: true, runtimeVersion: 0, emissionKind: FullDebug, enums: !4, retainedTypes: !13, globals: !116, splitDebugInlining: false, nameTableKind: None)
!3 = !DIFile(filename: "f.cpp", directory: "/src")
!4 = !{!5, !9}
!5 = !DICompositeType(tag: DW_TAG_enumeration_type, name: "U8", file: !3, line: 1, baseType: !6, size: 8, flags: DIFlagEnumClass, elements: !7, identifier: "_ZTS2U8")
!6 = !DIBasicType(name: "unsigned char", size: 8, encoding: DW_ATE_unsigned_char)
!7 = !{!8}
!8 = !DIEnumerator(name: "A", value: 200, isUnsigned: true)
!9 = !DICompositeType(tag: DW_TAG_enumeration_type, name: "E3", file: !3, line: 11, baseType: !10, size: 16, elements: !11, identifier: "_ZTS2E3")
!10 = !DIBasicType(name: "short", size: 16, encoding: DW_ATE_signed)
!11 = !{!12}
!12 = !DIEnumerator(name: "Q1", value: -1)
!13 = !{!14, !92}
!14 = distinct !DICompositeType(tag: DW_TAG_class_type, name: "K", file: !3, line: 3, size: 768, flags: DIFlagTypePassByValue, elements: !15, identifier: "_ZTS1K")
!15 = !{!16, !19, !21, !24, !27, !28, !31, !34, !37, !39, !42, !45, !48, !49, !50, !56, !59, !69, !75, !79, !81, !83, !85, !87, !88, !90, !91}
!16 = !DIDerivedType(tag: DW_TAG_variable, name: "i", scope: !14, file: !3, line: 4, baseType: !17, flags: DIFlagPublic | DIFlagStaticMember, extraData: i32 4)
!17 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !18)
!18 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed)
!19 = !DIDerivedType(tag: DW_TAG_variable, name: "uc", scope: !14, file: !3, line: 4, baseType: !20, flags: DIFlagPublic | DIFlagStaticMember, extraData: i8 -56)
!20 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !6)
!21 = !DIDerivedType(tag: DW_TAG_variable, name: "sc", scope: !14, file: !3, line: 4, baseType: !22, flags: DIFlagPublic | DIFlagStaticMember, extraData: i8 -56)
!22 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !23)
!23 = !DIBasicType(name: "signed char", size: 8, encoding: DW_ATE_signed_char)
!24 = !DIDerivedType(tag: DW_TAG_variable, name: "b", scope: !14, file: !3, line: 4, baseType: !25, flags: DIFlagPublic | DIFlagStaticMember, extraData: i1 true)
!25 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !26)
!26 = !DIBasicType(name: "bool", size: 8, encoding: DW_ATE_boolean)
!27 = !DIDerivedType(tag: DW_TAG_variable, name: "nb", scope: !14, file: !3, line: 4, baseType: !25, flags: DIFlagPublic | DIFlagStaticMember, extraData: i1 false)
!28 = !DIDerivedType(tag: DW_TAG_variable, name: "d", scope: !14, file: !3, line: 4, baseType: !29, flags: DIFlagPublic | DIFlagStaticMember, extraData: double -1.500000e+00)
!29 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !30)
!30 = !DIBasicType(name: "double", size: 64, encoding: DW_ATE_float)
!31 = !DIDerivedType(tag: DW_TAG_variable, name: "f", scope: !14, file: !3, line: 4, baseType: !32, flags: DIFlagPublic | DIFlagStaticMember, extraData: float 2.000000e+00)
!32 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !33)
!33 = !DIBasicType(name: "float", size: 32, encoding: DW_ATE_float)
!34 = !DIDerivedType(tag: DW_TAG_variable, name: "ld", scope: !14, file: !3, line: 4, baseType: !35, flags: DIFlagPublic | DIFlagStaticMember, extraData: x86_fp80 0xK3FFF8000000000000000)
!35 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !36)
!36 = !DIBasicType(name: "long double", size: 128, encoding: DW_ATE_float)
!37 = !DIDerivedType(tag: DW_TAG_variable, name: "e", scope: !14, file: !3, line: 5, baseType: !38, flags: DIFlagPublic | DIFlagStaticMember, extraData: i8 -56)
!38 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !5)
!39 = !DIDerivedType(tag: DW_TAG_variable, name: "ll", scope: !14, file: !3, line: 5, baseType: !40, flags: DIFlagPublic | DIFlagStaticMember, extraData: i64 -4611686018427387904)
!40 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !41)
!41 = !DIBasicType(name: "long long", size: 64, encoding: DW_ATE_signed)
!42 = !DIDerivedType(tag: DW_TAG_variable, name: "ul", scope: !14, file: !3, line: 5, baseType: !43, flags: DIFlagPublic | DIFlagStaticMember, extraData: i64 -1)
!43 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !44)
!44 = !DIBasicType(name: "unsigned long", size: 64, encoding: DW_ATE_unsigned)
!45 = !DIDerivedType(tag: DW_TAG_variable, name: "w", scope: !14, file: !3, line: 5, baseType: !46, flags: DIFlagPublic | DIFlagStaticMember, extraData: i128 -5)
!46 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !47)
!47 = !DIBasicType(name: "__int128", size: 128, encoding: DW_ATE_signed)
!48 = !DIDerivedType(tag: DW_TAG_variable, name: "nodef", scope: !14, file: !3, line: 5, baseType: !17, flags: DIFlagPublic | DIFlagStaticMember)
!49 = !DIDerivedType(tag: DW_TAG_variable, name: "st", scope: !14, file: !3, line: 5, baseType: !18, flags: DIFlagPublic | DIFlagStaticMember)
!50 = !DIDerivedType(tag: DW_TAG_variable, name: "str", scope: !14, file: !3, line: 5, baseType: !51, flags: DIFlagPublic | DIFlagStaticMember)
!51 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !52)
!52 = !DICompositeType(tag: DW_TAG_array_type, baseType: !53, size: 32, elements: !54)
!53 = !DIBasicType(name: "char", size: 8, encoding: DW_ATE_signed_char)
!54 = !{!55}
!55 = !DISubrange(count: 4)
!56 = !DIDerivedType(tag: DW_TAG_variable, name: "c16", scope: !14, file: !3, line: 5, baseType: !57, flags: DIFlagPublic | DIFlagStaticMember, extraData: i16 -1)
!57 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !58)
!58 = !DIBasicType(name: "char16_t", size: 16, encoding: DW_ATE_UTF)
!59 = !DIDerivedType(tag: DW_TAG_member, scope: !14, file: !3, line: 6, baseType: !60, size: 32, flags: DIFlagPublic)
!60 = distinct !DICompositeType(tag: DW_TAG_union_type, scope: !14, file: !3, line: 6, size: 32, flags: DIFlagPublic | DIFlagExportSymbols | DIFlagTypePassByValue, elements: !61, identifier: "_ZTSN1KUt_E")
!61 = !{!62, !63, !64}
!62 = !DIDerivedType(tag: DW_TAG_member, name: "x", scope: !60, file: !3, line: 6, baseType: !18, size: 32)
!63 = !DIDerivedType(tag: DW_TAG_member, name: "y", scope: !60, file: !3, line: 6, baseType: !33, size: 32)
!64 = !DIDerivedType(tag: DW_TAG_member, scope: !60, file: !3, line: 6, baseType: !65, size: 32)
!65 = distinct !DICompositeType(tag: DW_TAG_structure_type, scope: !60, file: !3, line: 6, size: 32, flags: DIFlagExportSymbols | DIFlagTypePassByValue, elements: !66, identifier: "_ZTSN1KUt_Ut_E")
!66 = !{!67, !68}
!67 = !DIDerivedType(tag: DW_TAG_member, name: "s8", scope: !65, file: !3, line: 6, baseType: !10, size: 16)
!68 = !DIDerivedType(tag: DW_TAG_member, name: "t8", scope: !65, file: !3, line: 6, baseType: !10, size: 16, offset: 16)
!69 = !DIDerivedType(tag: DW_TAG_member, scope: !14, file: !3, line: 6, baseType: !70, size: 128, offset: 64, flags: DIFlagPublic)
!70 = distinct !DICompositeType(tag: DW_TAG_structure_type, scope: !14, file: !3, line: 6, size: 128, flags: DIFlagPublic | DIFlagExportSymbols | DIFlagTypePassByValue, elements: !71, identifier: "_ZTSN1KUt0_E")
!71 = !{!72, !73}
!72 = !DIDerivedType(tag: DW_TAG_member, name: "z1", scope: !70, file: !3, line: 6, baseType: !18, size: 32)
!73 = !DIDerivedType(tag: DW_TAG_member, name: "z2", scope: !70, file: !3, line: 6, baseType: !74, size: 64, offset: 64)
!74 = !DIBasicType(name: "long", size: 64, encoding: DW_ATE_signed)
!75 = !DIDerivedType(tag: DW_TAG_member, name: "nm", scope: !14, file: !3, line: 6, baseType: !76, size: 32, offset: 192, flags: DIFlagPublic)
!76 = distinct !DICompositeType(tag: DW_TAG_structure_type, scope: !14, file: !3, line: 6, size: 32, flags: DIFlagPublic | DIFlagTypePassByValue, elements: !77, identifier: "_ZTSN1KUt1_E")
!77 = !{!78}
!78 = !DIDerivedType(tag: DW_TAG_member, name: "named", scope: !76, file: !3, line: 6, baseType: !18, size: 32)
!79 = !DIDerivedType(tag: DW_TAG_member, name: "p", scope: !14, file: !3, line: 6, baseType: !80, size: 32, offset: 224, flags: DIFlagPublic)
!80 = !DIDerivedType(tag: DW_TAG_typedef, name: "priv_t", scope: !14, file: !3, line: 3, baseType: !18)
!81 = !DIDerivedType(tag: DW_TAG_member, name: "q", scope: !14, file: !3, line: 6, baseType: !82, size: 64, offset: 256, flags: DIFlagPublic)
!82 = !DIDerivedType(tag: DW_TAG_typedef, name: "pub_t", scope: !14, file: !3, line: 3, baseType: !74, flags: DIFlagPublic)
!83 = !DIDerivedType(tag: DW_TAG_member, name: "r", scope: !14, file: !3, line: 6, baseType: !84, size: 8, offset: 320, flags: DIFlagPublic)
!84 = !DIDerivedType(tag: DW_TAG_typedef, name: "prot_t", scope: !14, file: !3, line: 3, baseType: !5, flags: DIFlagProtected)
!85 = !DIDerivedType(tag: DW_TAG_member, name: "s", scope: !14, file: !3, line: 6, baseType: !86, size: 8, offset: 328, flags: DIFlagPublic)
!86 = !DIDerivedType(tag: DW_TAG_typedef, name: "al", scope: !14, file: !3, line: 3, baseType: !53, flags: DIFlagPublic)
!87 = !DIDerivedType(tag: DW_TAG_member, name: "bf", scope: !14, file: !3, line: 6, baseType: !18, size: 3, offset: 336, flags: DIFlagPublic | DIFlagBitField, extraData: i64 336)
!88 = !DIDerivedType(tag: DW_TAG_member, name: "bg", scope: !14, file: !3, line: 6, baseType: !89, size: 5, offset: 339, flags: DIFlagPublic | DIFlagBitField, extraData: i64 336)
!89 = !DIBasicType(name: "unsigned int", size: 32, encoding: DW_ATE_unsigned)
!90 = !DIDerivedType(tag: DW_TAG_member, name: "alg", scope: !14, file: !3, line: 6, baseType: !18, size: 32, align: 256, offset: 512, flags: DIFlagPublic)
!91 = !DIDerivedType(tag: DW_TAG_member, name: "mu", scope: !14, file: !3, line: 6, baseType: !18, size: 32, offset: 544, flags: DIFlagPublic)
!92 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "In<long>", scope: !93, file: !3, line: 9, size: 64, flags: DIFlagTypePassByReference | DIFlagNonTrivial, elements: !95, templateParams: !114, identifier: "_ZTSN2ns2v12InIlEE")
!93 = !DINamespace(name: "v1", scope: !94, exportSymbols: true)
!94 = !DINamespace(name: "ns", scope: null)
!95 = !{!96, !97, !101, !104, !105, !110}
!96 = !DIDerivedType(tag: DW_TAG_member, name: "q", scope: !92, file: !3, line: 9, baseType: !74, size: 64)
!97 = !DISubprogram(name: "In", scope: !92, file: !3, line: 10, type: !98, scopeLine: 10, flags: DIFlagPrototyped, spFlags: DISPFlagOptimized)
!98 = !DISubroutineType(types: !99)
!99 = !{null, !100}
!100 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !92, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!101 = !DISubprogram(name: "In", scope: !92, file: !3, line: 9, type: !102, scopeLine: 9, flags: DIFlagExplicit | DIFlagPrototyped, spFlags: DISPFlagOptimized)
!102 = !DISubroutineType(types: !103)
!103 = !{null, !100, !18}
!104 = !DISubprogram(name: "~In", scope: !92, file: !3, line: 10, type: !98, scopeLine: 10, flags: DIFlagPrototyped, spFlags: DISPFlagOptimized)
!105 = !DISubprogram(name: "In", scope: !92, file: !3, line: 9, type: !106, scopeLine: 9, flags: DIFlagPrototyped, spFlags: DISPFlagOptimized | DISPFlagDeleted)
!106 = !DISubroutineType(types: !107)
!107 = !{null, !100, !108}
!108 = !DIDerivedType(tag: DW_TAG_reference_type, baseType: !109, size: 64)
!109 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !92)
!110 = !DISubprogram(name: "operator int", linkageName: "_ZNK2ns2v12InIlEcviEv", scope: !92, file: !3, line: 9, type: !111, scopeLine: 9, flags: DIFlagPrototyped, spFlags: DISPFlagOptimized)
!111 = !DISubroutineType(types: !112)
!112 = !{!18, !113}
!113 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !109, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!114 = !{!115}
!115 = !DITemplateTypeParameter(name: "Q", type: !74)
!116 = !{!0, !117, !119, !121, !123, !128, !133, !138, !140, !143, !145, !148, !151, !190, !193, !197, !201, !204, !207}
!117 = !DIGlobalVariableExpression(var: !118, expr: !DIExpression())
!118 = distinct !DIGlobalVariable(name: "k", scope: !2, file: !3, line: 11, type: !14, isLocal: false, isDefinition: true)
!119 = !DIGlobalVariableExpression(var: !120, expr: !DIExpression())
!120 = distinct !DIGlobalVariable(name: "st", linkageName: "_ZN1K2stE", scope: !2, file: !3, line: 11, type: !18, isLocal: false, isDefinition: true, declaration: !49)
!121 = !DIGlobalVariableExpression(var: !122, expr: !DIExpression())
!122 = distinct !DIGlobalVariable(name: "in1", scope: !2, file: !3, line: 11, type: !92, isLocal: false, isDefinition: true)
!123 = !DIGlobalVariableExpression(var: !124, expr: !DIExpression())
!124 = distinct !DIGlobalVariable(name: "arr", scope: !2, file: !3, line: 11, type: !125, isLocal: false, isDefinition: true)
!125 = !DICompositeType(tag: DW_TAG_array_type, baseType: !18, size: 384, elements: !126)
!126 = !{!127, !55}
!127 = !DISubrange(count: 3)
!128 = !DIGlobalVariableExpression(var: !129, expr: !DIExpression())
!129 = distinct !DIGlobalVariable(name: "flex", scope: !2, file: !3, line: 11, type: !130, isLocal: false, isDefinition: true)
!130 = !DICompositeType(tag: DW_TAG_array_type, baseType: !18, size: 64, elements: !131)
!131 = !{!132}
!132 = !DISubrange(count: 2)
!133 = !DIGlobalVariableExpression(var: !134, expr: !DIExpression())
!134 = distinct !DIGlobalVariable(name: "fp", scope: !2, file: !3, line: 11, type: !135, isLocal: false, isDefinition: true)
!135 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !136, size: 64)
!136 = !DISubroutineType(types: !137)
!137 = !{!18, !18, null}
!138 = !DIGlobalVariableExpression(var: !139, expr: !DIExpression())
!139 = distinct !DIGlobalVariable(name: "e3", scope: !2, file: !3, line: 11, type: !9, isLocal: false, isDefinition: true)
!140 = !DIGlobalVariableExpression(var: !141, expr: !DIExpression())
!141 = distinct !DIGlobalVariable(name: "at", scope: !2, file: !3, line: 11, type: !142, isLocal: false, isDefinition: true)
!142 = !DIDerivedType(tag: DW_TAG_atomic_type, baseType: !18)
!143 = !DIGlobalVariableExpression(var: !144, expr: !DIExpression())
!144 = distinct !DIGlobalVariable(name: "i128", scope: !2, file: !3, line: 11, type: !47, isLocal: false, isDefinition: true)
!145 = !DIGlobalVariableExpression(var: !146, expr: !DIExpression())
!146 = distinct !DIGlobalVariable(name: "vec", scope: !2, file: !3, line: 11, type: !147, isLocal: false, isDefinition: true)
!147 = !DICompositeType(tag: DW_TAG_array_type, baseType: !33, size: 128, flags: DIFlagVector, elements: !54)
!148 = !DIGlobalVariableExpression(var: !149, expr: !DIExpression())
!149 = distinct !DIGlobalVariable(name: "rr", scope: !2, file: !3, line: 11, type: !150, isLocal: false, isDefinition: true)
!150 = !DIDerivedType(tag: DW_TAG_rvalue_reference_type, baseType: !18, size: 64)
!151 = !DIGlobalVariableExpression(var: !152, expr: !DIExpression())
!152 = distinct !DIGlobalVariable(name: "pm", scope: !2, file: !3, line: 11, type: !153, isLocal: false, isDefinition: true)
!153 = !DIDerivedType(tag: DW_TAG_ptr_to_member_type, baseType: !18, size: 64, extraData: !154)
!154 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "DD", file: !3, line: 2, size: 448, flags: DIFlagTypePassByReference | DIFlagNonTrivial, elements: !155, vtableHolder: !157)
!155 = !{!156, !174, !184, !185, !186}
!156 = !DIDerivedType(tag: DW_TAG_inheritance, scope: !154, baseType: !157, extraData: i32 0)
!157 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "A1", file: !3, line: 2, size: 256, flags: DIFlagTypePassByReference | DIFlagNonTrivial, elements: !158, vtableHolder: !157, identifier: "_ZTS2A1")
!158 = !{!159, !172, !173}
!159 = !DIDerivedType(tag: DW_TAG_inheritance, scope: !157, baseType: !160, offset: 24, flags: DIFlagVirtual, extraData: i32 0)
!160 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "VB", file: !3, line: 2, size: 128, flags: DIFlagTypePassByReference | DIFlagNonTrivial, elements: !161, vtableHolder: !160)
!161 = !{!162, !167, !168}
!162 = !DIDerivedType(tag: DW_TAG_member, name: "_vptr$VB", scope: !3, file: !3, baseType: !163, size: 64, flags: DIFlagArtificial)
!163 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !164, size: 64)
!164 = !DIDerivedType(tag: DW_TAG_pointer_type, name: "__vtbl_ptr_type", baseType: !165, size: 64)
!165 = !DISubroutineType(types: !166)
!166 = !{!18}
!167 = !DIDerivedType(tag: DW_TAG_member, name: "v", scope: !160, file: !3, line: 2, baseType: !74, size: 64, offset: 64)
!168 = !DISubprogram(name: "~VB", scope: !160, file: !3, line: 2, type: !169, scopeLine: 2, containingType: !160, virtualIndex: 0, flags: DIFlagPrototyped, spFlags: DISPFlagVirtual | DISPFlagOptimized)
!169 = !DISubroutineType(types: !170)
!170 = !{null, !171}
!171 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !160, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!172 = !DIDerivedType(tag: DW_TAG_member, name: "_vptr$A1", scope: !3, file: !3, baseType: !163, size: 64, flags: DIFlagArtificial)
!173 = !DIDerivedType(tag: DW_TAG_member, name: "a", scope: !157, file: !3, line: 2, baseType: !18, size: 32, offset: 64)
!174 = !DIDerivedType(tag: DW_TAG_inheritance, scope: !154, baseType: !175, offset: 128, flags: DIFlagPrivate, extraData: i32 0)
!175 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "A2", file: !3, line: 2, size: 320, flags: DIFlagTypePassByReference | DIFlagNonTrivial, elements: !176, vtableHolder: !175, identifier: "_ZTS2A2")
!176 = !{!177, !178, !182, !183}
!177 = !DIDerivedType(tag: DW_TAG_inheritance, scope: !175, baseType: !160, offset: 24, flags: DIFlagVirtual, extraData: i32 0)
!178 = !DIDerivedType(tag: DW_TAG_inheritance, scope: !175, baseType: !179, offset: 32, flags: DIFlagProtected | DIFlagVirtual, extraData: i32 0)
!179 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "VC", file: !3, line: 2, size: 32, flags: DIFlagTypePassByValue, elements: !180, identifier: "_ZTS2VC")
!180 = !{!181}
!181 = !DIDerivedType(tag: DW_TAG_member, name: "c", scope: !179, file: !3, line: 2, baseType: !18, size: 32)
!182 = !DIDerivedType(tag: DW_TAG_member, name: "_vptr$A2", scope: !3, file: !3, baseType: !163, size: 64, flags: DIFlagArtificial)
!183 = !DIDerivedType(tag: DW_TAG_member, name: "b", scope: !175, file: !3, line: 2, baseType: !18, size: 32, offset: 64)
!184 = !DIDerivedType(tag: DW_TAG_inheritance, scope: !154, baseType: !179, offset: 32, flags: DIFlagVirtual, extraData: i32 0)
!185 = !DIDerivedType(tag: DW_TAG_member, name: "d", scope: !154, file: !3, line: 2, baseType: !18, size: 32, offset: 224)
!186 = !DISubprogram(name: "q", linkageName: "_ZN2DD1qEv", scope: !154, file: !3, line: 2, type: !187, scopeLine: 2, containingType: !154, virtualIndex: 2, flags: DIFlagPrototyped, spFlags: DISPFlagVirtual | DISPFlagOptimized)
!187 = !DISubroutineType(types: !188)
!188 = !{null, !189}
!189 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !154, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!190 = !DIGlobalVariableExpression(var: !191, expr: !DIExpression())
!191 = distinct !DIGlobalVariable(name: "cd", scope: !2, file: !3, line: 11, type: !192, isLocal: false, isDefinition: true)
!192 = !DIBasicType(name: "complex", size: 128, encoding: DW_ATE_complex_float)
!193 = !DIGlobalVariableExpression(var: !194, expr: !DIExpression())
!194 = distinct !DIGlobalVariable(scope: null, file: !3, line: 12, type: !195, isLocal: true, isDefinition: true)
!195 = !DICompositeType(tag: DW_TAG_array_type, baseType: !196, size: 16, elements: !131)
!196 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !53)
!197 = !DIGlobalVariableExpression(var: !198, expr: !DIExpression())
!198 = distinct !DIGlobalVariable(name: "_vtable$", linkageName: "_ZTV2VB", scope: !2, file: !3, type: !199, isLocal: false, isDefinition: true, declaration: !200, align: 64)
!199 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: null, size: 64)
!200 = !DIDerivedType(tag: DW_TAG_variable, name: "_vtable$", scope: !160, file: !3, baseType: !199, flags: DIFlagPrivate | DIFlagArtificial | DIFlagStaticMember)
!201 = !DIGlobalVariableExpression(var: !202, expr: !DIExpression())
!202 = distinct !DIGlobalVariable(name: "_vtable$", linkageName: "_ZTV2DD", scope: !2, file: !3, type: !199, isLocal: false, isDefinition: true, declaration: !203, align: 64)
!203 = !DIDerivedType(tag: DW_TAG_variable, name: "_vtable$", scope: !154, file: !3, baseType: !199, flags: DIFlagPrivate | DIFlagArtificial | DIFlagStaticMember)
!204 = !DIGlobalVariableExpression(var: !205, expr: !DIExpression())
!205 = distinct !DIGlobalVariable(name: "_vtable$", linkageName: "_ZTV2A1", scope: !2, file: !3, type: !199, isLocal: false, isDefinition: true, declaration: !206, align: 64)
!206 = !DIDerivedType(tag: DW_TAG_variable, name: "_vtable$", scope: !157, file: !3, baseType: !199, flags: DIFlagPrivate | DIFlagArtificial | DIFlagStaticMember)
!207 = !DIGlobalVariableExpression(var: !208, expr: !DIExpression())
!208 = distinct !DIGlobalVariable(name: "_vtable$", linkageName: "_ZTV2A2", scope: !2, file: !3, type: !199, isLocal: false, isDefinition: true, declaration: !209, align: 64)
!209 = !DIDerivedType(tag: DW_TAG_variable, name: "_vtable$", scope: !175, file: !3, baseType: !199, flags: DIFlagPrivate | DIFlagArtificial | DIFlagStaticMember)
!210 = !{i32 7, !"Dwarf Version", i32 5}
!211 = !{i32 2, !"Debug Info Version", i32 3}
!212 = !{i32 1, !"wchar_size", i32 4}
!213 = !{i32 8, !"PIC Level", i32 2}
!214 = !{i32 7, !"uwtable", i32 2}
!215 = !{i32 7, !"frame-pointer", i32 2}
!216 = !{i32 7, !"debug-info-assignment-tracking", i1 true}
!217 = !{!"clang version 21.1.8"}
!218 = distinct !DISubprogram(name: "~VB", linkageName: "_ZN2VBD2Ev", scope: !160, file: !3, line: 11, type: !169, scopeLine: 11, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, declaration: !168, retainedNodes: !219)
!219 = !{!220}
!220 = !DILocalVariable(name: "this", arg: 1, scope: !218, type: !221, flags: DIFlagArtificial | DIFlagObjectPointer)
!221 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !160, size: 64)
!222 = !DILocation(line: 0, scope: !218)
!223 = !DILocation(line: 11, column: 12, scope: !218)
!224 = distinct !DISubprogram(name: "~VB", linkageName: "_ZN2VBD0Ev", scope: !160, file: !3, line: 11, type: !169, scopeLine: 11, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, declaration: !168, retainedNodes: !225)
!225 = !{!226}
!226 = !DILocalVariable(name: "this", arg: 1, scope: !224, type: !221, flags: DIFlagArtificial | DIFlagObjectPointer)
!227 = !DILocation(line: 0, scope: !224)
!228 = !DILocation(line: 11, column: 11, scope: !224)
!229 = !DILocation(line: 11, column: 12, scope: !224)
!230 = distinct !DISubprogram(name: "q", linkageName: "_ZN2DD1qEv", scope: !154, file: !3, line: 11, type: !187, scopeLine: 11, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, declaration: !186, retainedNodes: !231)
!231 = !{!232}
!232 = !DILocalVariable(name: "this", arg: 1, scope: !230, type: !233, flags: DIFlagArtificial | DIFlagObjectPointer)
!233 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !154, size: 64)
!234 = !DILocation(line: 0, scope: !230)
!235 = !DILocation(line: 11, column: 28, scope: !230)
!236 = distinct !DISubprogram(name: "~DD", linkageName: "_ZN2DDD1Ev", scope: !154, file: !3, line: 2, type: !187, scopeLine: 2, flags: DIFlagArtificial | DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, declaration: !237, retainedNodes: !238)
!237 = !DISubprogram(name: "~DD", scope: !154, type: !187, containingType: !154, virtualIndex: 0, flags: DIFlagArtificial | DIFlagPrototyped, spFlags: DISPFlagVirtual | DISPFlagOptimized)
!238 = !{!239}
!239 = !DILocalVariable(name: "this", arg: 1, scope: !236, type: !233, flags: DIFlagArtificial | DIFlagObjectPointer)
!240 = !DILocation(line: 0, scope: !236)
!241 = !DILocation(line: 2, column: 160, scope: !236)
!242 = distinct !DISubprogram(name: "use", linkageName: "_Z3usei", scope: !3, file: !3, line: 12, type: !243, scopeLine: 12, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, retainedNodes: !245)
!243 = !DISubroutineType(types: !244)
!244 = !{!18, !18}
!245 = !{!246}
!246 = !DILocalVariable(name: "x", arg: 1, scope: !242, file: !3, line: 12, type: !18)
!247 = !DILocation(line: 0, scope: !242)
!248 = !DILocation(line: 12, column: 25, scope: !242)
!249 = !DILocation(line: 12, column: 55, scope: !242)
!250 = !DILocation(line: 12, column: 70, scope: !242)
!251 = !DILocation(line: 12, column: 53, scope: !242)
!252 = !DILocation(line: 12, column: 64, scope: !242)
!253 = !DILocation(line: 12, column: 80, scope: !242)
!254 = !DILocation(line: 12, column: 18, scope: !242)
!255 = distinct !DISubprogram(name: "tf<int, 3, long, char>", linkageName: "_Z2tfIiLi3EJlcEET_S0_PKcDpT1_", scope: !3, file: !3, line: 7, type: !256, scopeLine: 7, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, templateParams: !271, retainedNodes: !259)
!256 = !DISubroutineType(types: !257)
!257 = !{!18, !18, !258, !74, !53}
!258 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !196, size: 64)
!259 = !{!260, !261, !262, !263, !264}
!260 = !DILocalVariable(name: "a", arg: 1, scope: !255, file: !3, line: 7, type: !18)
!261 = !DILocalVariable(name: "fmt", arg: 2, scope: !255, file: !3, line: 7, type: !258)
!262 = !DILocalVariable(name: "r", arg: 3, scope: !255, file: !3, line: 7, type: !74)
!263 = !DILocalVariable(name: "r", arg: 4, scope: !255, file: !3, line: 7, type: !53)
!264 = !DILocalVariable(name: "l", scope: !255, file: !3, line: 7, type: !265)
!265 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Loc", scope: !255, file: !3, line: 7, size: 128, flags: DIFlagTypePassByValue, elements: !266, identifier: "_ZTSZ2tfIiLi3EJlcEET_S0_PKcDpT1_E3Loc")
!266 = !{!267, !268}
!267 = !DIDerivedType(tag: DW_TAG_member, name: "t", scope: !265, file: !3, line: 7, baseType: !18, size: 32)
!268 = !DIDerivedType(tag: DW_TAG_member, name: "u", scope: !265, file: !3, line: 7, baseType: !269, size: 96, offset: 32)
!269 = !DICompositeType(tag: DW_TAG_array_type, baseType: !18, size: 96, elements: !270)
!270 = !{!127}
!271 = !{!272, !273, !274}
!272 = !DITemplateTypeParameter(name: "T", type: !18)
!273 = !DITemplateValueParameter(name: "N", type: !18, value: i32 3)
!274 = !DITemplateValueParameter(tag: DW_TAG_GNU_template_parameter_pack, name: "R", value: !275)
!275 = !{!276, !277}
!276 = !DITemplateTypeParameter(type: !74)
!277 = !DITemplateTypeParameter(type: !53)
!278 = distinct !DIAssignID()
!279 = !DILocation(line: 0, scope: !255)
!280 = !DILocation(line: 7, column: 102, scope: !255)
!281 = !DILocation(line: 7, column: 133, scope: !255)
!282 = !{!283, !284, i64 0}
!283 = !{!"_ZTSZ2tfIiLi3EJlcEET_S0_PKcDpT1_E3Loc", !284, i64 0, !285, i64 4}
!284 = !{!"int", !285, i64 0}
!285 = !{!"omnipotent char", !286, i64 0}
!286 = !{!"Simple C++ TBAA"}
!287 = distinct !DIAssignID()
!288 = !DILocation(line: 7, column: 137, scope: !255)
!289 = !{!284, !284, i64 0}
!290 = !DILocation(line: 7, column: 142, scope: !255)
!291 = !{i64 1290}
!292 = !DILocation(line: 7, column: 181, scope: !255)
!293 = !DILocation(line: 7, column: 183, scope: !255)
!294 = !DILocation(line: 7, column: 199, scope: !255)
!295 = !DILocation(line: 7, column: 172, scope: !255)
!296 = distinct !DISubprogram(name: "va<int>", linkageName: "_Z2vaIiEiT_z", scope: !3, file: !3, line: 8, type: !136, scopeLine: 8, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, templateParams: !299, retainedNodes: !297)
!297 = !{!298}
!298 = !DILocalVariable(name: "a", arg: 1, scope: !296, file: !3, line: 8, type: !18)
!299 = !{!272}
!300 = !DILocation(line: 0, scope: !296)
!301 = !DILocation(line: 8, column: 65, scope: !296)
!302 = !{i64 1413}
!303 = !DILocation(line: 8, column: 83, scope: !296)
!304 = distinct !DISubprogram(name: "me<int>", linkageName: "_ZN2ns2v12InIlE2meIiEET_S4_l", scope: !92, file: !3, line: 9, type: !305, scopeLine: 9, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, templateParams: !308, declaration: !307, retainedNodes: !310)
!305 = !DISubroutineType(types: !306)
!306 = !{!18, !100, !18, !74}
!307 = !DISubprogram(name: "me<int>", linkageName: "_ZN2ns2v12InIlE2meIiEET_S4_l", scope: !92, file: !3, line: 9, type: !305, scopeLine: 9, flags: DIFlagPrototyped, spFlags: DISPFlagOptimized, templateParams: !308)
!308 = !{!309}
!309 = !DITemplateTypeParameter(name: "Z", type: !18)
!310 = !{!311, !313, !314}
!311 = !DILocalVariable(name: "this", arg: 1, scope: !304, type: !312, flags: DIFlagArtificial | DIFlagObjectPointer)
!312 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !92, size: 64)
!313 = !DILocalVariable(name: "z", arg: 2, scope: !304, file: !3, line: 9, type: !18)
!314 = !DILocalVariable(name: "k", arg: 3, scope: !304, file: !3, line: 9, type: !74)
!315 = !DILocation(line: 0, scope: !304)
!316 = !DILocation(line: 9, column: 136, scope: !304)
!317 = !{i64 1578}
!318 = !DILocation(line: 9, column: 154, scope: !304)
!319 = distinct !DISubprogram(name: "~A1", linkageName: "_ZN2A1D1Ev", scope: !157, file: !3, line: 2, type: !320, scopeLine: 2, flags: DIFlagArtificial | DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, declaration: !323, retainedNodes: !324)
!320 = !DISubroutineType(types: !321)
!321 = !{null, !322}
!322 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !157, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!323 = !DISubprogram(name: "~A1", scope: !157, type: !320, containingType: !157, virtualIndex: 0, flags: DIFlagArtificial | DIFlagPrototyped, spFlags: DISPFlagVirtual | DISPFlagOptimized)
!324 = !{!325}
!325 = !DILocalVariable(name: "this", arg: 1, scope: !319, type: !326, flags: DIFlagArtificial | DIFlagObjectPointer)
!326 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !157, size: 64)
!327 = !DILocation(line: 0, scope: !319)
!328 = !DILocation(line: 2, column: 68, scope: !319)
!329 = distinct !DISubprogram(name: "~A1", linkageName: "_ZN2A1D0Ev", scope: !157, file: !3, line: 2, type: !320, scopeLine: 2, flags: DIFlagArtificial | DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, declaration: !323, retainedNodes: !330)
!330 = !{!331}
!331 = !DILocalVariable(name: "this", arg: 1, scope: !329, type: !326, flags: DIFlagArtificial | DIFlagObjectPointer)
!332 = !DILocation(line: 0, scope: !329)
!333 = !DILocation(line: 2, column: 68, scope: !329)
!334 = distinct !DISubprogram(linkageName: "_ZTv0_n24_N2A1D1Ev", scope: !3, file: !3, line: 2, type: !335, flags: DIFlagArtificial | DIFlagThunk | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2)
!335 = !DISubroutineType(types: !336)
!336 = !{}
!337 = !DILocation(line: 0, scope: !334)
!338 = distinct !DISubprogram(linkageName: "_ZTv0_n24_N2A1D0Ev", scope: !3, file: !3, line: 2, type: !335, flags: DIFlagArtificial | DIFlagThunk | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2)
!339 = !DILocation(line: 0, scope: !338)
!340 = !{!341, !341, i64 0}
!341 = !{!"vtable pointer", !286, i64 0}
!342 = !DILocation(line: 0, scope: !329, inlinedAt: !343)
!343 = distinct !DILocation(line: 0, scope: !338)
!344 = !DILocation(line: 2, column: 68, scope: !329, inlinedAt: !343)
!345 = distinct !DISubprogram(name: "~A2", linkageName: "_ZN2A2D1Ev", scope: !175, file: !3, line: 2, type: !346, scopeLine: 2, flags: DIFlagArtificial | DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, declaration: !349, retainedNodes: !350)
!346 = !DISubroutineType(types: !347)
!347 = !{null, !348}
!348 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !175, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!349 = !DISubprogram(name: "~A2", scope: !175, type: !346, containingType: !175, virtualIndex: 0, flags: DIFlagArtificial | DIFlagPrototyped, spFlags: DISPFlagVirtual | DISPFlagOptimized)
!350 = !{!351}
!351 = !DILocalVariable(name: "this", arg: 1, scope: !345, type: !352, flags: DIFlagArtificial | DIFlagObjectPointer)
!352 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !175, size: 64)
!353 = !DILocation(line: 0, scope: !345)
!354 = !DILocation(line: 2, column: 103, scope: !345)
!355 = distinct !DISubprogram(name: "~A2", linkageName: "_ZN2A2D0Ev", scope: !175, file: !3, line: 2, type: !346, scopeLine: 2, flags: DIFlagArtificial | DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, declaration: !349, retainedNodes: !356)
!356 = !{!357}
!357 = !DILocalVariable(name: "this", arg: 1, scope: !355, type: !352, flags: DIFlagArtificial | DIFlagObjectPointer)
!358 = !DILocation(line: 0, scope: !355)
!359 = !DILocation(line: 2, column: 103, scope: !355)
!360 = distinct !DISubprogram(linkageName: "_ZTv0_n24_N2A2D1Ev", scope: !3, file: !3, line: 2, type: !335, flags: DIFlagArtificial | DIFlagThunk | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2)
!361 = !DILocation(line: 0, scope: !360)
!362 = distinct !DISubprogram(linkageName: "_ZTv0_n24_N2A2D0Ev", scope: !3, file: !3, line: 2, type: !335, flags: DIFlagArtificial | DIFlagThunk | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2)
!363 = !DILocation(line: 0, scope: !362)
!364 = !DILocation(line: 0, scope: !355, inlinedAt: !365)
!365 = distinct !DILocation(line: 0, scope: !362)
!366 = !DILocation(line: 2, column: 103, scope: !355, inlinedAt: !365)
!367 = distinct !DISubprogram(name: "~DD", linkageName: "_ZN2DDD0Ev", scope: !154, file: !3, line: 2, type: !187, scopeLine: 2, flags: DIFlagArtificial | DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, declaration: !237, retainedNodes: !368)
!368 = !{!369}
!369 = !DILocalVariable(name: "this", arg: 1, scope: !367, type: !233, flags: DIFlagArtificial | DIFlagObjectPointer)
!370 = !DILocation(line: 0, scope: !367)
!371 = !DILocation(line: 2, column: 160, scope: !367)
!372 = distinct !DISubprogram(linkageName: "_ZThn16_N2DDD1Ev", scope: !3, file: !3, line: 2, type: !335, flags: DIFlagArtificial | DIFlagThunk | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2)
!373 = !DILocation(line: 0, scope: !372)
!374 = distinct !DISubprogram(linkageName: "_ZThn16_N2DDD0Ev", scope: !3, file: !3, line: 2, type: !335, flags: DIFlagArtificial | DIFlagThunk | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2)
!375 = !DILocation(line: 0, scope: !374)
!376 = !DILocation(line: 0, scope: !367, inlinedAt: !377)
!377 = distinct !DILocation(line: 0, scope: !374)
!378 = !DILocation(line: 2, column: 160, scope: !367, inlinedAt: !377)
!379 = distinct !DISubprogram(linkageName: "_ZTv0_n24_N2DDD1Ev", scope: !3, file: !3, line: 2, type: !335, flags: DIFlagArtificial | DIFlagThunk | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2)
!380 = !DILocation(line: 0, scope: !379)
!381 = distinct !DISubprogram(linkageName: "_ZTv0_n24_N2DDD0Ev", scope: !3, file: !3, line: 2, type: !335, flags: DIFlagArtificial | DIFlagThunk | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2)
!382 = !DILocation(line: 0, scope: !381)
!383 = !DILocation(line: 0, scope: !367, inlinedAt: !384)
!384 = distinct !DILocation(line: 0, scope: !381)
!385 = !DILocation(line: 2, column: 160, scope: !367, inlinedAt: !384)
