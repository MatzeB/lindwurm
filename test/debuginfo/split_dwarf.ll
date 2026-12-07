; Split DWARF input as clang 23 writes it for C at -O2 -gdwarf-5
; -gsplit-dwarf: a struct behind a typedef, an internal, a thread-local
; and an external global, pointer and by-value parameters. The unit's
; splitDebugFilename ("split.dwo") is metadata only: the .dwo name comes
; from --split-dwarf-file. The directory is /src.
; ModuleID = 'split.c'
source_filename = "split.c"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%struct.point = type { i32, i32 }

@origin = global %struct.point { i32 1, i32 2 }, align 4, !dbg !0
@calls = internal unnamed_addr global i32 0, align 4, !dbg !7
@depth = thread_local local_unnamed_addr global i32 0, align 4, !dbg !9

; Function Attrs: mustprogress nofree noinline norecurse nosync nounwind willreturn memory(readwrite, argmem: read, inaccessiblemem: none, target_mem: none) uwtable
define i32 @dot(ptr nofree noundef readonly captures(none) %0, ptr nofree noundef readonly captures(none) %1) local_unnamed_addr #0 !dbg !29 {
    #dbg_value(ptr %0, !35, !DIExpression(), !37)
    #dbg_value(ptr %1, !36, !DIExpression(), !37)
  %3 = load i32, ptr @calls, align 4, !dbg !38, !tbaa !39
  %4 = add i32 %3, 1, !dbg !40
  store i32 %4, ptr @calls, align 4, !dbg !41, !tbaa !39
  %5 = load i32, ptr %0, align 4, !dbg !42, !tbaa !43
  %6 = load i32, ptr %1, align 4, !dbg !45, !tbaa !43
  %7 = mul i32 %6, %5, !dbg !46
  %8 = getelementptr inbounds nuw i8, ptr %0, i64 4, !dbg !47
  %9 = load i32, ptr %8, align 4, !dbg !47, !tbaa !48
  %10 = getelementptr inbounds nuw i8, ptr %1, i64 4, !dbg !49
  %11 = load i32, ptr %10, align 4, !dbg !49, !tbaa !48
  %12 = mul i32 %11, %9, !dbg !50
  %13 = add i32 %12, %7, !dbg !51
  ret i32 %13, !dbg !52
}

; Function Attrs: mustprogress nofree noinline norecurse nosync nounwind willreturn memory(readwrite, inaccessiblemem: none, target_mem: none) uwtable
define i32 @norm1(i64 %0) local_unnamed_addr #1 !dbg !53 {
  %2 = alloca %struct.point, align 8, !DIAssignID !63
    #dbg_assign(i1 poison, !57, !DIExpression(), !63, ptr %2, !DIExpression(), !64)
  store i64 %0, ptr %2, align 8, !DIAssignID !65
    #dbg_assign(i64 %0, !57, !DIExpression(), !65, ptr %2, !DIExpression(), !64)
  %3 = trunc i64 %0 to i32, !dbg !66
  %4 = lshr i64 %0, 32, !dbg !67
  %5 = trunc nuw i64 %4 to i32, !dbg !67
  %6 = add i32 %5, %3, !dbg !68
    #dbg_value(i32 %6, !62, !DIExpression(DW_OP_LLVM_convert, 32, DW_ATE_signed, DW_OP_LLVM_convert, 64, DW_ATE_signed, DW_OP_stack_value), !64)
  %7 = tail call align 4 ptr @llvm.threadlocal.address.p0(ptr align 4 @depth), !dbg !69
  store i32 %6, ptr %7, align 4, !dbg !70, !tbaa !39
  %8 = call i32 @dot(ptr noundef nonnull %2, ptr noundef nonnull @origin), !dbg !71
  %9 = load i32, ptr @calls, align 4, !dbg !72, !tbaa !39
  %10 = add i32 %9, %8, !dbg !73
  ret i32 %10, !dbg !74
}

; Function Attrs: mustprogress nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare nonnull ptr @llvm.threadlocal.address.p0(ptr nonnull) #2

attributes #0 = { mustprogress nofree noinline norecurse nosync nounwind willreturn memory(readwrite, argmem: read, inaccessiblemem: none, target_mem: none) uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #1 = { mustprogress nofree noinline norecurse nosync nounwind willreturn memory(readwrite, inaccessiblemem: none, target_mem: none) uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #2 = { mustprogress nocallback nofree nosync nounwind speculatable willreturn memory(none) }

!llvm.dbg.cu = !{!2}
!llvm.module.flags = !{!16, !17, !18, !19, !20, !21, !22}
!llvm.ident = !{!23}
!llvm.errno.tbaa = !{!24}

