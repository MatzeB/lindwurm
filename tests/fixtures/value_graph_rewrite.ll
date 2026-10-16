source_filename = "rewrite.c"
define i32 @scale(i32 %x, i32 %y) !dbg !5 {
entry:
  %r = mul nsw i32 %x, 4, !dbg !7, !annotation !8, !custom !9
  #dbg_value(i32 %r, !10, !DIExpression(), !7)
  %unused = add i32 %x, %y
  ret i32 %r
  uselistorder i32 %x, { 1, 0 }
}
!llvm.dbg.cu = !{!0}
!llvm.module.flags = !{!2, !3}
!0 = distinct !DICompileUnit(language: DW_LANG_C11, file: !1, producer: "test", isOptimized: true, runtimeVersion: 0, emissionKind: FullDebug)
!1 = !DIFile(filename: "rewrite.c", directory: "")
!2 = !{i32 2, !"Dwarf Version", i32 4}
!3 = !{i32 2, !"Debug Info Version", i32 3}
!4 = !DISubroutineType(types: !6)
!5 = distinct !DISubprogram(name: "scale", scope: !1, file: !1, line: 1, type: !4, scopeLine: 1, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !0)
!6 = !{null}
!7 = !DILocation(line: 2, column: 1, scope: !5)
!8 = !{!"keep annotation"}
!9 = !{}
!10 = !DILocalVariable(name: "r", scope: !5, file: !1, line: 2, type: !11)
!11 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed)
