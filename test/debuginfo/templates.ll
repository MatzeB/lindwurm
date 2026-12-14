; Template parameters as clang 23 describes them at -O2 -g -fstandalone-debug
; -gtemplate-alias -std=c++20: type parameters (one void), integers of several widths,
; enumerations, floating-point values, addresses of globals and functions, a
; null pointer, a template, packs (one nested and empty) and defaults; on
; structs, a union, a forward declaration, a variable template, a static
; member template, a template alias, a function and a member function.
; The directory is /src.
; ModuleID = 'templates.cpp'
source_filename = "templates.cpp"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%struct.S = type <{ [3 x i32], i8, [3 x i8] }>
%struct.S.0 = type <{ [4 x i64], i16, [6 x i8] }>
%struct.V = type { i32 }
%struct.Real = type { i32 }
%struct.TTP = type { i8 }
%struct.Pack = type { i32 }
%struct.Wide = type { i32 }
%struct.Wide.3 = type { i32 }
%union.Either = type { i64 }
%struct.S.4 = type <{ [2 x float], i8, [3 x i8] }>
%struct.Enums = type { i32 }
%struct.C = type { i8 }

$_Z2tfIiET_S0_ = comdat any

$_ZN1C1mILi9EEEiv = comdat any

$_Z2vtIiE = comdat any

$_ZN6HolderIiE4heldILi4EEE = comdat any

@g = dso_local local_unnamed_addr global i32 0, align 4, !dbg !0
@s1 = dso_local local_unnamed_addr global %struct.S zeroinitializer, align 4, !dbg !17
@s2 = dso_local local_unnamed_addr global %struct.S.0 zeroinitializer, align 8, !dbg !36
@v2 = dso_local local_unnamed_addr global %struct.V zeroinitializer, align 4, !dbg !55
@declared = external local_unnamed_addr global i32, align 4
@real = dso_local local_unnamed_addr global %struct.Real zeroinitializer, align 4, !dbg !75
@ttp = dso_local local_unnamed_addr global %struct.TTP zeroinitializer, align 1, !dbg !87
@pk = dso_local local_unnamed_addr global %struct.Pack zeroinitializer, align 4, !dbg !96
@w = dso_local local_unnamed_addr global %struct.Wide zeroinitializer, align 4, !dbg !108
@limits = dso_local local_unnamed_addr global %struct.Wide.3 zeroinitializer, align 4, !dbg !118
@either = dso_local local_unnamed_addr global %union.Either zeroinitializer, align 8, !dbg !126
@declared_pointer = dso_local local_unnamed_addr global ptr null, align 8, !dbg !134
@al = dso_local local_unnamed_addr global %struct.S.4 zeroinitializer, align 4, !dbg !138
@enums = dso_local local_unnamed_addr global %struct.Enums zeroinitializer, align 4, !dbg !156
@_Z2vtIiE = linkonce_odr dso_local local_unnamed_addr global i32 5, comdat, align 4, !dbg !166
@_ZN6HolderIiE4heldILi4EEE = linkonce_odr dso_local local_unnamed_addr global i32 4, comdat, align 4, !dbg !168

; Function Attrs: mustprogress nofree norecurse nosync nounwind willreturn memory(none) uwtable
define dso_local void @_Z2fnv() local_unnamed_addr #0 !dbg !187 {
  ret void, !dbg !188
}

; Function Attrs: mustprogress nounwind uwtable
define dso_local noundef i32 @_Z3usev() local_unnamed_addr #1 !dbg !189 {
  %1 = alloca %struct.C, align 1, !DIAssignID !194
    #dbg_assign(i1 poison, !192, !DIExpression(), !194, ptr %1, !DIExpression(), !195)
  call void @llvm.lifetime.start.p0(ptr nonnull %1) #4, !dbg !196
  %2 = tail call noundef i32 @_Z2tfIiET_S0_(i32 noundef 3), !dbg !197
  %3 = load i32, ptr @_Z2vtIiE, align 4, !dbg !198, !tbaa !199
  %4 = add nsw i32 %3, %2, !dbg !200
  %5 = call noundef i32 @_ZN1C1mILi9EEEiv(ptr noundef nonnull align 1 dereferenceable(1) %1), !dbg !201
  %6 = add nsw i32 %4, %5, !dbg !202
  %7 = load i32, ptr @_ZN6HolderIiE4heldILi4EEE, align 4, !dbg !203, !tbaa !199
  %8 = add nsw i32 %6, %7, !dbg !204
  %9 = load i32, ptr @declared, align 4, !dbg !205, !tbaa !199
  %10 = add nsw i32 %8, %9, !dbg !206
  call void @llvm.lifetime.end.p0(ptr nonnull %1) #4, !dbg !207
  ret i32 %10, !dbg !208
}

