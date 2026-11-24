; Debug information as clang 23 writes it for C++ at -O2 -gdwarf-4: a
; namespace, a class with a virtual base, a reference member and a static
; data member, member function declarations and their definitions, two
; instances of a function template and an inline function in comdat
; sections, which give the unit a range list, and an anonymous namespace.
; The directory is /src.
; ModuleID = 'cxx.cpp'
source_filename = "cxx.cpp"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

$_ZN3geo5twiceIiEET_S1_ = comdat any

$_ZN3geo5twiceIlEET_S1_ = comdat any

$_ZN3geo6sharedEi = comdat any

$_ZN3geo5ShapeD0Ev = comdat any

@_ZN3geo5Shape5countE = dso_local local_unnamed_addr global i32 3, align 4, !dbg !0
@_ZTVN3geo5ShapeE = dso_local local_unnamed_addr constant { [5 x ptr] } { [5 x ptr] [ptr null, ptr @_ZTIN3geo5ShapeE, ptr @_ZN3geo4BaseD2Ev, ptr @_ZN3geo5ShapeD0Ev, ptr @_ZNK3geo5Shape4kindEv] }, align 8, !dbg !26
@_ZTIN3geo5ShapeE = dso_local constant { ptr, ptr, ptr } { ptr getelementptr inbounds (ptr, ptr @_ZTVN10__cxxabiv120__si_class_type_infoE, i64 2), ptr @_ZTSN3geo5ShapeE, ptr @_ZTIN3geo4BaseE }, align 8
@_ZTVN10__cxxabiv120__si_class_type_infoE = external global [0 x ptr]
@_ZTSN3geo5ShapeE = dso_local constant [13 x i8] c"N3geo5ShapeE\00", align 1
@_ZTIN3geo4BaseE = external constant ptr

; Function Attrs: mustprogress nofree norecurse nosync nounwind willreturn memory(none) uwtable
define dso_local noundef i32 @_ZNK3geo5Shape4kindEv(ptr nofree nonnull readnone align 8 captures(none) %0) unnamed_addr #0 align 2 !dbg !46 {
    #dbg_value(ptr poison, !48, !DIExpression(), !50)
  ret i32 2, !dbg !51
}

; Function Attrs: mustprogress nofree norecurse nosync nounwind willreturn memory(read, inaccessiblemem: none, target_mem: none) uwtable
define dso_local noundef double @_ZNK3geo5Shape4areaEv(ptr nofree noundef nonnull readonly align 8 captures(none) dereferenceable(24) %0) local_unnamed_addr #1 align 2 !dbg !52 {
    #dbg_value(ptr %0, !54, !DIExpression(), !55)
  %2 = getelementptr inbounds nuw i8, ptr %0, i64 12, !dbg !56
  %3 = load i32, ptr %2, align 4, !dbg !56, !tbaa !57
  %4 = sitofp i32 %3 to double, !dbg !56
  %5 = getelementptr inbounds nuw i8, ptr %0, i64 16, !dbg !62
  %6 = load ptr, ptr %5, align 8, !dbg !62, !tbaa !63, !nonnull !64, !align !65
  %7 = load i32, ptr %6, align 4, !dbg !62, !tbaa !66
  %8 = sitofp i32 %7 to double, !dbg !62
  %9 = fmul nnan double %4, %8, !dbg !67
  ret double %9, !dbg !68
}

; Function Attrs: mustprogress uwtable
define dso_local noundef i32 @_ZN3geo3useEiONS_5ShapeE(i32 noundef %0, ptr noundef nonnull align 8 dereferenceable(24) %1) local_unnamed_addr #2 !dbg !69 {
    #dbg_value(i32 %0, !74, !DIExpression(), !76)
    #dbg_value(ptr %1, !75, !DIExpression(), !76)
  %3 = tail call noundef i32 @_ZN3geo5twiceIiEET_S1_(i32 noundef %0), !dbg !77
  %4 = sext i32 %0 to i64, !dbg !78
  %5 = tail call noundef i64 @_ZN3geo5twiceIlEET_S1_(i64 noundef %4), !dbg !79
  %6 = trunc i64 %5 to i32, !dbg !79
  %7 = add nsw i32 %3, %6, !dbg !80
  %8 = tail call noundef i32 @_ZN3geo6sharedEi(i32 noundef %0), !dbg !81
  %9 = add nsw i32 %7, %8, !dbg !82
  %10 = load ptr, ptr %1, align 8, !dbg !83, !tbaa !84
  %11 = getelementptr inbounds nuw i8, ptr %10, i64 16, !dbg !83
  %12 = load ptr, ptr %11, align 8, !dbg !83
  %13 = tail call noundef i32 %12(ptr noundef nonnull align 8 dereferenceable(24) %1), !dbg !83
  %14 = add nsw i32 %9, %13, !dbg !86
  ret i32 %14, !dbg !87
}

