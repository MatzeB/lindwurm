; Debug information as clang 23 writes it for C at -O2 -g (DWARF 5): base,
; pointer, typedef, const, volatile, restrict, bit-field, anonymous and
; flexible-array struct members, a union, an enumeration with negative
; values, arrays, a variadic definition with va_list, a thread-local and
; an internal global, a function pointer array, a static function and a
; noreturn one. The directory is /src.
; ModuleID = 'types.c'
source_filename = "types.c"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%struct.flags = type { i8, i32 }
%struct.__va_list_tag = type { i32, i32, ptr, ptr }

@matrix = dso_local local_unnamed_addr global [2 x [3 x i32]] [[3 x i32] [i32 1, i32 2, i32 3], [3 x i32] [i32 4, i32 5, i32 6]], align 16, !dbg !0
@tls_counter = dso_local thread_local local_unnamed_addr global i32 0, align 4, !dbg !13
@global_flags = dso_local local_unnamed_addr global %struct.flags zeroinitializer, align 4, !dbg !15
@handlers = dso_local local_unnamed_addr global [4 x ptr] zeroinitializer, align 16, !dbg !23

; Function Attrs: nofree norecurse nosync nounwind uwtable
define dso_local i32 @sum(i32 noundef %0, ...) local_unnamed_addr #0 !dbg !73 {
  %2 = alloca [1 x %struct.__va_list_tag], align 16, !DIAssignID !95
    #dbg_assign(i1 poison, !78, !DIExpression(), !95, ptr %2, !DIExpression(), !96)
    #dbg_value(i32 %0, !77, !DIExpression(), !96)
  call void @llvm.lifetime.start.p0(ptr nonnull %2) #9, !dbg !97
  call void @llvm.va_start.p0(ptr nonnull %2), !dbg !98
    #dbg_value(i32 0, !93, !DIExpression(), !99)
    #dbg_value(i32 0, !92, !DIExpression(), !96)
  %3 = icmp sgt i32 %0, 0, !dbg !100
  br i1 %3, label %4, label %32, !dbg !102

4:                                                ; preds = %1
  %5 = load i32, ptr %2, align 16
  %6 = getelementptr inbounds nuw i8, ptr %2, i64 8
  %7 = getelementptr inbounds nuw i8, ptr %2, i64 16
  %8 = load ptr, ptr %7, align 16
  %9 = load ptr, ptr %6, align 8
  %10 = and i32 %0, 1, !dbg !103
  %11 = icmp eq i32 %0, 1, !dbg !103
  br i1 %11, label %16, label %12, !dbg !103

12:                                               ; preds = %4
  %13 = and i32 %0, 2147483646, !dbg !102
  br label %38, !dbg !102

14:                                               ; preds = %63
  %15 = icmp eq i32 %10, 0, !dbg !104
  br i1 %15, label %32, label %16, !dbg !104

16:                                               ; preds = %14, %4
  %17 = phi ptr [ %9, %4 ], [ %64, %14 ]
  %18 = phi i32 [ 0, %4 ], [ %68, %14 ]
  %19 = phi i32 [ %5, %4 ], [ %65, %14 ]
  %20 = trunc i32 %0 to i1, !dbg !104
  call void @llvm.assume(i1 %20), !dbg !104
    #dbg_value(i32 poison, !93, !DIExpression(), !99)
    #dbg_value(i32 %18, !92, !DIExpression(), !96)
  %21 = icmp ult i32 %19, 41, !dbg !104
  br i1 %21, label %24, label %22, !dbg !104

22:                                               ; preds = %16
  %23 = getelementptr i8, ptr %17, i64 8, !dbg !104
  store ptr %23, ptr %6, align 8, !dbg !104, !DIAssignID !105
    #dbg_assign(ptr %23, !78, !DIExpression(DW_OP_LLVM_fragment, 64, 64), !105, ptr %6, !DIExpression(), !96)
  br label %28, !dbg !104

24:                                               ; preds = %16
  %25 = zext nneg i32 %19 to i64, !dbg !104
  %26 = getelementptr i8, ptr %8, i64 %25, !dbg !104
  %27 = add nuw nsw i32 %19, 8, !dbg !104
  store i32 %27, ptr %2, align 16, !dbg !104, !DIAssignID !106
    #dbg_assign(i32 %27, !78, !DIExpression(DW_OP_LLVM_fragment, 0, 32), !106, ptr %2, !DIExpression(), !96)
  br label %28, !dbg !104

