; Scopes as clang 23 describes them at -O2 -g -fstandalone-debug: functions
; inlined into others, with a local struct, a typedef and a static variable
; declared in them, a lambda and a member function template, imported names
; at file scope and in a function, functions that are only called, and one
; that is inlined into a later one besides having code of its own. The
; directory is /src.
; ModuleID = 'scopes.cpp'
source_filename = "scopes.cpp"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%"struct.lib::Handle" = type { i32 }

@_ZZL5scaleiE5calls = internal unnamed_addr global i32 0, align 4, !dbg !0

; Function Attrs: mustprogress uwtable
define dso_local noundef i32 @_Z3usei(i32 noundef %0) local_unnamed_addr #0 !dbg !48 {
  %2 = alloca %"struct.lib::Handle", align 4, !DIAssignID !58
    #dbg_assign(i1 poison, !57, !DIExpression(), !58, ptr %2, !DIExpression(), !59)
    #dbg_value(i32 %0, !50, !DIExpression(), !59)
    #dbg_value(i32 %0, !51, !DIExpression(), !59)
  call void @llvm.lifetime.start.p0(ptr nonnull %2) #4, !dbg !60
  store i32 %0, ptr %2, align 4, !dbg !61, !tbaa !62, !DIAssignID !64
    #dbg_assign(i32 %0, !57, !DIExpression(), !64, ptr %2, !DIExpression(), !59)
  call void @_ZN3lib7releaseEPNS_6HandleE(ptr noundef nonnull %2), !dbg !65
    #dbg_value(i32 %0, !28, !DIExpression(), !66)
  %3 = load i32, ptr @_ZZL5scaleiE5calls, align 4, !dbg !68, !tbaa !69
  %4 = add nsw i32 %3, 1, !dbg !70
  store i32 %4, ptr @_ZZL5scaleiE5calls, align 4, !dbg !71, !tbaa !69
    #dbg_value(i32 3, !32, !DIExpression(), !66)
    #dbg_value(i32 %0, !35, !DIExpression(DW_OP_LLVM_convert, 32, DW_ATE_signed, DW_OP_LLVM_convert, 64, DW_ATE_signed, DW_OP_stack_value), !66)
    #dbg_value(ptr poison, !72, !DIExpression(DW_OP_LLVM_fragment, 0, 32), !92)
    #dbg_value(i32 %0, !83, !DIExpression(), !95)
    #dbg_value(ptr undef, !72, !DIExpression(), !92)
    #dbg_value(ptr poison, !96, !DIExpression(), !106)
    #dbg_value(i32 %0, !104, !DIExpression(), !106)
  %5 = call noundef i32 @_ZN3lib10open_countEv(), !dbg !108
  %6 = call noundef i32 @_ZN3lib10open_countEv(), !dbg !109
  %7 = add i32 %5, 3, !dbg !110
  %8 = mul i32 %7, %0, !dbg !110
  %9 = add i32 %6, %4, !dbg !111
  %10 = add i32 %9, %8, !dbg !110
  call void @llvm.lifetime.end.p0(ptr nonnull %2) #4, !dbg !112
  ret i32 %10, !dbg !113
}

; Function Attrs: mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.start.p0(ptr captures(none)) #1

declare !dbg !114 void @_ZN3lib7releaseEPNS_6HandleE(ptr noundef) local_unnamed_addr #2

declare !dbg !118 noundef i32 @_ZN3lib10open_countEv() local_unnamed_addr #2

; Function Attrs: mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.end.p0(ptr captures(none)) #1

; Function Attrs: mustprogress nofree norecurse nosync nounwind willreturn memory(argmem: readwrite) uwtable
define dso_local noundef i32 @_Z7widgetsP6Widget(ptr nofree noundef captures(none) %0) local_unnamed_addr #3 !dbg !120 {
    #dbg_value(ptr %0, !132, !DIExpression(), !133)
    #dbg_value(ptr %0, !134, !DIExpression(), !138)
    #dbg_value(i32 2, !137, !DIExpression(), !138)
  %2 = load i32, ptr %0, align 4, !dbg !140, !tbaa !141
  %3 = add nsw i32 %2, 2, !dbg !143
    #dbg_value(ptr %0, !134, !DIExpression(), !144)
    #dbg_value(i32 3, !137, !DIExpression(), !144)
  %4 = add nsw i32 %2, 5, !dbg !146
  store i32 %4, ptr %0, align 4, !dbg !147, !tbaa !141
  %5 = add nsw i32 %3, %4, !dbg !148
  ret i32 %5, !dbg !149
}

