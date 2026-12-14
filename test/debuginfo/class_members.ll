; Members of C++ classes as clang 23 describes them at -O2 -g
; -fstandalone-debug: a virtual and a protected base, accessibility of
; types and data, static members with constants, anonymous aggregates, bit
; fields and alignment; vector types with and without padding, a _BitInt,
; a variable with an asm label, and one with two possible values that the
; optimizer keeps as a bool. The directory is /src.
; ModuleID = 'class_members.cpp'
source_filename = "class_members.cpp"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@_ZN7Derived7definedE = dso_local local_unnamed_addr global i32 1, align 4, !dbg !0
@padded = dso_local local_unnamed_addr global <3 x float> zeroinitializer, align 16, !dbg !5
@full = dso_local local_unnamed_addr global <4 x float> zeroinitializer, align 16, !dbg !12
@odd = dso_local local_unnamed_addr global i16 0, align 2, !dbg !18
@other_name = dso_local local_unnamed_addr global i32 3, align 4, !dbg !21
@_ZL8switched = internal unnamed_addr global i1 false, align 4, !dbg !95

; Function Attrs: mustprogress nofree norecurse nosync nounwind willreturn memory(argmem: read) uwtable
define dso_local noundef i32 @_ZNK7Derived3getEv(ptr nofree noundef nonnull readonly align 16 captures(none) dereferenceable(48) %0) local_unnamed_addr #0 align 2 !dbg !108 {
    #dbg_value(ptr %0, !110, !DIExpression(), !112)
  %2 = getelementptr inbounds nuw i8, ptr %0, i64 12, !dbg !113
  %3 = load i32, ptr %2, align 4, !dbg !114, !tbaa !115
  ret i32 %3, !dbg !121
}

; Function Attrs: mustprogress nofree norecurse nosync nounwind willreturn memory(write, argmem: none, inaccessiblemem: none, target_mem: none) uwtable
define dso_local void @_Z12set_switchedv() local_unnamed_addr #1 !dbg !122 {
  store i1 true, ptr @_ZL8switched, align 4, !dbg !125
  ret void, !dbg !126
}

; Function Attrs: mustprogress nofree norecurse nosync nounwind willreturn memory(read, argmem: none, inaccessiblemem: none, target_mem: none) uwtable
define dso_local noundef range(i32 7, 1001) i32 @_Z12get_switchedv() local_unnamed_addr #2 !dbg !127 {
  %1 = load i1, ptr @_ZL8switched, align 4, !dbg !128
  %2 = select i1 %1, i32 1000, i32 7, !dbg !128
  ret i32 %2, !dbg !129
}

attributes #0 = { mustprogress nofree norecurse nosync nounwind willreturn memory(argmem: read) uwtable }
attributes #1 = { mustprogress nofree norecurse nosync nounwind willreturn memory(write, argmem: none, inaccessiblemem: none, target_mem: none) uwtable }
attributes #2 = { mustprogress nofree norecurse nosync nounwind willreturn memory(read, argmem: none, inaccessiblemem: none, target_mem: none) uwtable }

!llvm.dbg.cu = !{!2}
!llvm.module.flags = !{!96, !97, !98, !99, !100, !101}
!llvm.ident = !{!102}
!llvm.errno.tbaa = !{!103}