28:                                               ; preds = %24, %22
  %29 = phi ptr [ %26, %24 ], [ %17, %22 ], !dbg !104
  %30 = load i32, ptr %29, align 4, !dbg !104, !tbaa !107
  %31 = add nsw i32 %30, %18, !dbg !108
    #dbg_value(i32 %31, !92, !DIExpression(), !96)
    #dbg_value(i32 poison, !93, !DIExpression(DW_OP_plus_uconst, 1, DW_OP_stack_value), !99)
  br label %32, !dbg !109

32:                                               ; preds = %28, %14, %1
  %33 = phi i32 [ 0, %1 ], [ %68, %14 ], [ %31, %28 ], !dbg !96
  call void @llvm.va_end.p0(ptr nonnull %2), !dbg !109
  %34 = call align 4 ptr @llvm.threadlocal.address.p0(ptr align 4 @tls_counter), !dbg !110
  %35 = load i32, ptr %34, align 4, !dbg !111, !tbaa !107
  %36 = add nsw i32 %35, 1, !dbg !112
  store i32 %36, ptr %34, align 4, !dbg !113, !tbaa !107
  %37 = add nsw i32 %35, %33, !dbg !114
  call void @llvm.lifetime.end.p0(ptr nonnull %2) #9, !dbg !115
  ret i32 %37, !dbg !116

38:                                               ; preds = %63, %12
  %39 = phi ptr [ %9, %12 ], [ %64, %63 ]
  %40 = phi i32 [ 0, %12 ], [ %68, %63 ]
  %41 = phi i32 [ %5, %12 ], [ %65, %63 ]
  %42 = phi i32 [ 0, %12 ], [ %69, %63 ]
    #dbg_value(i32 poison, !93, !DIExpression(), !99)
    #dbg_value(i32 %40, !92, !DIExpression(), !96)
  %43 = icmp ult i32 %41, 41, !dbg !104
  br i1 %43, label %44, label %48, !dbg !104

44:                                               ; preds = %38
  %45 = zext nneg i32 %41 to i64, !dbg !104
  %46 = getelementptr i8, ptr %8, i64 %45, !dbg !104
  %47 = add nuw nsw i32 %41, 8, !dbg !104
  store i32 %47, ptr %2, align 16, !dbg !104, !DIAssignID !106
    #dbg_assign(i32 %47, !78, !DIExpression(DW_OP_LLVM_fragment, 0, 32), !106, ptr %2, !DIExpression(), !96)
  br label %50, !dbg !104

48:                                               ; preds = %38
  %49 = getelementptr i8, ptr %39, i64 8, !dbg !104
  store ptr %49, ptr %6, align 8, !dbg !104, !DIAssignID !105
    #dbg_assign(ptr %49, !78, !DIExpression(DW_OP_LLVM_fragment, 64, 64), !105, ptr %6, !DIExpression(), !96)
  br label %50, !dbg !104

50:                                               ; preds = %48, %44
  %51 = phi ptr [ %39, %44 ], [ %49, %48 ]
  %52 = phi i32 [ %47, %44 ], [ %41, %48 ]
  %53 = phi ptr [ %46, %44 ], [ %39, %48 ], !dbg !104
  %54 = load i32, ptr %53, align 4, !dbg !104, !tbaa !107
  %55 = add nsw i32 %54, %40, !dbg !117
    #dbg_value(i32 %55, !92, !DIExpression(), !96)
    #dbg_value(i32 poison, !93, !DIExpression(DW_OP_plus_uconst, 1, DW_OP_stack_value), !99)
  %56 = icmp ult i32 %52, 41, !dbg !104
  br i1 %56, label %59, label %57, !dbg !104

57:                                               ; preds = %50
  %58 = getelementptr i8, ptr %51, i64 8, !dbg !104
  store ptr %58, ptr %6, align 8, !dbg !104, !DIAssignID !105
    #dbg_assign(ptr %58, !78, !DIExpression(DW_OP_LLVM_fragment, 64, 64), !105, ptr %6, !DIExpression(), !96)
  br label %63, !dbg !104

