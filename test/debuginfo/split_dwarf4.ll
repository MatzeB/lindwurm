; Split DWARF input as clang 23 writes it for C++ at -O1 -gdwarf-4
; -gsplit-dwarf, the GNU extension: a member function defined in its
; class, emitted in a comdat section between two functions of .text,
; which gives the skeleton a range list. The directory is /src.
; ModuleID = 'split4.cpp'
source_filename = "split4.cpp"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%"struct.geo::box" = type { i32, i32 }

$_ZNK3geo3box4areaEv = comdat any

@total = local_unnamed_addr global i32 0, align 4, !dbg !0

; Function Attrs: mustprogress noinline nounwind uwtable
define noundef i32 @_Z7measureN3geo3boxE(i64 %0) local_unnamed_addr #0 !dbg !19 {
  %2 = alloca %"struct.geo::box", align 8, !DIAssignID !34
    #dbg_assign(i1 poison, !33, !DIExpression(), !34, ptr %2, !DIExpression(), !35)
  store i64 %0, ptr %2, align 8, !DIAssignID !36
    #dbg_assign(i64 %0, !33, !DIExpression(), !36, ptr %2, !DIExpression(), !35)
  %3 = call noundef i32 @_ZNK3geo3box4areaEv(ptr noundef nonnull align 4 dereferenceable(8) %2), !dbg !37
  %4 = load i32, ptr @total, align 4, !dbg !38, !tbaa !39
  %5 = add i32 %4, %3, !dbg !40
  store i32 %5, ptr @total, align 4, !dbg !41, !tbaa !39
  ret i32 %5, !dbg !42
}

; Function Attrs: mustprogress noinline nounwind uwtable
define linkonce_odr noundef i32 @_ZNK3geo3box4areaEv(ptr noundef nonnull align 4 dereferenceable(8) %0) local_unnamed_addr #0 comdat align 2 !dbg !43 {
    #dbg_value(ptr %0, !45, !DIExpression(), !47)
  %2 = load i32, ptr %0, align 4, !dbg !48, !tbaa !49
  %3 = getelementptr inbounds nuw i8, ptr %0, i64 4, !dbg !51
  %4 = load i32, ptr %3, align 4, !dbg !51, !tbaa !52
  %5 = mul i32 %4, %2, !dbg !53
  ret i32 %5, !dbg !54
}

; Function Attrs: mustprogress noinline nounwind uwtable
define noundef range(i32 0, -1) i32 @_Z5twiceRKN3geo3boxE(ptr noundef nonnull align 4 dereferenceable(8) %0) local_unnamed_addr #0 !dbg !55 {
    #dbg_value(ptr %0, !60, !DIExpression(), !61)
  %2 = tail call noundef i32 @_ZNK3geo3box4areaEv(ptr noundef nonnull align 4 dereferenceable(8) %0), !dbg !62
  %3 = shl i32 %2, 1, !dbg !63
  ret i32 %3, !dbg !64
}

attributes #0 = { mustprogress noinline nounwind uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }

!llvm.dbg.cu = !{!2}
!llvm.module.flags = !{!6, !7, !8, !9, !10, !11, !12}
!llvm.ident = !{!13}
!llvm.errno.tbaa = !{!14}