; Function Attrs: mustprogress noinline nounwind uwtable
define linkonce_odr dso_local noundef i32 @_ZN3geo5twiceIiEET_S1_(i32 noundef %0) local_unnamed_addr #3 comdat !dbg !88 {
    #dbg_value(i32 %0, !92, !DIExpression(), !95)
  %2 = shl nsw i32 %0, 1, !dbg !96
  ret i32 %2, !dbg !97
}

; Function Attrs: mustprogress noinline nounwind uwtable
define linkonce_odr dso_local noundef i64 @_ZN3geo5twiceIlEET_S1_(i64 noundef %0) local_unnamed_addr #3 comdat !dbg !98 {
    #dbg_value(i64 %0, !103, !DIExpression(), !106)
  %2 = shl nsw i64 %0, 1, !dbg !107
  ret i64 %2, !dbg !108
}

; Function Attrs: mustprogress noinline nounwind uwtable
define linkonce_odr dso_local noundef i32 @_ZN3geo6sharedEi(i32 noundef %0) local_unnamed_addr #3 comdat !dbg !109 {
    #dbg_value(i32 %0, !111, !DIExpression(), !112)
  %2 = mul nsw i32 %0, 7, !dbg !113
  ret i32 %2, !dbg !114
}

; Function Attrs: mustprogress nofree norecurse nosync nounwind willreturn memory(none) uwtable
define dso_local noundef range(i32 -2147483648, 2147483647) i32 @_ZN3geo11call_hiddenEi(i32 noundef %0) local_unnamed_addr #0 !dbg !115 {
    #dbg_value(i32 %0, !117, !DIExpression(), !118)
    #dbg_value(i32 %0, !119, !DIExpression(), !123)
  %2 = add nsw i32 %0, -1, !dbg !125
  ret i32 %2, !dbg !126
}

; Function Attrs: nounwind
declare void @_ZN3geo4BaseD2Ev(ptr noundef nonnull align 8 dead_on_return(12) dereferenceable(12)) unnamed_addr #4

; Function Attrs: inlinehint mustprogress nounwind uwtable
define linkonce_odr dso_local void @_ZN3geo5ShapeD0Ev(ptr noundef nonnull align 8 dereferenceable(24) %0) unnamed_addr #5 comdat align 2 !dbg !127 {
    #dbg_value(ptr %0, !132, !DIExpression(), !134)
  tail call void @_ZN3geo4BaseD2Ev(ptr noundef nonnull align 8 dead_on_return(24) dereferenceable(24) %0) #7, !dbg !135
  tail call void @_ZdlPvm(ptr noundef nonnull %0, i64 noundef 24) #8, !dbg !135
  ret void, !dbg !136
}

; Function Attrs: nobuiltin nounwind
declare !dbg !137 void @_ZdlPvm(ptr noundef, i64 noundef) local_unnamed_addr #6

attributes #0 = { mustprogress nofree norecurse nosync nounwind willreturn memory(none) uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #1 = { mustprogress nofree norecurse nosync nounwind willreturn memory(read, inaccessiblemem: none, target_mem: none) uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #2 = { mustprogress uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #3 = { mustprogress noinline nounwind uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #4 = { nounwind "frame-pointer"="all" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #5 = { inlinehint mustprogress nounwind uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #6 = { nobuiltin nounwind "frame-pointer"="all" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #7 = { nounwind }
attributes #8 = { builtin nounwind }

!llvm.dbg.cu = !{!28}
!llvm.module.flags = !{!33, !34, !35, !36, !37, !38, !39}
!llvm.ident = !{!40}
!llvm.errno.tbaa = !{!41}