59:                                               ; preds = %50
  %60 = zext nneg i32 %52 to i64, !dbg !104
  %61 = getelementptr i8, ptr %8, i64 %60, !dbg !104
  %62 = add nuw nsw i32 %52, 8, !dbg !104
  store i32 %62, ptr %2, align 16, !dbg !104, !DIAssignID !106
    #dbg_assign(i32 %62, !78, !DIExpression(DW_OP_LLVM_fragment, 0, 32), !106, ptr %2, !DIExpression(), !96)
  br label %63, !dbg !104

63:                                               ; preds = %59, %57
  %64 = phi ptr [ %51, %59 ], [ %58, %57 ]
  %65 = phi i32 [ %62, %59 ], [ %52, %57 ]
  %66 = phi ptr [ %61, %59 ], [ %51, %57 ], !dbg !104
  %67 = load i32, ptr %66, align 4, !dbg !104, !tbaa !107
  %68 = add nsw i32 %67, %55, !dbg !118
    #dbg_value(i32 %68, !92, !DIExpression(), !96)
    #dbg_value(i32 poison, !93, !DIExpression(DW_OP_plus_uconst, 2, DW_OP_stack_value), !99)
  %69 = add i32 %42, 2, !dbg !119
  %70 = icmp eq i32 %69, %13, !dbg !119
  br i1 %70, label %14, label %38, !dbg !119, !llvm.loop !120
}

; Function Attrs: mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.start.p0(ptr captures(none)) #1

; Function Attrs: mustprogress nocallback nofree nosync nounwind willreturn
declare void @llvm.va_start.p0(ptr) #2

; Function Attrs: mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.end.p0(ptr captures(none)) #1

; Function Attrs: mustprogress nocallback nofree nosync nounwind willreturn
declare void @llvm.va_end.p0(ptr) #2

; Function Attrs: mustprogress nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare nonnull ptr @llvm.threadlocal.address.p0(ptr nonnull) #3

; Function Attrs: nofree norecurse nosync nounwind memory(read, inaccessiblemem: none, target_mem: none) uwtable
define dso_local i64 @length(ptr nofree noundef readonly captures(address_is_null) %0) local_unnamed_addr #4 !dbg !123 {
    #dbg_value(ptr %0, !129, !DIExpression(), !131)
    #dbg_value(i64 0, !130, !DIExpression(), !131)
  %2 = icmp eq ptr %0, null, !dbg !132
  br i1 %2, label %9, label %3, !dbg !133

3:                                                ; preds = %1, %3
  %4 = phi i64 [ %6, %3 ], [ 0, %1 ]
  %5 = phi ptr [ %7, %3 ], [ %0, %1 ]
    #dbg_value(i64 %4, !130, !DIExpression(), !131)
    #dbg_value(ptr %5, !129, !DIExpression(), !131)
  %6 = add i64 %4, 1, !dbg !134
    #dbg_value(i64 %6, !130, !DIExpression(), !131)
  %7 = load ptr, ptr %5, align 8, !dbg !136, !tbaa !137
    #dbg_value(ptr %7, !129, !DIExpression(), !131)
  %8 = icmp eq ptr %7, null, !dbg !140
  br i1 %8, label %9, label %3, !dbg !141, !llvm.loop !142

9:                                                ; preds = %3, %1
  %10 = phi i64 [ 0, %1 ], [ %6, %3 ], !dbg !131
  ret i64 %10, !dbg !145
}

; Function Attrs: mustprogress nofree norecurse nosync nounwind willreturn memory(read, inaccessiblemem: none, target_mem: none) uwtable
define dso_local i32 @use_flags(ptr nofree noundef readonly captures(none) %0, i64 %1, i32 noundef %2) local_unnamed_addr #5 !dbg !146 {
    #dbg_value(i64 %1, !159, !DIExpression(), !161)
    #dbg_value(ptr %0, !158, !DIExpression(), !161)
    #dbg_value(i32 %2, !160, !DIExpression(), !161)
  %4 = load i8, ptr %0, align 4, !dbg !162
  %5 = and i8 %4, 7, !dbg !162
  %6 = lshr i8 %4, 3, !dbg !163
  %7 = add nuw nsw i8 %5, %6, !dbg !164
  %8 = zext nneg i8 %7 to i32, !dbg !164
  %9 = trunc i64 %1 to i32, !dbg !165
  %10 = load i32, ptr getelementptr inbounds nuw (i8, ptr @matrix, i64 20), align 4, !dbg !166, !tbaa !107
  %11 = add i32 %2, %9, !dbg !167
  %12 = add i32 %11, %10, !dbg !168
  %13 = add i32 %12, %8, !dbg !169
  ret i32 %13, !dbg !170
}