!0 = !DIGlobalVariableExpression(var: !1, expr: !DIExpression())
!1 = distinct !DIGlobalVariable(name: "origin", scope: !2, file: !3, line: 5, type: !11, isLocal: false, isDefinition: true)
!2 = distinct !DICompileUnit(language: DW_LANG_C11, file: !3, producer: "clang version 23.1.0", isOptimized: true, runtimeVersion: 0, splitDebugFilename: "split.dwo", emissionKind: FullDebug, retainedTypes: !4, globals: !6, splitDebugInlining: false, nameTableKind: GNU)
!3 = !DIFile(filename: "split.c", directory: "/src", checksumkind: CSK_MD5, checksum: "09694236bb9d9c0f4745155ba31bfae6")
!4 = !{!5}
!5 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed)
!6 = !{!0, !7, !9}
!7 = !DIGlobalVariableExpression(var: !8, expr: !DIExpression())
!8 = distinct !DIGlobalVariable(name: "calls", scope: !2, file: !3, line: 3, type: !5, isLocal: true, isDefinition: true)
!9 = !DIGlobalVariableExpression(var: !10, expr: !DIExpression())
!10 = distinct !DIGlobalVariable(name: "depth", scope: !2, file: !3, line: 4, type: !5, isLocal: false, isDefinition: true)
!11 = !DIDerivedType(tag: DW_TAG_typedef, name: "point_t", file: !3, line: 2, baseType: !12)
!12 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "point", file: !3, line: 1, size: 64, elements: !13)
!13 = !{!14, !15}
!14 = !DIDerivedType(tag: DW_TAG_member, name: "x", scope: !12, file: !3, line: 1, baseType: !5, size: 32)
!15 = !DIDerivedType(tag: DW_TAG_member, name: "y", scope: !12, file: !3, line: 1, baseType: !5, size: 32, offset: 32)
!16 = !{i32 7, !"Dwarf Version", i32 5}
!17 = !{i32 2, !"Debug Info Version", i32 3}
!18 = !{i32 4, !"probe-stack", !"inline-asm"}
!19 = !{i32 8, !"PIC Level", i32 2}
!20 = !{i32 7, !"uwtable", i32 2}
!21 = !{i32 7, !"frame-pointer", i32 2}
!22 = !{i32 7, !"debug-info-assignment-tracking", i1 true}
!23 = !{!"clang version 23.1.0"}
!24 = !{!25, !26, i64 0}
!25 = !{!"__libc_errno", !26, i64 0}
!26 = !{!"int", !27, i64 0}
!27 = !{!"omnipotent char", !28, i64 0}
!28 = !{!"Simple C/C++ TBAA"}
!29 = distinct !DISubprogram(name: "dot", scope: !3, file: !3, line: 7, type: !30, scopeLine: 7, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, retainedNodes: !34, keyInstructions: true)
!30 = !DISubroutineType(types: !31)
!31 = !{!5, !32, !32}
!32 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !33, size: 64)
!33 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !11)
!34 = !{!35, !36}
!35 = !DILocalVariable(name: "a", arg: 1, scope: !29, file: !3, line: 7, type: !32)
!36 = !DILocalVariable(name: "b", arg: 2, scope: !29, file: !3, line: 7, type: !32)
!37 = !DILocation(line: 0, scope: !29)
!38 = !DILocation(line: 8, column: 8, scope: !29)
!39 = !{!26, !26, i64 0}
!40 = !DILocation(line: 8, column: 8, scope: !29, atomGroup: 1, atomRank: 2)
!41 = !DILocation(line: 8, column: 8, scope: !29, atomGroup: 1, atomRank: 1)
!42 = !DILocation(line: 9, column: 13, scope: !29)
!43 = !{!44, !26, i64 0}
!44 = !{!"point", !26, i64 0, !26, i64 4}
!45 = !DILocation(line: 9, column: 20, scope: !29)
!46 = !DILocation(line: 9, column: 15, scope: !29)
!47 = !DILocation(line: 9, column: 27, scope: !29)
!48 = !{!44, !26, i64 4}
!49 = !DILocation(line: 9, column: 34, scope: !29)
!50 = !DILocation(line: 9, column: 29, scope: !29)
!51 = !DILocation(line: 9, column: 22, scope: !29, atomGroup: 2, atomRank: 2)
!52 = !DILocation(line: 9, column: 3, scope: !29, atomGroup: 2, atomRank: 1)
!53 = distinct !DISubprogram(name: "norm1", scope: !3, file: !3, line: 12, type: !54, scopeLine: 12, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2, retainedNodes: !56, keyInstructions: true)
!54 = !DISubroutineType(types: !55)
!55 = !{!5, !11}
!56 = !{!57, !58, !62}
!57 = !DILocalVariable(name: "p", arg: 1, scope: !53, file: !3, line: 12, type: !11)
!58 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "local", scope: !53, file: !3, line: 13, size: 64, elements: !59)
!59 = !{!60}
!60 = !DIDerivedType(tag: DW_TAG_member, name: "sum", scope: !58, file: !3, line: 13, baseType: !61, size: 64)
!61 = !DIBasicType(name: "long", size: 64, encoding: DW_ATE_signed)
!62 = !DILocalVariable(name: "l", scope: !53, file: !3, line: 13, type: !58)
!63 = distinct !DIAssignID()
!64 = !DILocation(line: 0, scope: !53)
!65 = distinct !DIAssignID()
!66 = !DILocation(line: 13, column: 38, scope: !53)
!67 = !DILocation(line: 13, column: 44, scope: !53)
!68 = !DILocation(line: 13, column: 40, scope: !53, atomGroup: 1, atomRank: 3)
!69 = !DILocation(line: 14, column: 3, scope: !53)
!70 = !DILocation(line: 14, column: 9, scope: !53, atomGroup: 2, atomRank: 1)
!71 = !DILocation(line: 15, column: 10, scope: !53)
!72 = !DILocation(line: 15, column: 29, scope: !53)
!73 = !DILocation(line: 15, column: 27, scope: !53, atomGroup: 4, atomRank: 2)
!74 = !DILocation(line: 15, column: 3, scope: !53, atomGroup: 4, atomRank: 1)