; Function Attrs: mustprogress uwtable
define dso_local noundef i32 @_Z5earlyi(i32 noundef %0) local_unnamed_addr #0 !dbg !150 {
    #dbg_value(i32 %0, !152, !DIExpression(), !153)
  %2 = tail call noundef i32 @_ZN3lib10open_countEv(), !dbg !154
  %3 = add nsw i32 %2, %0, !dbg !155
  ret i32 %3, !dbg !156
}

; Function Attrs: mustprogress uwtable
define dso_local noundef i32 @_Z4latei(i32 noundef %0) local_unnamed_addr #0 !dbg !157 {
    #dbg_value(i32 %0, !159, !DIExpression(), !160)
    #dbg_value(i32 %0, !152, !DIExpression(), !161)
  %2 = tail call noundef i32 @_ZN3lib10open_countEv(), !dbg !163
  %3 = add nsw i32 %2, %0, !dbg !164
  %4 = mul nsw i32 %3, 3, !dbg !165
  ret i32 %4, !dbg !166
}

attributes #0 = { mustprogress uwtable }
attributes #1 = { mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }
attributes #2 = { nounwind }
attributes #3 = { mustprogress nofree norecurse nosync nounwind willreturn memory(argmem: readwrite) uwtable }
attributes #4 = { nounwind }

!llvm.dbg.cu = !{!7}
!llvm.module.flags = !{!36, !37, !38, !39, !40, !41}
!llvm.ident = !{!42}
!llvm.errno.tbaa = !{!43}