; Function Attrs: cold noreturn nounwind memory(inaccessiblemem: write) uwtable
define dso_local void @stop() local_unnamed_addr #6 !dbg !171 {
  tail call void @llvm.trap(), !dbg !174
  unreachable, !dbg !175
}

; Function Attrs: cold noreturn nounwind memory(inaccessiblemem: write)
declare void @llvm.trap() #7

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(inaccessiblemem: write)
declare void @llvm.assume(i1 noundef) #8

attributes #0 = { nofree norecurse nosync nounwind uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #1 = { mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }
attributes #2 = { mustprogress nocallback nofree nosync nounwind willreturn }
attributes #3 = { mustprogress nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #4 = { nofree norecurse nosync nounwind memory(read, inaccessiblemem: none, target_mem: none) uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #5 = { mustprogress nofree norecurse nosync nounwind willreturn memory(read, inaccessiblemem: none, target_mem: none) uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #6 = { cold noreturn nounwind memory(inaccessiblemem: write) uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #7 = { cold noreturn nounwind memory(inaccessiblemem: write) }
attributes #8 = { nocallback nofree nosync nounwind willreturn memory(inaccessiblemem: write) }
attributes #9 = { nounwind }

!llvm.dbg.cu = !{!2}
!llvm.module.flags = !{!60, !61, !62, !63, !64, !65, !66}
!llvm.ident = !{!67}
!llvm.errno.tbaa = !{!68}