!0 = !DIGlobalVariableExpression(var: !1, expr: !DIExpression())
!1 = distinct !DIGlobalVariable(name: "defined", linkageName: "_ZN7Derived7definedE", scope: !2, file: !3, line: 30, type: !23, isLocal: false, isDefinition: true, declaration: !26)
!2 = distinct !DICompileUnit(language: DW_LANG_C_plus_plus_14, file: !3, producer: "clang", isOptimized: true, runtimeVersion: 0, emissionKind: FullDebug, globals: !4, splitDebugInlining: false, nameTableKind: None)
!3 = !DIFile(filename: "class_members.cpp", directory: "/src", checksumkind: CSK_MD5, checksum: "bedf87e81025881b3287a3db2ef76b04")
!4 = !{!0, !5, !12, !18, !21, !24}
!5 = !DIGlobalVariableExpression(var: !6, expr: !DIExpression())
!6 = distinct !DIGlobalVariable(name: "padded", scope: !2, file: !3, line: 34, type: !7, isLocal: false, isDefinition: true)
!7 = !DIDerivedType(tag: DW_TAG_typedef, name: "float3", file: !3, line: 32, baseType: !8)
!8 = !DICompositeType(tag: DW_TAG_array_type, baseType: !9, size: 128, flags: DIFlagVector, elements: !10)
!9 = !DIBasicType(name: "float", size: 32, encoding: DW_ATE_float)
!10 = !{!11}
!11 = !DISubrange(count: 3)
!12 = !DIGlobalVariableExpression(var: !13, expr: !DIExpression())
!13 = distinct !DIGlobalVariable(name: "full", scope: !2, file: !3, line: 35, type: !14, isLocal: false, isDefinition: true)
!14 = !DIDerivedType(tag: DW_TAG_typedef, name: "float4", file: !3, line: 33, baseType: !15)
!15 = !DICompositeType(tag: DW_TAG_array_type, baseType: !9, size: 128, flags: DIFlagVector, elements: !16)
!16 = !{!17}
!17 = !DISubrange(count: 4)
!18 = !DIGlobalVariableExpression(var: !19, expr: !DIExpression())
!19 = distinct !DIGlobalVariable(name: "odd", scope: !2, file: !3, line: 36, type: !20, isLocal: false, isDefinition: true)
!20 = !DIBasicType(name: "_BitInt(13)", size: 16, dataSize: 13, encoding: DW_ATE_signed)
!21 = !DIGlobalVariableExpression(var: !22, expr: !DIExpression())
!22 = distinct !DIGlobalVariable(name: "renamed", linkageName: "other_name", scope: !2, file: !3, line: 37, type: !23, isLocal: false, isDefinition: true)
!23 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed)
!24 = !DIGlobalVariableExpression(var: !25, expr: !DIExpression())
!25 = distinct !DIGlobalVariable(name: "switched", linkageName: "_ZL8switched", scope: !2, file: !3, line: 38, type: !23, isLocal: true, isDefinition: true)
!26 = !DIDerivedType(tag: DW_TAG_variable, name: "defined", scope: !27, file: !3, line: 12, baseType: !23, flags: DIFlagPublic | DIFlagStaticMember)
!27 = distinct !DICompositeType(tag: DW_TAG_class_type, name: "Derived", file: !3, line: 3, size: 512, flags: DIFlagTypePassByReference | DIFlagNonTrivial, elements: !28, vtableHolder: !27, identifier: "_ZTS7Derived")
!28 = !{!29, !42, !46, !47, !49, !52, !55, !58, !26, !61, !62, !65, !70, !75, !77, !78, !80, !83, !85, !91}
!29 = !DIDerivedType(tag: DW_TAG_inheritance, scope: !27, baseType: !30, offset: 24, flags: DIFlagPublic | DIFlagVirtual, extraData: i32 0)
!30 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Base", file: !3, line: 1, size: 128, flags: DIFlagTypePassByReference | DIFlagNonTrivial, elements: !31, vtableHolder: !30, identifier: "_ZTS4Base")
!31 = !{!32, !37, !38}
!32 = !DIDerivedType(tag: DW_TAG_member, name: "_vptr$Base", scope: !3, file: !3, baseType: !33, size: 64, flags: DIFlagArtificial)
!33 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !34, size: 64)
!34 = !DIDerivedType(tag: DW_TAG_pointer_type, name: "__vtbl_ptr_type", baseType: !35, size: 64)
!35 = !DISubroutineType(types: !36)
!36 = !{!23}
!37 = !DIDerivedType(tag: DW_TAG_member, name: "b", scope: !30, file: !3, line: 1, baseType: !23, size: 32, offset: 64)
!38 = !DISubprogram(name: "~Base", linkageName: "_ZN4BaseD4Ev", scope: !30, file: !3, line: 1, type: !39, scopeLine: 1, containingType: !30, virtualIndex: 0, flags: DIFlagPrototyped, spFlags: DISPFlagVirtual | DISPFlagOptimized)
!39 = !DISubroutineType(types: !40)
!40 = !{null, !41}
!41 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !30, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!42 = !DIDerivedType(tag: DW_TAG_inheritance, scope: !27, baseType: !43, offset: 64, flags: DIFlagProtected, extraData: i32 0)
!43 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Other", file: !3, line: 2, size: 32, flags: DIFlagTypePassByValue, elements: !44, identifier: "_ZTS5Other")
!44 = !{!45}
!45 = !DIDerivedType(tag: DW_TAG_member, name: "o", scope: !43, file: !3, line: 2, baseType: !23, size: 32)
!46 = !DIDerivedType(tag: DW_TAG_member, name: "_vptr$Derived", scope: !3, file: !3, baseType: !33, size: 64, flags: DIFlagArtificial)
!47 = !DIDerivedType(tag: DW_TAG_variable, name: "answer", scope: !27, file: !3, line: 7, baseType: !48, flags: DIFlagPublic | DIFlagStaticMember, extraData: i32 42)
!48 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !23)
!49 = !DIDerivedType(tag: DW_TAG_variable, name: "top", scope: !27, file: !3, line: 8, baseType: !50, flags: DIFlagPublic | DIFlagStaticMember, extraData: i8 -56)
!50 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !51)
!51 = !DIBasicType(name: "unsigned char", size: 8, encoding: DW_ATE_unsigned_char)
!52 = !DIDerivedType(tag: DW_TAG_variable, name: "yes", scope: !27, file: !3, line: 9, baseType: !53, flags: DIFlagPublic | DIFlagStaticMember, extraData: i1 true)
!53 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !54)
!54 = !DIBasicType(name: "bool", size: 8, encoding: DW_ATE_boolean)
!55 = !DIDerivedType(tag: DW_TAG_variable, name: "half", scope: !27, file: !3, line: 10, baseType: !56, flags: DIFlagPublic | DIFlagStaticMember, extraData: double 5.000000e-01)
!56 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !57)
!57 = !DIBasicType(name: "double", size: 64, encoding: DW_ATE_float)
!58 = !DIDerivedType(tag: DW_TAG_variable, name: "none", scope: !27, file: !3, line: 11, baseType: !59, flags: DIFlagPublic | DIFlagStaticMember, extraData: i64 -1)
!59 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !60)
!60 = !DIBasicType(name: "unsigned long", size: 64, encoding: DW_ATE_unsigned)
!61 = !DIDerivedType(tag: DW_TAG_member, name: "plain", scope: !27, file: !3, line: 13, baseType: !23, size: 32, offset: 96, flags: DIFlagPublic)
!62 = !DIDerivedType(tag: DW_TAG_variable, name: "negative", scope: !27, file: !3, line: 16, baseType: !63, flags: DIFlagProtected | DIFlagStaticMember, extraData: i64 -3)
!63 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !64)
!64 = !DIBasicType(name: "long", size: 64, encoding: DW_ATE_signed)
!65 = !DIDerivedType(tag: DW_TAG_member, scope: !27, file: !3, line: 17, baseType: !66, size: 32, offset: 128, flags: DIFlagProtected)
!66 = distinct !DICompositeType(tag: DW_TAG_union_type, scope: !27, file: !3, line: 17, size: 32, flags: DIFlagProtected | DIFlagExportSymbols | DIFlagTypePassByValue, elements: !67, identifier: "_ZTSN7DerivedUt_E")
!67 = !{!68, !69}
!68 = !DIDerivedType(tag: DW_TAG_member, name: "i", scope: !66, file: !3, line: 17, baseType: !23, size: 32)
!69 = !DIDerivedType(tag: DW_TAG_member, name: "f", scope: !66, file: !3, line: 17, baseType: !9, size: 32)
!70 = !DIDerivedType(tag: DW_TAG_member, scope: !27, file: !3, line: 18, baseType: !71, size: 16, offset: 160, flags: DIFlagProtected)
!71 = distinct !DICompositeType(tag: DW_TAG_structure_type, scope: !27, file: !3, line: 18, size: 16, flags: DIFlagProtected | DIFlagExportSymbols | DIFlagTypePassByValue, elements: !72, identifier: "_ZTSN7DerivedUt0_E")
!72 = !{!73}
!73 = !DIDerivedType(tag: DW_TAG_member, name: "s", scope: !71, file: !3, line: 18, baseType: !74, size: 16)
!74 = !DIBasicType(name: "short", size: 16, encoding: DW_ATE_signed)
!75 = !DIDerivedType(tag: DW_TAG_member, name: "bits", scope: !27, file: !3, line: 19, baseType: !76, size: 3, offset: 176, flags: DIFlagProtected | DIFlagBitField, extraData: i64 176)
!76 = !DIBasicType(name: "unsigned int", size: 32, encoding: DW_ATE_unsigned)
!77 = !DIDerivedType(tag: DW_TAG_member, name: "more", scope: !27, file: !3, line: 20, baseType: !23, size: 7, offset: 179, flags: DIFlagProtected | DIFlagBitField, extraData: i64 176)
!78 = !DIDerivedType(tag: DW_TAG_member, name: "hidden", scope: !27, file: !3, line: 23, baseType: !79, size: 16, offset: 192)
!79 = !DIDerivedType(tag: DW_TAG_typedef, name: "private_type", scope: !27, file: !3, line: 22, baseType: !74)
!80 = !DIDerivedType(tag: DW_TAG_member, name: "aligned", scope: !27, file: !3, line: 24, baseType: !81, size: 8, align: 128, offset: 256)
!81 = !DIDerivedType(tag: DW_TAG_typedef, name: "protected_type", scope: !27, file: !3, line: 15, baseType: !82, flags: DIFlagProtected)
!82 = !DIBasicType(name: "char", size: 8, encoding: DW_ATE_signed_char)
!83 = !DIDerivedType(tag: DW_TAG_member, name: "wide", scope: !27, file: !3, line: 25, baseType: !84, size: 64, offset: 320)
!84 = !DIDerivedType(tag: DW_TAG_typedef, name: "alias_type", scope: !27, file: !3, line: 6, baseType: !64, flags: DIFlagPublic)
!85 = !DISubprogram(name: "get", linkageName: "_ZNK7Derived3getEv", scope: !27, file: !3, line: 27, type: !86, scopeLine: 27, flags: DIFlagPublic | DIFlagPrototyped, spFlags: DISPFlagOptimized)
!86 = !DISubroutineType(types: !87)
!87 = !{!88, !89}
!88 = !DIDerivedType(tag: DW_TAG_typedef, name: "public_type", scope: !27, file: !3, line: 5, baseType: !23, flags: DIFlagPublic)
!89 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !90, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!90 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !27)
!91 = !DISubprogram(name: "~Derived", linkageName: "_ZN7DerivedD4Ev", scope: !27, file: !3, line: 28, type: !92, scopeLine: 28, containingType: !27, virtualIndex: 0, flags: DIFlagPublic | DIFlagPrototyped, spFlags: DISPFlagVirtual | DISPFlagOptimized)
!92 = !DISubroutineType(types: !93)
!93 = !{null, !94}
!94 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !27, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!95 = !DIGlobalVariableExpression(var: !25, expr: !DIExpression(DW_OP_deref_size, 1, DW_OP_constu, 993, DW_OP_mul, DW_OP_constu, 7, DW_OP_plus, DW_OP_stack_value))
!96 = !{i32 7, !"Dwarf Version", i32 5}
!97 = !{i32 2, !"Debug Info Version", i32 3}
!98 = !{i32 8, !"PIC Level", i32 2}
!99 = !{i32 7, !"PIE Level", i32 2}
!100 = !{i32 7, !"uwtable", i32 2}
!101 = !{i32 7, !"debug-info-assignment-tracking", i1 true}
!102 = !{!"clang"}
!103 = !{!104, !105, i64 0}
!104 = !{!"__libc_errno", !105, i64 0}
!105 = !{!"int", !106, i64 0}
!106 = !{!"omnipotent char", !107, i64 0}
!107 = !{!"Simple C++ TBAA"}
!108 = distinct !DISubprogram(name: "get", linkageName: "_ZNK7Derived3getEv", scope: !27, file: !3, line: 31, type: !86, scopeLine: 31, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, declaration: !85, retainedNodes: !109, keyInstructions: true)
!109 = !{!110}
!110 = !DILocalVariable(name: "this", arg: 1, scope: !108, type: !111, flags: DIFlagArtificial | DIFlagObjectPointer)
!111 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !90, size: 64)
!112 = !DILocation(line: 0, scope: !108)
!113 = !DILocation(line: 31, column: 52, scope: !108)
!114 = !DILocation(line: 31, column: 52, scope: !108, atomGroup: 1, atomRank: 2)
!115 = !{!116, !105, i64 12}
!116 = !{!"_ZTS7Derived", !117, i64 8, !105, i64 12, !106, i64 16, !118, i64 20, !105, i64 22, !105, i64 22, !119, i64 24, !106, i64 32, !120, i64 40}
!117 = !{!"_ZTS5Other", !105, i64 0}
!118 = !{!"_ZTSN7DerivedUt0_E", !119, i64 0}
!119 = !{!"short", !106, i64 0}
!120 = !{!"long", !106, i64 0}
!121 = !DILocation(line: 31, column: 45, scope: !108, atomGroup: 1, atomRank: 1)
!122 = distinct !DISubprogram(name: "set_switched", linkageName: "_Z12set_switchedv", scope: !3, file: !3, line: 39, type: !123, scopeLine: 39, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, keyInstructions: true)
!123 = !DISubroutineType(types: !124)
!124 = !{null}
!125 = !DILocation(line: 39, column: 32, scope: !122, atomGroup: 1, atomRank: 1)
!126 = !DILocation(line: 39, column: 40, scope: !122, atomGroup: 2, atomRank: 1)
!127 = distinct !DISubprogram(name: "get_switched", linkageName: "_Z12get_switchedv", scope: !3, file: !3, line: 40, type: !35, scopeLine: 40, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, keyInstructions: true)
!128 = !DILocation(line: 40, column: 29, scope: !127, atomGroup: 1, atomRank: 2)
!129 = !DILocation(line: 40, column: 22, scope: !127, atomGroup: 1, atomRank: 1)