; Function Attrs: mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.start.p0(ptr captures(none)) #2

; Function Attrs: mustprogress noinline nounwind uwtable
define linkonce_odr dso_local noundef i32 @_Z2tfIiET_S0_(i32 noundef %0) local_unnamed_addr #3 comdat !dbg !209 {
    #dbg_value(i32 %0, !213, !DIExpression(), !214)
  %2 = add nsw i32 %0, 1, !dbg !215
  ret i32 %2, !dbg !216
}

; Function Attrs: mustprogress noinline nounwind uwtable
define linkonce_odr dso_local noundef i32 @_ZN1C1mILi9EEEiv(ptr noundef nonnull align 1 dereferenceable(1) %0) local_unnamed_addr #3 comdat align 2 !dbg !217 {
    #dbg_value(ptr %0, !225, !DIExpression(), !227)
  ret i32 9, !dbg !228
}

; Function Attrs: mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.end.p0(ptr captures(none)) #2

attributes #0 = { mustprogress nofree norecurse nosync nounwind willreturn memory(none) uwtable }
attributes #1 = { mustprogress nounwind uwtable }
attributes #2 = { mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }
attributes #3 = { mustprogress noinline nounwind uwtable }
attributes #4 = { nounwind }

!llvm.dbg.cu = !{!2}
!llvm.module.flags = !{!175, !176, !177, !178, !179, !180}
!llvm.ident = !{!181}
!llvm.errno.tbaa = !{!182}