!0 = !DIGlobalVariableExpression(var: !1, expr: !DIExpression())
!1 = distinct !DIGlobalVariable(name: "total", scope: !2, file: !3, line: 4, type: !5, isLocal: false, isDefinition: true)
!2 = distinct !DICompileUnit(language: DW_LANG_C_plus_plus_14, file: !3, producer: "clang version 23.1.0", isOptimized: true, runtimeVersion: 0, splitDebugFilename: "split4.dwo", emissionKind: FullDebug, globals: !4, splitDebugInlining: false, nameTableKind: GNU)
!3 = !DIFile(filename: "split4.cpp", directory: "/src")
!4 = !{!0}
!5 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed)
!6 = !{i32 7, !"Dwarf Version", i32 4}
!7 = !{i32 2, !"Debug Info Version", i32 3}
!8 = !{i32 4, !"probe-stack", !"inline-asm"}
!9 = !{i32 8, !"PIC Level", i32 2}
!10 = !{i32 7, !"uwtable", i32 2}
!11 = !{i32 7, !"frame-pointer", i32 2}
!12 = !{i32 7, !"debug-info-assignment-tracking", i1 true}
!13 = !{!"clang version 23.1.0"}
!14 = !{!15, !16, i64 0}
!15 = !{!"__libc_errno", !16, i64 0}
!16 = !{!"int", !17, i64 0}
!17 = !{!"omnipotent char", !18, i64 0}
!18 = !{!"Simple C++ TBAA"}
!19 = distinct !DISubprogram(name: "measure", linkageName: "_Z7measureN3geo3boxE", scope: !3, file: !3, line: 5, type: !20, scopeLine: 5, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, retainedNodes: !32, keyInstructions: true)
!20 = !DISubroutineType(types: !21)
!21 = !{!5, !22}
!22 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "box", scope: !23, file: !3, line: 2, size: 64, flags: DIFlagTypePassByValue, elements: !24, identifier: "_ZTSN3geo3boxE")
!23 = !DINamespace(name: "geo", scope: null)
!24 = !{!25, !26, !27}
!25 = !DIDerivedType(tag: DW_TAG_member, name: "w", scope: !22, file: !3, line: 2, baseType: !5, size: 32)
!26 = !DIDerivedType(tag: DW_TAG_member, name: "h", scope: !22, file: !3, line: 2, baseType: !5, size: 32, offset: 32)
!27 = !DISubprogram(name: "area", linkageName: "_ZNK3geo3box4areaEv", scope: !22, file: !3, line: 2, type: !28, scopeLine: 2, flags: DIFlagPrototyped, spFlags: DISPFlagOptimized)
!28 = !DISubroutineType(types: !29)
!29 = !{!5, !30}
!30 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !31, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!31 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !22)
!32 = !{!33}
!33 = !DILocalVariable(name: "b", arg: 1, scope: !19, file: !3, line: 5, type: !22)
!34 = distinct !DIAssignID()
!35 = !DILocation(line: 0, scope: !19)
!36 = distinct !DIAssignID()
!37 = !DILocation(line: 5, column: 38, scope: !19)
!38 = !DILocation(line: 5, column: 33, scope: !19)
!39 = !{!16, !16, i64 0}
!40 = !DILocation(line: 5, column: 33, scope: !19, atomGroup: 1, atomRank: 2)
!41 = !DILocation(line: 5, column: 33, scope: !19, atomGroup: 1, atomRank: 1)
!42 = !DILocation(line: 5, column: 46, scope: !19, atomGroup: 2, atomRank: 1)
!43 = distinct !DISubprogram(name: "area", linkageName: "_ZNK3geo3box4areaEv", scope: !22, file: !3, line: 2, type: !28, scopeLine: 2, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, declaration: !27, retainedNodes: !44, keyInstructions: true)
!44 = !{!45}
!45 = !DILocalVariable(name: "this", arg: 1, scope: !43, type: !46, flags: DIFlagArtificial | DIFlagObjectPointer)
!46 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !31, size: 64)
!47 = !DILocation(line: 0, scope: !43)
!48 = !DILocation(line: 2, column: 50, scope: !43)
!49 = !{!50, !16, i64 0}
!50 = !{!"_ZTSN3geo3boxE", !16, i64 0, !16, i64 4}
!51 = !DILocation(line: 2, column: 54, scope: !43)
!52 = !{!50, !16, i64 4}
!53 = !DILocation(line: 2, column: 52, scope: !43, atomGroup: 1, atomRank: 2)
!54 = !DILocation(line: 2, column: 43, scope: !43, atomGroup: 1, atomRank: 1)
!55 = distinct !DISubprogram(name: "twice", linkageName: "_Z5twiceRKN3geo3boxE", scope: !3, file: !3, line: 6, type: !56, scopeLine: 6, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, retainedNodes: !59, keyInstructions: true)
!56 = !DISubroutineType(types: !57)
!57 = !{!5, !58}
!58 = !DIDerivedType(tag: DW_TAG_reference_type, baseType: !31, size: 64)
!59 = !{!60}
!60 = !DILocalVariable(name: "b", arg: 1, scope: !55, file: !3, line: 6, type: !58)
!61 = !DILocation(line: 0, scope: !55)
!62 = !DILocation(line: 6, column: 41, scope: !55)
!63 = !DILocation(line: 6, column: 48, scope: !55, atomGroup: 1, atomRank: 2)
!64 = !DILocation(line: 6, column: 32, scope: !55, atomGroup: 1, atomRank: 1)