!0 = !DIGlobalVariableExpression(var: !1, expr: !DIExpression())
!1 = distinct !DIGlobalVariable(name: "count", linkageName: "_ZN3geo5Shape5countE", scope: !2, file: !3, line: 19, type: !4, isLocal: false, isDefinition: true, declaration: !5)
!2 = !DINamespace(name: "geo", scope: null)
!3 = !DIFile(filename: "cxx.cpp", directory: "/src")
!4 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed)
!5 = !DIDerivedType(tag: DW_TAG_member, name: "count", scope: !6, file: !3, line: 12, baseType: !4, flags: DIFlagPublic | DIFlagStaticMember)
!6 = distinct !DICompositeType(tag: DW_TAG_class_type, name: "Shape", scope: !2, file: !3, line: 7, size: 192, flags: DIFlagTypePassByReference | DIFlagNonTrivial, elements: !7, vtableHolder: !9)
!7 = !{!8, !5, !10, !11, !13, !17, !22}
!8 = !DIDerivedType(tag: DW_TAG_inheritance, scope: !6, baseType: !9, flags: DIFlagPublic, extraData: i32 0)
!9 = !DICompositeType(tag: DW_TAG_structure_type, name: "Base", scope: !2, file: !3, line: 2, size: 128, flags: DIFlagFwdDecl | DIFlagNonTrivial, identifier: "_ZTSN3geo4BaseE")
!10 = !DIDerivedType(tag: DW_TAG_member, name: "width", scope: !6, file: !3, line: 14, baseType: !4, size: 32, offset: 96)
!11 = !DIDerivedType(tag: DW_TAG_member, name: "height", scope: !6, file: !3, line: 15, baseType: !12, size: 64, offset: 128)
!12 = !DIDerivedType(tag: DW_TAG_reference_type, baseType: !4, size: 64)
!13 = !DISubprogram(name: "Shape", linkageName: "_ZN3geo5ShapeC4EiRi", scope: !6, file: !3, line: 9, type: !14, scopeLine: 9, flags: DIFlagPublic | DIFlagPrototyped, spFlags: DISPFlagOptimized)
!14 = !DISubroutineType(types: !15)
!15 = !{null, !16, !4, !12}
!16 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !6, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!17 = !DISubprogram(name: "kind", linkageName: "_ZNK3geo5Shape4kindEv", scope: !6, file: !3, line: 10, type: !18, scopeLine: 10, containingType: !6, virtualIndex: 2, flags: DIFlagPublic | DIFlagPrototyped, spFlags: DISPFlagVirtual | DISPFlagOptimized)
!18 = !DISubroutineType(types: !19)
!19 = !{!4, !20}
!20 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !21, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!21 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !6)
!22 = !DISubprogram(name: "area", linkageName: "_ZNK3geo5Shape4areaEv", scope: !6, file: !3, line: 11, type: !23, scopeLine: 11, flags: DIFlagPublic | DIFlagPrototyped, spFlags: DISPFlagOptimized)
!23 = !DISubroutineType(types: !24)
!24 = !{!25, !20}
!25 = !DIBasicType(name: "double", size: 64, encoding: DW_ATE_float)
!26 = !DIGlobalVariableExpression(var: !27, expr: !DIExpression())
!27 = distinct !DIGlobalVariable(name: "__clang_vtable", linkageName: "_ZTVN3geo5ShapeE", scope: !28, file: !3, type: !31, isLocal: false, isDefinition: true, declaration: !32, align: 64)
!28 = distinct !DICompileUnit(language: DW_LANG_C_plus_plus_14, file: !3, producer: "clang version 23.1.0", isOptimized: true, runtimeVersion: 0, emissionKind: FullDebug, retainedTypes: !29, globals: !30, splitDebugInlining: false, nameTableKind: None)
!29 = !{!4}
!30 = !{!0, !26}
!31 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: null, size: 64)
!32 = !DIDerivedType(tag: DW_TAG_member, name: "__clang_vtable", scope: !6, file: !3, baseType: !31, flags: DIFlagArtificial | DIFlagStaticMember)
!33 = !{i32 7, !"Dwarf Version", i32 4}
!34 = !{i32 2, !"Debug Info Version", i32 3}
!35 = !{i32 8, !"PIC Level", i32 2}
!36 = !{i32 7, !"PIE Level", i32 2}
!37 = !{i32 7, !"uwtable", i32 2}
!38 = !{i32 7, !"frame-pointer", i32 2}
!39 = !{i32 7, !"debug-info-assignment-tracking", i1 true}
!40 = !{!"clang version 23.1.0"}
!41 = !{!42, !43, i64 0}
!42 = !{!"__libc_errno", !43, i64 0}
!43 = !{!"int", !44, i64 0}
!44 = !{!"omnipotent char", !45, i64 0}
!45 = !{!"Simple C++ TBAA"}
!46 = distinct !DISubprogram(name: "kind", linkageName: "_ZNK3geo5Shape4kindEv", scope: !6, file: !3, line: 17, type: !18, scopeLine: 17, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !28, declaration: !17, retainedNodes: !47, keyInstructions: true)
!47 = !{!48}
!48 = !DILocalVariable(name: "this", arg: 1, scope: !46, type: !49, flags: DIFlagArtificial | DIFlagObjectPointer)
!49 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !21, size: 64)
!50 = !DILocation(line: 0, scope: !46)
!51 = !DILocation(line: 17, column: 27, scope: !46, atomGroup: 1, atomRank: 1)
!52 = distinct !DISubprogram(name: "area", linkageName: "_ZNK3geo5Shape4areaEv", scope: !6, file: !3, line: 18, type: !23, scopeLine: 18, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !28, declaration: !22, retainedNodes: !53, keyInstructions: true)
!53 = !{!54}
!54 = !DILocalVariable(name: "this", arg: 1, scope: !52, type: !49, flags: DIFlagArtificial | DIFlagObjectPointer)
!55 = !DILocation(line: 0, scope: !52)
!56 = !DILocation(line: 18, column: 37, scope: !52)
!57 = !{!58, !43, i64 12}
!58 = !{!"_ZTSN3geo5ShapeE", !59, i64 0, !43, i64 12, !60, i64 16}
!59 = !{!"_ZTSN3geo4BaseE", !43, i64 8}
!60 = !{!"p1 int", !61, i64 0}
!61 = !{!"any pointer", !44, i64 0}
!62 = !DILocation(line: 18, column: 51, scope: !52)
!63 = !{!58, !60, i64 16}
!64 = !{}
!65 = !{i64 4}
!66 = !{!43, !43, i64 0}
!67 = !DILocation(line: 18, column: 49, scope: !52, atomGroup: 1, atomRank: 2)
!68 = !DILocation(line: 18, column: 30, scope: !52, atomGroup: 1, atomRank: 1)
!69 = distinct !DISubprogram(name: "use", linkageName: "_ZN3geo3useEiONS_5ShapeE", scope: !2, file: !3, line: 22, type: !70, scopeLine: 22, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !28, retainedNodes: !73, keyInstructions: true)
!70 = !DISubroutineType(types: !71)
!71 = !{!4, !4, !72}
!72 = !DIDerivedType(tag: DW_TAG_rvalue_reference_type, baseType: !6, size: 64)
!73 = !{!74, !75}
!74 = !DILocalVariable(name: "v", arg: 1, scope: !69, file: !3, line: 22, type: !4)
!75 = !DILocalVariable(name: "shape", arg: 2, scope: !69, file: !3, line: 22, type: !72)
!76 = !DILocation(line: 0, scope: !69)
!77 = !DILocation(line: 22, column: 40, scope: !69)
!78 = !DILocation(line: 22, column: 67, scope: !69)
!79 = !DILocation(line: 22, column: 55, scope: !69)
!80 = !DILocation(line: 22, column: 49, scope: !69)
!81 = !DILocation(line: 22, column: 73, scope: !69)
!82 = !DILocation(line: 22, column: 71, scope: !69)
!83 = !DILocation(line: 22, column: 91, scope: !69)
!84 = !{!85, !85, i64 0}
!85 = !{!"vtable pointer", !45, i64 0}
!86 = !DILocation(line: 22, column: 83, scope: !69, atomGroup: 1, atomRank: 2)
!87 = !DILocation(line: 22, column: 33, scope: !69, atomGroup: 1, atomRank: 1)
!88 = distinct !DISubprogram(name: "twice<int>", linkageName: "_ZN3geo5twiceIiEET_S1_", scope: !2, file: !3, line: 20, type: !89, scopeLine: 20, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !28, templateParams: !93, retainedNodes: !91, keyInstructions: true)
!89 = !DISubroutineType(types: !90)
!90 = !{!4, !4}
!91 = !{!92}
!92 = !DILocalVariable(name: "x", arg: 1, scope: !88, file: !3, line: 20, type: !4)
!93 = !{!94}
!94 = !DITemplateTypeParameter(name: "T", type: !4)
!95 = !DILocation(line: 0, scope: !88)
!96 = !DILocation(line: 20, column: 73, scope: !88, atomGroup: 1, atomRank: 2)
!97 = !DILocation(line: 20, column: 64, scope: !88, atomGroup: 1, atomRank: 1)
!98 = distinct !DISubprogram(name: "twice<long>", linkageName: "_ZN3geo5twiceIlEET_S1_", scope: !2, file: !3, line: 20, type: !99, scopeLine: 20, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !28, templateParams: !104, retainedNodes: !102, keyInstructions: true)
!99 = !DISubroutineType(types: !100)
!100 = !{!101, !101}
!101 = !DIBasicType(name: "long", size: 64, encoding: DW_ATE_signed)
!102 = !{!103}
!103 = !DILocalVariable(name: "x", arg: 1, scope: !98, file: !3, line: 20, type: !101)
!104 = !{!105}
!105 = !DITemplateTypeParameter(name: "T", type: !101)
!106 = !DILocation(line: 0, scope: !98)
!107 = !DILocation(line: 20, column: 73, scope: !98, atomGroup: 1, atomRank: 2)
!108 = !DILocation(line: 20, column: 64, scope: !98, atomGroup: 1, atomRank: 1)
!109 = distinct !DISubprogram(name: "shared", linkageName: "_ZN3geo6sharedEi", scope: !2, file: !3, line: 21, type: !89, scopeLine: 21, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !28, retainedNodes: !110, keyInstructions: true)
!110 = !{!111}
!111 = !DILocalVariable(name: "v", arg: 1, scope: !109, file: !3, line: 21, type: !4)
!112 = !DILocation(line: 0, scope: !109)
!113 = !DILocation(line: 21, column: 63, scope: !109, atomGroup: 1, atomRank: 2)
!114 = !DILocation(line: 21, column: 54, scope: !109, atomGroup: 1, atomRank: 1)
!115 = distinct !DISubprogram(name: "call_hidden", linkageName: "_ZN3geo11call_hiddenEi", scope: !2, file: !3, line: 26, type: !89, scopeLine: 26, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !28, retainedNodes: !116, keyInstructions: true)
!116 = !{!117}
!117 = !DILocalVariable(name: "v", arg: 1, scope: !115, file: !3, line: 26, type: !4)
!118 = !DILocation(line: 0, scope: !115)
!119 = !DILocalVariable(name: "v", arg: 1, scope: !120, file: !3, line: 24, type: !4)
!120 = distinct !DISubprogram(name: "hidden", linkageName: "_ZN3geo12_GLOBAL__N_16hiddenEi", scope: !121, file: !3, line: 24, type: !89, scopeLine: 24, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition | DISPFlagOptimized, unit: !28, retainedNodes: !122, keyInstructions: true)
!121 = !DINamespace(scope: !2)
!122 = !{!119}
!123 = !DILocation(line: 0, scope: !120, inlinedAt: !124)
!124 = distinct !DILocation(line: 26, column: 33, scope: !115)
!125 = !DILocation(line: 24, column: 30, scope: !120, inlinedAt: !124, atomGroup: 1, atomRank: 2)
!126 = !DILocation(line: 26, column: 26, scope: !115, atomGroup: 1, atomRank: 1)
!127 = distinct !DISubprogram(name: "~Shape", linkageName: "_ZN3geo5ShapeD0Ev", scope: !6, file: !3, line: 7, type: !128, scopeLine: 7, flags: DIFlagArtificial | DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !28, declaration: !130, retainedNodes: !131, keyInstructions: true)
!128 = !DISubroutineType(types: !129)
!129 = !{null, !16}
!130 = !DISubprogram(name: "~Shape", linkageName: "_ZN3geo5ShapeD4Ev", scope: !6, type: !128, containingType: !6, virtualIndex: 0, flags: DIFlagPublic | DIFlagArtificial | DIFlagPrototyped, spFlags: DISPFlagVirtual | DISPFlagOptimized)
!131 = !{!132}
!132 = !DILocalVariable(name: "this", arg: 1, scope: !127, type: !133, flags: DIFlagArtificial | DIFlagObjectPointer)
!133 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !6, size: 64)
!134 = !DILocation(line: 0, scope: !127)
!135 = !DILocation(line: 7, column: 7, scope: !127)
!136 = !DILocation(line: 7, column: 7, scope: !127, atomGroup: 1, atomRank: 1)
!137 = !DISubprogram(name: "operator delete", linkageName: "_ZdlPvm", scope: !3, file: !3, type: !138, flags: DIFlagArtificial | DIFlagPrototyped, spFlags: DISPFlagOptimized)
!138 = !DISubroutineType(types: !139)
!139 = !{null, !31, !140}
!140 = !DIBasicType(name: "unsigned long", size: 64, encoding: DW_ATE_unsigned)