!0 = !DIGlobalVariableExpression(var: !1, expr: !DIExpression())
!1 = distinct !DIGlobalVariable(name: "matrix", scope: !2, file: !3, line: 13, type: !56, isLocal: false, isDefinition: true)
!2 = distinct !DICompileUnit(language: DW_LANG_C11, file: !3, producer: "clang version 23.1.0", isOptimized: true, runtimeVersion: 0, emissionKind: FullDebug, enums: !4, retainedTypes: !11, globals: !12, splitDebugInlining: false, nameTableKind: None)
!3 = !DIFile(filename: "types.c", directory: "/src", checksumkind: CSK_MD5, checksum: "074a9ca19bbcdd31bc2c80ce56ced2fc")
!4 = !{!5}
!5 = !DICompositeType(tag: DW_TAG_enumeration_type, name: "state", file: !3, line: 11, baseType: !6, size: 32, elements: !7)
!6 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed)
!7 = !{!8, !9, !10}
!8 = !DIEnumerator(name: "IDLE", value: -1)
!9 = !DIEnumerator(name: "RUNNING", value: 1)
!10 = !DIEnumerator(name: "DONE", value: 2147483647)
!11 = !{!6}
!12 = !{!0, !13, !15, !23, !34}
!13 = !DIGlobalVariableExpression(var: !14, expr: !DIExpression())
!14 = distinct !DIGlobalVariable(name: "tls_counter", scope: !2, file: !3, line: 12, type: !6, isLocal: false, isDefinition: true)
!15 = !DIGlobalVariableExpression(var: !16, expr: !DIExpression())
!16 = distinct !DIGlobalVariable(name: "global_flags", scope: !2, file: !3, line: 14, type: !17, isLocal: false, isDefinition: true)
!17 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "flags", file: !3, line: 3, size: 64, elements: !18)
!18 = !{!19, !21, !22}
!19 = !DIDerivedType(tag: DW_TAG_member, name: "a", scope: !17, file: !3, line: 3, baseType: !20, size: 3, flags: DIFlagBitField, extraData: i64 0)
!20 = !DIBasicType(name: "unsigned int", size: 32, encoding: DW_ATE_unsigned)
!21 = !DIDerivedType(tag: DW_TAG_member, name: "b", scope: !17, file: !3, line: 3, baseType: !20, size: 5, offset: 3, flags: DIFlagBitField, extraData: i64 0)
!22 = !DIDerivedType(tag: DW_TAG_member, name: "c", scope: !17, file: !3, line: 3, baseType: !6, size: 32, offset: 32)
!23 = !DIGlobalVariableExpression(var: !24, expr: !DIExpression())
!24 = distinct !DIGlobalVariable(name: "handlers", scope: !2, file: !3, line: 15, type: !25, isLocal: false, isDefinition: true)
!25 = !DICompositeType(tag: DW_TAG_array_type, baseType: !26, size: 256, elements: !32)
!26 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !27, size: 64)
!27 = !DISubroutineType(types: !28)
!28 = !{!6, !6, !29, null}
!29 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !30, size: 64)
!30 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !31)
!31 = !DIBasicType(name: "char", size: 8, encoding: DW_ATE_signed_char)
!32 = !{!33}
!33 = !DISubrange(count: 4)
!34 = !DIGlobalVariableExpression(var: !35, expr: !DIExpression(DW_OP_constu, 0, DW_OP_stack_value))
!35 = distinct !DIGlobalVariable(name: "last", scope: !2, file: !3, line: 16, type: !36, isLocal: true, isDefinition: true)
!36 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !37, size: 64)
!37 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !38)
!38 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "node", file: !3, line: 4, size: 192, elements: !39)
!39 = !{!40, !42, !47, !52}
!40 = !DIDerivedType(tag: DW_TAG_member, name: "next", scope: !38, file: !3, line: 5, baseType: !41, size: 64)
!41 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !38, size: 64)
!42 = !DIDerivedType(tag: DW_TAG_member, name: "data", scope: !38, file: !3, line: 6, baseType: !43, size: 64, offset: 64)
!43 = !DIDerivedType(tag: DW_TAG_restrict_type, baseType: !44)
!44 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !45, size: 64)
!45 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !46)
!46 = !DIDerivedType(tag: DW_TAG_volatile_type, baseType: !6)
!47 = !DIDerivedType(tag: DW_TAG_member, name: "pos", scope: !38, file: !3, line: 7, baseType: !48, size: 64, offset: 128)
!48 = distinct !DICompositeType(tag: DW_TAG_structure_type, scope: !38, file: !3, line: 7, size: 64, elements: !49)
!49 = !{!50, !51}
!50 = !DIDerivedType(tag: DW_TAG_member, name: "x", scope: !48, file: !3, line: 7, baseType: !6, size: 32)
!51 = !DIDerivedType(tag: DW_TAG_member, name: "y", scope: !48, file: !3, line: 7, baseType: !6, size: 32, offset: 32)
!52 = !DIDerivedType(tag: DW_TAG_member, name: "name", scope: !38, file: !3, line: 8, baseType: !53, offset: 192)
!53 = !DICompositeType(tag: DW_TAG_array_type, baseType: !31, elements: !54)
!54 = !{!55}
!55 = !DISubrange(count: -1)
!56 = !DICompositeType(tag: DW_TAG_array_type, baseType: !6, size: 192, elements: !57)
!57 = !{!58, !59}
!58 = !DISubrange(count: 2)
!59 = !DISubrange(count: 3)
!60 = !{i32 7, !"Dwarf Version", i32 5}
!61 = !{i32 2, !"Debug Info Version", i32 3}
!62 = !{i32 8, !"PIC Level", i32 2}
!63 = !{i32 7, !"PIE Level", i32 2}
!64 = !{i32 7, !"uwtable", i32 2}
!65 = !{i32 7, !"frame-pointer", i32 2}
!66 = !{i32 7, !"debug-info-assignment-tracking", i1 true}
!67 = !{!"clang version 23.1.0"}
!68 = !{!69, !70, i64 0}
!69 = !{!"__libc_errno", !70, i64 0}
!70 = !{!"int", !71, i64 0}
!71 = !{!"omnipotent char", !72, i64 0}
!72 = !{!"Simple C/C++ TBAA"}
!73 = distinct !DISubprogram(name: "sum", scope: !3, file: !3, line: 23, type: !74, scopeLine: 23, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, retainedNodes: !76, keyInstructions: true)
!74 = !DISubroutineType(types: !75)
!75 = !{!6, !6, null}
!76 = !{!77, !78, !92, !93}
!77 = !DILocalVariable(name: "count", arg: 1, scope: !73, file: !3, line: 23, type: !6)
!78 = !DILocalVariable(name: "ap", scope: !73, file: !3, line: 24, type: !79)
!79 = !DIDerivedType(tag: DW_TAG_typedef, name: "va_list", file: !80, line: 12, baseType: !81)
!80 = !DIFile(filename: "/include/__stdarg_va_list.h", directory: "", checksumkind: CSK_MD5, checksum: "7bd78a282b99fcfe41a9e3c566d14f7d")
!81 = !DIDerivedType(tag: DW_TAG_typedef, name: "__builtin_va_list", file: !3, baseType: !82)
!82 = !DICompositeType(tag: DW_TAG_array_type, baseType: !83, size: 192, elements: !90)
!83 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "__va_list_tag", size: 192, elements: !84)
!84 = !{!85, !86, !87, !89}
!85 = !DIDerivedType(tag: DW_TAG_member, name: "gp_offset", scope: !83, file: !3, line: 24, baseType: !20, size: 32)
!86 = !DIDerivedType(tag: DW_TAG_member, name: "fp_offset", scope: !83, file: !3, line: 24, baseType: !20, size: 32, offset: 32)
!87 = !DIDerivedType(tag: DW_TAG_member, name: "overflow_arg_area", scope: !83, file: !3, line: 24, baseType: !88, size: 64, offset: 64)
!88 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: null, size: 64)
!89 = !DIDerivedType(tag: DW_TAG_member, name: "reg_save_area", scope: !83, file: !3, line: 24, baseType: !88, size: 64, offset: 128)
!90 = !{!91}
!91 = !DISubrange(count: 1)
!92 = !DILocalVariable(name: "total", scope: !73, file: !3, line: 26, type: !6)
!93 = !DILocalVariable(name: "i", scope: !94, file: !3, line: 27, type: !6)
!94 = distinct !DILexicalBlock(scope: !73, file: !3, line: 27, column: 3)
!95 = distinct !DIAssignID()
!96 = !DILocation(line: 0, scope: !73)
!97 = !DILocation(line: 24, column: 3, scope: !73)
!98 = !DILocation(line: 25, column: 3, scope: !73)
!99 = !DILocation(line: 0, scope: !94)
!100 = !DILocation(line: 27, column: 21, scope: !101, atomGroup: 11, atomRank: 1)
!101 = distinct !DILexicalBlock(scope: !94, file: !3, line: 27, column: 3)
!102 = !DILocation(line: 27, column: 3, scope: !94, atomGroup: 12, atomRank: 1)
!103 = !DILocation(line: 27, column: 3, scope: !94)
!104 = !DILocation(line: 28, column: 14, scope: !101)
!105 = distinct !DIAssignID()
!106 = distinct !DIAssignID()
!107 = !{!70, !70, i64 0}
!108 = !DILocation(line: 28, column: 11, scope: !101, atomGroup: 15, atomRank: 2)
!109 = !DILocation(line: 29, column: 3, scope: !73)
!110 = !DILocation(line: 30, column: 18, scope: !73)
!111 = !DILocation(line: 30, column: 29, scope: !73)
!112 = !DILocation(line: 30, column: 29, scope: !73, atomGroup: 9, atomRank: 2)
!113 = !DILocation(line: 30, column: 29, scope: !73, atomGroup: 9, atomRank: 1)
!114 = !DILocation(line: 30, column: 16, scope: !73, atomGroup: 10, atomRank: 2)
!115 = !DILocation(line: 31, column: 1, scope: !73)
!116 = !DILocation(line: 30, column: 3, scope: !73, atomGroup: 10, atomRank: 1)
!117 = !DILocation(line: 28, column: 11, scope: !101, atomGroup: 5, atomRank: 2)
!118 = !DILocation(line: 28, column: 11, scope: !101, atomGroup: 19, atomRank: 2)
!119 = !DILocation(line: 27, column: 3, scope: !94, atomGroup: 22, atomRank: 1)
!120 = distinct !{!120, !103, !121, !122}
!121 = !DILocation(line: 28, column: 14, scope: !94)
!122 = !{!"llvm.loop.mustprogress"}
!123 = distinct !DISubprogram(name: "length", scope: !3, file: !3, line: 33, type: !124, scopeLine: 33, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, retainedNodes: !128, keyInstructions: true)
!124 = !DISubroutineType(types: !125)
!125 = !{!126, !36}
!126 = !DIDerivedType(tag: DW_TAG_typedef, name: "size_t", file: !3, line: 2, baseType: !127)
!127 = !DIBasicType(name: "unsigned long", size: 64, encoding: DW_ATE_unsigned)
!128 = !{!129, !130}
!129 = !DILocalVariable(name: "n", arg: 1, scope: !123, file: !3, line: 33, type: !36)
!130 = !DILocalVariable(name: "k", scope: !123, file: !3, line: 34, type: !126)
!131 = !DILocation(line: 0, scope: !123)
!132 = !DILocation(line: 35, column: 3, scope: !123, atomGroup: 13, atomRank: 1)
!133 = !DILocation(line: 35, column: 3, scope: !123, atomGroup: 14, atomRank: 1)
!134 = !DILocation(line: 36, column: 6, scope: !135, atomGroup: 4, atomRank: 2)
!135 = distinct !DILexicalBlock(scope: !123, file: !3, line: 35, column: 13)
!136 = !DILocation(line: 37, column: 12, scope: !135, atomGroup: 5, atomRank: 2)
!137 = !{!138, !138, i64 0}
!138 = !{!"p1 _ZTS4node", !139, i64 0}
!139 = !{!"any pointer", !71, i64 0}
!140 = !DILocation(line: 35, column: 3, scope: !123, atomGroup: 2, atomRank: 1)
!141 = !DILocation(line: 35, column: 3, scope: !123, atomGroup: 3, atomRank: 1)
!142 = distinct !{!142, !143, !144, !122}
!143 = !DILocation(line: 35, column: 3, scope: !123)
!144 = !DILocation(line: 38, column: 3, scope: !123)
!145 = !DILocation(line: 39, column: 3, scope: !123, atomGroup: 7, atomRank: 1)
!146 = distinct !DISubprogram(name: "use_flags", scope: !3, file: !3, line: 42, type: !147, scopeLine: 42, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, retainedNodes: !157, keyInstructions: true)
!147 = !DISubroutineType(types: !148)
!148 = !{!6, !149, !150, !5}
!149 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !17, size: 64)
!150 = distinct !DICompositeType(tag: DW_TAG_union_type, name: "value", file: !3, line: 10, size: 64, elements: !151)
!151 = !{!152, !154, !156}
!152 = !DIDerivedType(tag: DW_TAG_member, name: "l", scope: !150, file: !3, line: 10, baseType: !153, size: 64)
!153 = !DIBasicType(name: "long", size: 64, encoding: DW_ATE_signed)
!154 = !DIDerivedType(tag: DW_TAG_member, name: "d", scope: !150, file: !3, line: 10, baseType: !155, size: 64)
!155 = !DIBasicType(name: "double", size: 64, encoding: DW_ATE_float)
!156 = !DIDerivedType(tag: DW_TAG_member, name: "p", scope: !150, file: !3, line: 10, baseType: !88, size: 64)
!157 = !{!158, !159, !160}
!158 = !DILocalVariable(name: "f", arg: 1, scope: !146, file: !3, line: 42, type: !149)
!159 = !DILocalVariable(name: "v", arg: 2, scope: !146, file: !3, line: 42, type: !150)
!160 = !DILocalVariable(name: "s", arg: 3, scope: !146, file: !3, line: 42, type: !5)
!161 = !DILocation(line: 0, scope: !146)
!162 = !DILocation(line: 43, column: 13, scope: !146)
!163 = !DILocation(line: 43, column: 20, scope: !146)
!164 = !DILocation(line: 43, column: 15, scope: !146)
!165 = !DILocation(line: 43, column: 24, scope: !146)
!166 = !DILocation(line: 43, column: 39, scope: !146)
!167 = !DILocation(line: 43, column: 22, scope: !146)
!168 = !DILocation(line: 43, column: 33, scope: !146)
!169 = !DILocation(line: 43, column: 37, scope: !146, atomGroup: 1, atomRank: 2)
!170 = !DILocation(line: 43, column: 3, scope: !146, atomGroup: 1, atomRank: 1)
!171 = distinct !DISubprogram(name: "stop", scope: !3, file: !3, line: 46, type: !172, scopeLine: 46, flags: DIFlagPrototyped | DIFlagNoReturn | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, keyInstructions: true)
!172 = !DISubroutineType(types: !173)
!173 = !{null}
!174 = !DILocation(line: 46, column: 29, scope: !171)
!175 = !DILocation(line: 46, column: 47, scope: !171, atomGroup: 1, atomRank: 1)