!0 = !DIGlobalVariableExpression(var: !1, expr: !DIExpression())
!1 = distinct !DIGlobalVariable(name: "g", scope: !2, file: !3, line: 3, type: !15, isLocal: false, isDefinition: true)
!2 = distinct !DICompileUnit(language: DW_LANG_C_plus_plus_14, file: !3, producer: "clang", isOptimized: true, runtimeVersion: 0, emissionKind: FullDebug, enums: !4, retainedTypes: !14, globals: !16, splitDebugInlining: false, nameTableKind: None)
!3 = !DIFile(filename: "templates.cpp", directory: "/src", checksumkind: CSK_MD5, checksum: "a32fcc3ca103cbcd3b82ad2da8fb6195")
!4 = !{!5, !10}
!5 = !DICompositeType(tag: DW_TAG_enumeration_type, name: "Kind", file: !3, line: 14, baseType: !6, size: 8, flags: DIFlagEnumClass, elements: !7, identifier: "_ZTS4Kind")
!6 = !DIBasicType(name: "bool", size: 8, encoding: DW_ATE_boolean)
!7 = !{!8, !9}
!8 = !DIEnumerator(name: "no", value: 0, isUnsigned: true)
!9 = !DIEnumerator(name: "yes", value: 1, isUnsigned: true)
!10 = !DICompositeType(tag: DW_TAG_enumeration_type, name: "Wide8", file: !3, line: 15, baseType: !11, size: 8, flags: DIFlagEnumClass, elements: !12, identifier: "_ZTS5Wide8")
!11 = !DIBasicType(name: "unsigned char", size: 8, encoding: DW_ATE_unsigned_char)
!12 = !{!13}
!13 = !DIEnumerator(name: "top", value: 200, isUnsigned: true)
!14 = !{!15}
!15 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed)
!16 = !{!0, !17, !36, !55, !75, !87, !96, !108, !118, !126, !134, !138, !156, !164, !166, !168}
!17 = !DIGlobalVariableExpression(var: !18, expr: !DIExpression())
!18 = distinct !DIGlobalVariable(name: "s1", scope: !2, file: !3, line: 23, type: !19, isLocal: false, isDefinition: true)
!19 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "S<int, 3, char>", file: !3, line: 6, size: 128, flags: DIFlagTypePassByValue, elements: !20, templateParams: !32, identifier: "_ZTS1SIiLi3EcE")
!20 = !{!21, !26, !30}
!21 = !DIDerivedType(tag: DW_TAG_inheritance, scope: !19, baseType: !22, extraData: i32 0)
!22 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Mark<S<int, 3, char> >", file: !3, line: 5, size: 8, flags: DIFlagTypePassByValue, elements: !23, templateParams: !24, identifier: "_ZTS4MarkI1SIiLi3EcEE")
!23 = !{}
!24 = !{!25}
!25 = !DITemplateTypeParameter(name: "T", type: !19)
!26 = !DIDerivedType(tag: DW_TAG_member, name: "t", scope: !19, file: !3, line: 6, baseType: !27, size: 96)
!27 = !DICompositeType(tag: DW_TAG_array_type, baseType: !15, size: 96, elements: !28)
!28 = !{!29}
!29 = !DISubrange(count: 3)
!30 = !DIDerivedType(tag: DW_TAG_member, name: "u", scope: !19, file: !3, line: 6, baseType: !31, size: 8, offset: 96)
!31 = !DIBasicType(name: "char", size: 8, encoding: DW_ATE_signed_char)
!32 = !{!33, !34, !35}
!33 = !DITemplateTypeParameter(name: "T", type: !15)
!34 = !DITemplateValueParameter(name: "N", type: !15, defaulted: true, value: i32 3)
!35 = !DITemplateTypeParameter(name: "U", type: !31, defaulted: true)
!36 = !DIGlobalVariableExpression(var: !37, expr: !DIExpression())
!37 = distinct !DIGlobalVariable(name: "s2", scope: !2, file: !3, line: 24, type: !38, isLocal: false, isDefinition: true)
!38 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "S<long, 4, short>", file: !3, line: 6, size: 320, flags: DIFlagTypePassByValue, elements: !39, templateParams: !51, identifier: "_ZTS1SIlLi4EsE")
!39 = !{!40, !44, !49}
!40 = !DIDerivedType(tag: DW_TAG_inheritance, scope: !38, baseType: !41, extraData: i32 0)
!41 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Mark<S<long, 4, short> >", file: !3, line: 5, size: 8, flags: DIFlagTypePassByValue, elements: !23, templateParams: !42, identifier: "_ZTS4MarkI1SIlLi4EsEE")
!42 = !{!43}
!43 = !DITemplateTypeParameter(name: "T", type: !38)
!44 = !DIDerivedType(tag: DW_TAG_member, name: "t", scope: !38, file: !3, line: 6, baseType: !45, size: 256)
!45 = !DICompositeType(tag: DW_TAG_array_type, baseType: !46, size: 256, elements: !47)
!46 = !DIBasicType(name: "long", size: 64, encoding: DW_ATE_signed)
!47 = !{!48}
!48 = !DISubrange(count: 4)
!49 = !DIDerivedType(tag: DW_TAG_member, name: "u", scope: !38, file: !3, line: 6, baseType: !50, size: 16, offset: 256)
!50 = !DIBasicType(name: "short", size: 16, encoding: DW_ATE_signed)
!51 = !{!52, !53, !54}
!52 = !DITemplateTypeParameter(name: "T", type: !46)
!53 = !DITemplateValueParameter(name: "N", type: !15, value: i32 4)
!54 = !DITemplateTypeParameter(name: "U", type: !50)
!55 = !DIGlobalVariableExpression(var: !56, expr: !DIExpression())
!56 = distinct !DIGlobalVariable(name: "v2", scope: !2, file: !3, line: 26, type: !57, isLocal: false, isDefinition: true)
!57 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "V<(unsigned char)'\\x01', (signed char)'\\x01', false, 7L, &declared, nullptr, nullptr, nullptr>", file: !3, line: 7, size: 32, flags: DIFlagTypePassByValue, elements: !58, templateParams: !60, identifier: "_ZTS1VILh1ELa1ELb0ELl7EXadL_Z8declaredEELPi0ELPFvvE0ELDn0EE")
!58 = !{!59}
!59 = !DIDerivedType(tag: DW_TAG_member, name: "x", scope: !57, file: !3, line: 7, baseType: !15, size: 32)
!60 = !{!61, !62, !64, !65, !66, !68, !69, !73}
!61 = !DITemplateValueParameter(name: "C", type: !11, value: i8 1)
!62 = !DITemplateValueParameter(name: "D", type: !63, value: i8 1)
!63 = !DIBasicType(name: "signed char", size: 8, encoding: DW_ATE_signed_char)
!64 = !DITemplateValueParameter(name: "B", type: !6, value: i1 false)
!65 = !DITemplateValueParameter(name: "L", type: !46, value: i64 7)
!66 = !DITemplateValueParameter(name: "P", type: !67, value: ptr @declared)
!67 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !15, size: 64)
!68 = !DITemplateValueParameter(name: "H", type: !67, value: i8 0)
!69 = !DITemplateValueParameter(name: "F", type: !70, value: i8 0)
!70 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !71, size: 64)
!71 = !DISubroutineType(types: !72)
!72 = !{null}
!73 = !DITemplateValueParameter(name: "Z", type: !74, value: i8 0)
!74 = !DIBasicType(tag: DW_TAG_unspecified_type, name: "decltype(nullptr)")
!75 = !DIGlobalVariableExpression(var: !76, expr: !DIExpression())
!76 = distinct !DIGlobalVariable(name: "real", scope: !2, file: !3, line: 27, type: !77, isLocal: false, isDefinition: true)
!77 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Real<1.500000e+00, -2.000000e+00, 3.000000e+00>", file: !3, line: 8, size: 32, flags: DIFlagTypePassByValue, elements: !78, templateParams: !80, identifier: "_ZTS4RealILd3ff8000000000000ELfc0000000ELe4000c000000000000000EE")
!78 = !{!79}
!79 = !DIDerivedType(tag: DW_TAG_member, name: "x", scope: !77, file: !3, line: 8, baseType: !15, size: 32)
!80 = !{!81, !83, !85}
!81 = !DITemplateValueParameter(name: "D", type: !82, value: double 1.500000e+00)
!82 = !DIBasicType(name: "double", size: 64, encoding: DW_ATE_float)
!83 = !DITemplateValueParameter(name: "F", type: !84, value: float -2.000000e+00)
!84 = !DIBasicType(name: "float", size: 32, encoding: DW_ATE_float)
!85 = !DITemplateValueParameter(name: "X", type: !86, value: x86_fp80 3.000000e+00)
!86 = !DIBasicType(name: "long double", size: 128, encoding: DW_ATE_float)
!87 = !DIGlobalVariableExpression(var: !88, expr: !DIExpression())
!88 = distinct !DIGlobalVariable(name: "ttp", scope: !2, file: !3, line: 28, type: !89, isLocal: false, isDefinition: true)
!89 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "TTP<Mark>", file: !3, line: 9, size: 8, flags: DIFlagTypePassByValue, elements: !90, templateParams: !94, identifier: "_ZTS3TTPI4MarkE")
!90 = !{!91}
!91 = !DIDerivedType(tag: DW_TAG_member, name: "v", scope: !89, file: !3, line: 9, baseType: !92, size: 8)
!92 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Mark<int>", file: !3, line: 5, size: 8, flags: DIFlagTypePassByValue, elements: !23, templateParams: !93, identifier: "_ZTS4MarkIiE")
!93 = !{!33}
!94 = !{!95}
!95 = !DITemplateValueParameter(tag: DW_TAG_GNU_template_template_param, name: "TT", defaulted: true, value: !"Mark")
!96 = !DIGlobalVariableExpression(var: !97, expr: !DIExpression())
!97 = distinct !DIGlobalVariable(name: "pk", scope: !2, file: !3, line: 29, type: !98, isLocal: false, isDefinition: true)
!98 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Pack<int, char, Pack<> >", file: !3, line: 10, size: 32, flags: DIFlagTypePassByValue, elements: !99, templateParams: !101, identifier: "_ZTS4PackIJicS_IJEEEE")
!99 = !{!100}
!100 = !DIDerivedType(tag: DW_TAG_member, name: "x", scope: !98, file: !3, line: 10, baseType: !15, size: 32)
!101 = !{!102}
!102 = !DITemplateValueParameter(tag: DW_TAG_GNU_template_parameter_pack, name: "Ts", value: !103)
!103 = !{!104, !105, !106}
!104 = !DITemplateTypeParameter(type: !15)
!105 = !DITemplateTypeParameter(type: !31)
!106 = !DITemplateTypeParameter(type: !107)
!107 = !DICompositeType(tag: DW_TAG_structure_type, name: "Pack<>", file: !3, line: 10, flags: DIFlagFwdDecl | DIFlagNonTrivial, identifier: "_ZTS4PackIJEE")
!108 = !DIGlobalVariableExpression(var: !109, expr: !DIExpression())
!109 = distinct !DIGlobalVariable(name: "w", scope: !2, file: !3, line: 30, type: !110, isLocal: false, isDefinition: true)
!110 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Wide<(unsigned __int128)1267650600228229401496703205376, (__int128)-5>", file: !3, line: 11, size: 32, flags: DIFlagTypePassByValue, elements: !111, templateParams: !113, identifier: "_ZTS4WideILo1267650600228229401496703205376ELnn5EE")
!111 = !{!112}
!112 = !DIDerivedType(tag: DW_TAG_member, name: "x", scope: !110, file: !3, line: 11, baseType: !15, size: 32)
!113 = !{!114, !116}
!114 = !DITemplateValueParameter(name: "W", type: !115, value: i128 1267650600228229401496703205376)
!115 = !DIBasicType(name: "unsigned __int128", size: 128, encoding: DW_ATE_unsigned)
!116 = !DITemplateValueParameter(name: "N", type: !117, value: i128 -5)
!117 = !DIBasicType(name: "__int128", size: 128, encoding: DW_ATE_signed)
!118 = !DIGlobalVariableExpression(var: !119, expr: !DIExpression())
!119 = distinct !DIGlobalVariable(name: "limits", scope: !2, file: !3, line: 31, type: !120, isLocal: false, isDefinition: true)
!120 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Wide<(unsigned __int128)340282366920938463463374607431768211455, (__int128)-170141183460469231731687303715884105728>", file: !3, line: 11, size: 32, flags: DIFlagTypePassByValue, elements: !121, templateParams: !123, identifier: "_ZTS4WideILo340282366920938463463374607431768211455ELnn170141183460469231731687303715884105728EE")
!121 = !{!122}
!122 = !DIDerivedType(tag: DW_TAG_member, name: "x", scope: !120, file: !3, line: 11, baseType: !15, size: 32)
!123 = !{!124, !125}
!124 = !DITemplateValueParameter(name: "W", type: !115, value: i128 -1)
!125 = !DITemplateValueParameter(name: "N", type: !117, value: i128 -170141183460469231731687303715884105728)
!126 = !DIGlobalVariableExpression(var: !127, expr: !DIExpression())
!127 = distinct !DIGlobalVariable(name: "either", scope: !2, file: !3, line: 32, type: !128, isLocal: false, isDefinition: true)
!128 = distinct !DICompositeType(tag: DW_TAG_union_type, name: "Either<long, void>", file: !3, line: 12, size: 64, flags: DIFlagTypePassByValue, elements: !129, templateParams: !132, identifier: "_ZTS6EitherIlvE")
!129 = !{!130, !131}
!130 = !DIDerivedType(tag: DW_TAG_member, name: "t", scope: !128, file: !3, line: 12, baseType: !46, size: 64)
!131 = !DIDerivedType(tag: DW_TAG_member, name: "i", scope: !128, file: !3, line: 12, baseType: !15, size: 32)
!132 = !{!52, !133}
!133 = !DITemplateTypeParameter(name: "U", type: null, defaulted: true)
!134 = !DIGlobalVariableExpression(var: !135, expr: !DIExpression())
!135 = distinct !DIGlobalVariable(name: "declared_pointer", scope: !2, file: !3, line: 33, type: !136, isLocal: false, isDefinition: true)
!136 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !137, size: 64)
!137 = !DICompositeType(tag: DW_TAG_class_type, name: "Declared<int>", file: !3, line: 13, flags: DIFlagFwdDecl | DIFlagNonTrivial, identifier: "_ZTS8DeclaredIiE")
!138 = !DIGlobalVariableExpression(var: !139, expr: !DIExpression())
!139 = distinct !DIGlobalVariable(name: "al", scope: !2, file: !3, line: 34, type: !140, isLocal: false, isDefinition: true)
!140 = !DIDerivedType(tag: DW_TAG_template_alias, name: "Alias<float>", file: !3, line: 18, baseType: !141, extraData: !155)
!141 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "S<float, 2, char>", file: !3, line: 6, size: 96, flags: DIFlagTypePassByValue, elements: !142, templateParams: !152, identifier: "_ZTS1SIfLi2EcE")
!142 = !{!143, !147, !151}
!143 = !DIDerivedType(tag: DW_TAG_inheritance, scope: !141, baseType: !144, extraData: i32 0)
!144 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Mark<S<float, 2, char> >", file: !3, line: 5, size: 8, flags: DIFlagTypePassByValue, elements: !23, templateParams: !145, identifier: "_ZTS4MarkI1SIfLi2EcEE")
!145 = !{!146}
!146 = !DITemplateTypeParameter(name: "T", type: !141)
!147 = !DIDerivedType(tag: DW_TAG_member, name: "t", scope: !141, file: !3, line: 6, baseType: !148, size: 64)
!148 = !DICompositeType(tag: DW_TAG_array_type, baseType: !84, size: 64, elements: !149)
!149 = !{!150}
!150 = !DISubrange(count: 2)
!151 = !DIDerivedType(tag: DW_TAG_member, name: "u", scope: !141, file: !3, line: 6, baseType: !31, size: 8, offset: 64)
!152 = !{!153, !154, !35}
!153 = !DITemplateTypeParameter(name: "T", type: !84)
!154 = !DITemplateValueParameter(name: "N", type: !15, value: i32 2)
!155 = !{!153}
!156 = !DIGlobalVariableExpression(var: !157, expr: !DIExpression())
!157 = distinct !DIGlobalVariable(name: "enums", scope: !2, file: !3, line: 35, type: !158, isLocal: false, isDefinition: true)
!158 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Enums<(Kind)1, (Wide8)200>", file: !3, line: 16, size: 32, flags: DIFlagTypePassByValue, elements: !159, templateParams: !161, identifier: "_ZTS5EnumsIL4Kind1EL5Wide8200EE")
!159 = !{!160}
!160 = !DIDerivedType(tag: DW_TAG_member, name: "x", scope: !158, file: !3, line: 16, baseType: !15, size: 32)
!161 = !{!162, !163}
!162 = !DITemplateValueParameter(name: "K", type: !5, value: i1 true)
!163 = !DITemplateValueParameter(name: "W", type: !10, value: i8 -56)
!164 = !DIGlobalVariableExpression(var: !165, expr: !DIExpression(DW_OP_constu, 0, DW_OP_stack_value))
!165 = distinct !DIGlobalVariable(name: "hidden", linkageName: "_ZL6hidden", scope: !2, file: !3, line: 2, type: !15, isLocal: true, isDefinition: true)
!166 = !DIGlobalVariableExpression(var: !167, expr: !DIExpression())
!167 = distinct !DIGlobalVariable(name: "vt", linkageName: "_Z2vtIiE", scope: !2, file: !3, line: 17, type: !15, isLocal: false, isDefinition: true, templateParams: !93)
!168 = !DIGlobalVariableExpression(var: !169, expr: !DIExpression())
!169 = distinct !DIGlobalVariable(name: "held", linkageName: "_ZN6HolderIiE4heldILi4EEE", scope: !2, file: !3, line: 20, type: !15, isLocal: false, isDefinition: true, declaration: !170, templateParams: !173)
!170 = !DIDerivedType(tag: DW_TAG_variable, name: "held", scope: !171, file: !3, line: 19, baseType: !15, flags: DIFlagStaticMember)
!171 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Holder<int>", file: !3, line: 19, size: 8, flags: DIFlagTypePassByValue, elements: !172, templateParams: !93, identifier: "_ZTS6HolderIiE")
!172 = !{!170}
!173 = !{!174}
!174 = !DITemplateValueParameter(name: "K", type: !15, value: i32 4)
!175 = !{i32 7, !"Dwarf Version", i32 5}
!176 = !{i32 2, !"Debug Info Version", i32 3}
!177 = !{i32 8, !"PIC Level", i32 2}
!178 = !{i32 7, !"PIE Level", i32 2}
!179 = !{i32 7, !"uwtable", i32 2}
!180 = !{i32 7, !"debug-info-assignment-tracking", i1 true}
!181 = !{!"clang"}
!182 = !{!183, !184, i64 0}
!183 = !{!"__libc_errno", !184, i64 0}
!184 = !{!"int", !185, i64 0}
!185 = !{!"omnipotent char", !186, i64 0}
!186 = !{!"Simple C++ TBAA"}
!187 = distinct !DISubprogram(name: "fn", linkageName: "_Z2fnv", scope: !3, file: !3, line: 4, type: !71, scopeLine: 4, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, keyInstructions: true)
!188 = !DILocation(line: 4, column: 12, scope: !187, atomGroup: 1, atomRank: 1)
!189 = distinct !DISubprogram(name: "use", linkageName: "_Z3usev", scope: !3, file: !3, line: 36, type: !190, scopeLine: 36, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, retainedNodes: !191, keyInstructions: true)
!190 = !DISubroutineType(types: !14)
!191 = !{!192}
!192 = !DILocalVariable(name: "c", scope: !189, file: !3, line: 36, type: !193)
!193 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "C", file: !3, line: 22, size: 8, flags: DIFlagTypePassByValue, elements: !23, identifier: "_ZTS1C")
!194 = distinct !DIAssignID()
!195 = !DILocation(line: 0, scope: !189)
!196 = !DILocation(line: 36, column: 13, scope: !189)
!197 = !DILocation(line: 36, column: 25, scope: !189)
!198 = !DILocation(line: 36, column: 33, scope: !189)
!199 = !{!184, !184, i64 0}
!200 = !DILocation(line: 36, column: 31, scope: !189)
!201 = !DILocation(line: 36, column: 45, scope: !189)
!202 = !DILocation(line: 36, column: 41, scope: !189)
!203 = !DILocation(line: 36, column: 54, scope: !189)
!204 = !DILocation(line: 36, column: 52, scope: !189)
!205 = !DILocation(line: 36, column: 86, scope: !189)
!206 = !DILocation(line: 36, column: 84, scope: !189, atomGroup: 2, atomRank: 2)
!207 = !DILocation(line: 36, column: 96, scope: !189)
!208 = !DILocation(line: 36, column: 18, scope: !189, atomGroup: 2, atomRank: 1)
!209 = distinct !DISubprogram(name: "tf<int>", linkageName: "_Z2tfIiET_S0_", scope: !3, file: !3, line: 21, type: !210, scopeLine: 21, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, templateParams: !93, retainedNodes: !212, keyInstructions: true)
!210 = !DISubroutineType(types: !211)
!211 = !{!15, !15}
!212 = !{!213}
!213 = !DILocalVariable(name: "a", arg: 1, scope: !209, file: !3, line: 21, type: !15)
!214 = !DILocation(line: 0, scope: !209)
!215 = !DILocation(line: 21, column: 67, scope: !209, atomGroup: 1, atomRank: 2)
!216 = !DILocation(line: 21, column: 58, scope: !209, atomGroup: 1, atomRank: 1)
!217 = distinct !DISubprogram(name: "m<9>", linkageName: "_ZN1C1mILi9EEEiv", scope: !193, file: !3, line: 22, type: !218, scopeLine: 22, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, templateParams: !222, declaration: !221, retainedNodes: !224, keyInstructions: true)
!218 = !DISubroutineType(types: !219)
!219 = !{!15, !220}
!220 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !193, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!221 = !DISubprogram(name: "m<9>", linkageName: "_ZN1C1mILi9EEEiv", scope: !193, file: !3, line: 22, type: !218, scopeLine: 22, flags: DIFlagPrototyped, spFlags: DISPFlagOptimized, templateParams: !222)
!222 = !{!223}
!223 = !DITemplateValueParameter(name: "K", type: !15, value: i32 9)
!224 = !{!225}
!225 = !DILocalVariable(name: "this", arg: 1, scope: !217, type: !226, flags: DIFlagArtificial | DIFlagObjectPointer)
!226 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !193, size: 64)
!227 = !DILocation(line: 0, scope: !217)
!228 = !DILocation(line: 22, column: 65, scope: !217, atomGroup: 1, atomRank: 1)
