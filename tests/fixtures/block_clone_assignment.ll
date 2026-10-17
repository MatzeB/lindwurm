; Assignment tracking with a real variable, location and compile-unit graph.
define void @f(ptr %p) !dbg !3 {
entry:
  store i32 7, ptr %p, !DIAssignID !0, !custom !1, !dbg !5
  #dbg_assign(i32 7, !4, !DIExpression(), !0, ptr %p, !DIExpression(), !5)
  ret void, !dbg !5
}

!llvm.dbg.cu = !{!6}
!llvm.module.flags = !{!9, !10}
!0 = distinct !DIAssignID()
!1 = !{!0, !0}
!2 = !DIFile(filename: "clone.c", directory: "/")
!3 = distinct !DISubprogram(name: "f", scope: !2, file: !2, line: 1, type: !7, scopeLine: 1, spFlags: DISPFlagDefinition, unit: !6, retainedNodes: !13)
!4 = !DILocalVariable(name: "x", scope: !3, file: !2, line: 1, type: !11)
!5 = !DILocation(line: 1, column: 1, scope: !3)
!6 = distinct !DICompileUnit(language: DW_LANG_C99, file: !2, producer: "native-clone", isOptimized: true, runtimeVersion: 0, emissionKind: FullDebug)
!7 = !DISubroutineType(types: !8)
!8 = !{null, !12}
!9 = !{i32 2, !"Dwarf Version", i32 4}
!10 = !{i32 2, !"Debug Info Version", i32 3}
!11 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed)
!12 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !11, size: 64)
!13 = !{}