!0 = !DIGlobalVariableExpression(var: !1, expr: !DIExpression())
!1 = distinct !DIGlobalVariable(name: "calls", scope: !2, file: !3, line: 18, type: !6, isLocal: true, isDefinition: true)
!2 = distinct !DISubprogram(name: "scale", linkageName: "_ZL5scalei", scope: !3, file: !3, line: 15, type: !4, scopeLine: 15, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition | DISPFlagOptimized, unit: !7, retainedNodes: !27, keyInstructions: true)
!3 = !DIFile(filename: "scopes.cpp", directory: "/src", checksumkind: CSK_MD5, checksum: "6be69f9a2362a03899e6ec9fc234e45c")
!4 = !DISubroutineType(types: !5)
!5 = !{!6, !6}
!6 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed)
!7 = distinct !DICompileUnit(language: DW_LANG_C_plus_plus_14, file: !3, producer: "clang", isOptimized: true, runtimeVersion: 0, emissionKind: FullDebug, retainedTypes: !8, imports: !9, splitDebugInlining: false, nameTableKind: None)
!8 = !{!6}
!9 = !{!10, !21, !26}
!10 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !11, entity: !12, file: !20, line: 66)
!11 = !DINamespace(name: "std", scope: null)
!12 = !DIDerivedType(tag: DW_TAG_typedef, name: "max_align_t", file: !13, line: 24, baseType: !14)
!13 = !DIFile(filename: "/nix/store/zc59v8j8rz75vkg4dispqcrh50d0lf97-clang-wrapper-23.1.0/resource-root/include/__stddef_max_align_t.h", directory: "", checksumkind: CSK_MD5, checksum: "3c0a2f19d136d39aa835c737c7105def")
!14 = distinct !DICompositeType(tag: DW_TAG_structure_type, file: !13, line: 19, size: 256, flags: DIFlagTypePassByValue, elements: !15, identifier: "_ZTS11max_align_t")
!15 = !{!16, !18}
!16 = !DIDerivedType(tag: DW_TAG_member, name: "__clang_max_align_nonce1", scope: !14, file: !13, line: 20, baseType: !17, size: 64, align: 64)
!17 = !DIBasicType(name: "long long", size: 64, encoding: DW_ATE_signed)
!18 = !DIDerivedType(tag: DW_TAG_member, name: "__clang_max_align_nonce2", scope: !14, file: !13, line: 22, baseType: !19, size: 128, align: 128, offset: 128)
!19 = !DIBasicType(name: "long double", size: 128, encoding: DW_ATE_float)
!20 = !DIFile(filename: "/nix/store/8sjgd7q3mdks1rb7rbcv0sallhvrhai5-gcc-15.3.0/include/c++/15.3.0/cstddef", directory: "", checksumkind: CSK_MD5, checksum: "706d8a8b8e4539901a932f881126a58d")
!21 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !7, entity: !22, file: !3, line: 12)
!22 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Handle", scope: !23, file: !3, line: 3, size: 32, flags: DIFlagTypePassByValue, elements: !24, identifier: "_ZTSN3lib6HandleE")
!23 = !DINamespace(name: "lib", scope: null)
!24 = !{!25}
!25 = !DIDerivedType(tag: DW_TAG_member, name: "fd", scope: !22, file: !3, line: 3, baseType: !6, size: 32)
!26 = !DIImportedEntity(tag: DW_TAG_imported_declaration, name: "alias", scope: !7, entity: !23, file: !3, line: 13)
!27 = !{!28, !0, !29, !32, !33, !35}
!28 = !DILocalVariable(name: "x", arg: 1, scope: !2, file: !3, line: 15, type: !6)
!29 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Local", scope: !2, file: !3, line: 16, size: 32, flags: DIFlagTypePassByValue, elements: !30)
!30 = !{!31}
!31 = !DIDerivedType(tag: DW_TAG_member, name: "factor", scope: !29, file: !3, line: 16, baseType: !6, size: 32)
!32 = !DILocalVariable(name: "l", scope: !2, file: !3, line: 20, type: !29)
!33 = !DIDerivedType(tag: DW_TAG_typedef, name: "wide", scope: !2, file: !3, line: 17, baseType: !34)
!34 = !DIBasicType(name: "long", size: 64, encoding: DW_ATE_signed)
!35 = !DILocalVariable(name: "w", scope: !2, file: !3, line: 21, type: !33)
!36 = !{i32 7, !"Dwarf Version", i32 5}
!37 = !{i32 2, !"Debug Info Version", i32 3}
!38 = !{i32 8, !"PIC Level", i32 2}
!39 = !{i32 7, !"PIE Level", i32 2}
!40 = !{i32 7, !"uwtable", i32 2}
!41 = !{i32 7, !"debug-info-assignment-tracking", i1 true}
!42 = !{!"clang"}
!43 = !{!44, !45, i64 0}
!44 = !{!"__libc_errno", !45, i64 0}
!45 = !{!"int", !46, i64 0}
!46 = !{!"omnipotent char", !47, i64 0}
!47 = !{!"Simple C++ TBAA"}
!48 = distinct !DISubprogram(name: "use", linkageName: "_Z3usei", scope: !3, file: !3, line: 30, type: !4, scopeLine: 30, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !7, retainedNodes: !49, keyInstructions: true)
!49 = !{!50, !51, !57}
!50 = !DILocalVariable(name: "x", arg: 1, scope: !48, file: !3, line: 30, type: !6)
!51 = !DILocalVariable(name: "b", scope: !48, file: !3, line: 31, type: !52)
!52 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Box<int>", scope: !23, file: !3, line: 6, size: 32, flags: DIFlagTypePassByValue, elements: !53, templateParams: !55, identifier: "_ZTSN3lib3BoxIiEE")
!53 = !{!54}
!54 = !DIDerivedType(tag: DW_TAG_member, name: "value", scope: !52, file: !3, line: 7, baseType: !6, size: 32)
!55 = !{!56}
!56 = !DITemplateTypeParameter(name: "T", type: !6)
!57 = !DILocalVariable(name: "h", scope: !48, file: !3, line: 32, type: !22)
!58 = distinct !DIAssignID()
!59 = !DILocation(line: 0, scope: !48)
!60 = !DILocation(line: 32, column: 3, scope: !48)
!61 = !DILocation(line: 32, column: 11, scope: !48, atomGroup: 2, atomRank: 1)
!62 = !{!63, !45, i64 0}
!63 = !{!"_ZTSN3lib6HandleE", !45, i64 0}
!64 = distinct !DIAssignID()
!65 = !DILocation(line: 33, column: 3, scope: !48)
!66 = !DILocation(line: 0, scope: !2, inlinedAt: !67)
!67 = distinct !DILocation(line: 34, column: 10, scope: !48)
!68 = !DILocation(line: 19, column: 3, scope: !2, inlinedAt: !67)
!69 = !{!45, !45, i64 0}
!70 = !DILocation(line: 19, column: 3, scope: !2, inlinedAt: !67, atomGroup: 1, atomRank: 2)
!71 = !DILocation(line: 19, column: 3, scope: !2, inlinedAt: !67, atomGroup: 1, atomRank: 1)
!72 = !DILocalVariable(name: "this", arg: 1, scope: !73, type: !91, flags: DIFlagArtificial | DIFlagObjectPointer)
!73 = distinct !DISubprogram(name: "apply<(lambda at scopes.cpp:27:18)>", linkageName: "_ZNK3lib3BoxIiE5applyIZL5twiceS1_EUliE_EEiT_", scope: !52, file: !3, line: 8, type: !74, scopeLine: 8, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition | DISPFlagOptimized, unit: !7, templateParams: !87, declaration: !86, retainedNodes: !89, keyInstructions: true)
!74 = !DISubroutineType(types: !75)
!75 = !{!6, !76, !78}
!76 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !77, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!77 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !52)
!78 = distinct !DICompositeType(tag: DW_TAG_class_type, scope: !79, file: !3, line: 27, size: 8, flags: DIFlagTypePassByValue, elements: !85)
!79 = distinct !DISubprogram(name: "twice", linkageName: "_ZL5twiceN3lib3BoxIiEE", scope: !3, file: !3, line: 25, type: !80, scopeLine: 25, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition | DISPFlagOptimized, unit: !7, retainedNodes: !82, keyInstructions: true)
!80 = !DISubroutineType(types: !81)
!81 = !{!6, !52}
!82 = !{!83, !84, !78}
!83 = !DILocalVariable(name: "b", arg: 1, scope: !79, file: !3, line: 25, type: !52)
!84 = !DIImportedEntity(tag: DW_TAG_imported_module, scope: !79, entity: !23, file: !3, line: 26)
!85 = !{}
!86 = !DISubprogram(name: "apply<(lambda at scopes.cpp:27:18)>", linkageName: "_ZNK3lib3BoxIiE5applyIZL5twiceS1_EUliE_EEiT_", scope: !52, file: !3, line: 8, type: !74, scopeLine: 8, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit | DISPFlagOptimized, templateParams: !87)
!87 = !{!88}
!88 = !DITemplateTypeParameter(name: "F", type: !78)
!89 = !{!72, !90}
!90 = !DILocalVariable(name: "f", arg: 2, scope: !73, file: !3, line: 8, type: !78)
!91 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !77, size: 64)
!92 = !DILocation(line: 0, scope: !73, inlinedAt: !93)
!93 = distinct !DILocation(line: 27, column: 12, scope: !79, inlinedAt: !94)
!94 = distinct !DILocation(line: 34, column: 21, scope: !48)
!95 = !DILocation(line: 0, scope: !79, inlinedAt: !94)
!96 = !DILocalVariable(name: "this", arg: 1, scope: !97, type: !105, flags: DIFlagArtificial | DIFlagObjectPointer)
!97 = distinct !DISubprogram(name: "operator()", linkageName: "_ZZL5twiceN3lib3BoxIiEEENKUliE_clEi", scope: !78, file: !3, line: 27, type: !98, scopeLine: 27, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition | DISPFlagOptimized, unit: !7, declaration: !102, retainedNodes: !103, keyInstructions: true)
!98 = !DISubroutineType(types: !99)
!99 = !{!6, !100, !6}
!100 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !101, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!101 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !78)
!102 = !DISubprogram(name: "operator()", scope: !78, file: !3, line: 27, type: !98, scopeLine: 27, flags: DIFlagPublic | DIFlagPrototyped, spFlags: DISPFlagLocalToUnit | DISPFlagOptimized)
!103 = !{!96, !104}
!104 = !DILocalVariable(name: "v", arg: 2, scope: !97, file: !3, line: 27, type: !6)
!105 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !101, size: 64)
!106 = !DILocation(line: 0, scope: !97, inlinedAt: !107)
!107 = distinct !DILocation(line: 8, column: 50, scope: !73, inlinedAt: !93)
!108 = !DILocation(line: 27, column: 41, scope: !97, inlinedAt: !107)
!109 = !DILocation(line: 34, column: 32, scope: !48)
!110 = !DILocation(line: 34, column: 30, scope: !48, atomGroup: 4, atomRank: 2)
!111 = !DILocation(line: 34, column: 19, scope: !48)
!112 = !DILocation(line: 35, column: 1, scope: !48)
!113 = !DILocation(line: 34, column: 3, scope: !48, atomGroup: 4, atomRank: 1)
!114 = !DISubprogram(name: "release", linkageName: "_ZN3lib7releaseEPNS_6HandleE", scope: !23, file: !3, line: 4, type: !115, flags: DIFlagPrototyped, spFlags: DISPFlagOptimized)
!115 = !DISubroutineType(types: !116)
!116 = !{null, !117}
!117 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !22, size: 64)
!118 = !DISubprogram(name: "open_count", linkageName: "_ZN3lib10open_countEv", scope: !23, file: !3, line: 5, type: !119, flags: DIFlagPrototyped, spFlags: DISPFlagOptimized)
!119 = !DISubroutineType(types: !8)
!120 = distinct !DISubprogram(name: "widgets", linkageName: "_Z7widgetsP6Widget", scope: !3, file: !3, line: 42, type: !121, scopeLine: 42, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !7, retainedNodes: !131, keyInstructions: true)
!121 = !DISubroutineType(types: !122)
!122 = !{!6, !123}
!123 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !124, size: 64)
!124 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Widget", file: !3, line: 37, size: 32, flags: DIFlagTypePassByValue, elements: !125, identifier: "_ZTS6Widget")
!125 = !{!126, !127}
!126 = !DIDerivedType(tag: DW_TAG_member, name: "size", scope: !124, file: !3, line: 38, baseType: !6, size: 32)
!127 = !DISubprogram(name: "grow", linkageName: "_ZN6Widget4growEi", scope: !124, file: !3, line: 39, type: !128, scopeLine: 39, flags: DIFlagPrototyped, spFlags: DISPFlagOptimized)
!128 = !DISubroutineType(types: !129)
!129 = !{!6, !130, !6}
!130 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !124, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!131 = !{!132}
!132 = !DILocalVariable(name: "w", arg: 1, scope: !120, file: !3, line: 42, type: !123)
!133 = !DILocation(line: 0, scope: !120)
!134 = !DILocalVariable(name: "this", arg: 1, scope: !135, type: !123, flags: DIFlagArtificial | DIFlagObjectPointer)
!135 = distinct !DISubprogram(name: "grow", linkageName: "_ZN6Widget4growEi", scope: !124, file: !3, line: 39, type: !128, scopeLine: 39, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !7, declaration: !127, retainedNodes: !136, keyInstructions: true)
!136 = !{!134, !137}
!137 = !DILocalVariable(name: "by", arg: 2, scope: !135, file: !3, line: 39, type: !6)
!138 = !DILocation(line: 0, scope: !135, inlinedAt: !139)
!139 = distinct !DILocation(line: 42, column: 36, scope: !120)
!140 = !DILocation(line: 39, column: 34, scope: !135, inlinedAt: !139)
!141 = !{!142, !45, i64 0}
!142 = !{!"_ZTS6Widget", !45, i64 0}
!143 = !DILocation(line: 39, column: 34, scope: !135, inlinedAt: !139, atomGroup: 1, atomRank: 2)
!144 = !DILocation(line: 0, scope: !135, inlinedAt: !145)
!145 = distinct !DILocation(line: 42, column: 49, scope: !120)
!146 = !DILocation(line: 39, column: 34, scope: !135, inlinedAt: !145, atomGroup: 1, atomRank: 2)
!147 = !DILocation(line: 39, column: 34, scope: !135, inlinedAt: !145, atomGroup: 2, atomRank: 1)
!148 = !DILocation(line: 42, column: 44, scope: !120, atomGroup: 1, atomRank: 2)
!149 = !DILocation(line: 42, column: 26, scope: !120, atomGroup: 1, atomRank: 1)
!150 = distinct !DISubprogram(name: "early", linkageName: "_Z5earlyi", scope: !3, file: !3, line: 44, type: !4, scopeLine: 44, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !7, retainedNodes: !151, keyInstructions: true)
!151 = !{!152}
!152 = !DILocalVariable(name: "v", arg: 1, scope: !150, file: !3, line: 44, type: !6)
!153 = !DILocation(line: 0, scope: !150)
!154 = !DILocation(line: 44, column: 31, scope: !150)
!155 = !DILocation(line: 44, column: 29, scope: !150, atomGroup: 1, atomRank: 2)
!156 = !DILocation(line: 44, column: 20, scope: !150, atomGroup: 1, atomRank: 1)
!157 = distinct !DISubprogram(name: "late", linkageName: "_Z4latei", scope: !3, file: !3, line: 45, type: !4, scopeLine: 45, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !7, retainedNodes: !158, keyInstructions: true)
!158 = !{!159}
!159 = !DILocalVariable(name: "v", arg: 1, scope: !157, file: !3, line: 45, type: !6)
!160 = !DILocation(line: 0, scope: !157)
!161 = !DILocation(line: 0, scope: !150, inlinedAt: !162)
!162 = distinct !DILocation(line: 45, column: 26, scope: !157)
!163 = !DILocation(line: 44, column: 31, scope: !150, inlinedAt: !162)
!164 = !DILocation(line: 44, column: 29, scope: !150, inlinedAt: !162, atomGroup: 1, atomRank: 2)
!165 = !DILocation(line: 45, column: 35, scope: !157, atomGroup: 1, atomRank: 2)
!166 = !DILocation(line: 45, column: 19, scope: !157, atomGroup: 1, atomRank: 1)
