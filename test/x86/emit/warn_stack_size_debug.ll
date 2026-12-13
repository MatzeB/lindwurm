; The function is declared on line 7, its body opens on line 8.

target triple = "x86_64-unknown-linux-gnu"
declare void @g(ptr)
define void @big() "warn-stack-size"="100" !dbg !4 {
  %a = alloca [4000 x i8]
  call void @g(ptr %a), !dbg !6
  ret void, !dbg !6
}
!llvm.dbg.cu = !{!0}
!llvm.module.flags = !{!2, !3}
!0 = distinct !DICompileUnit(language: DW_LANG_C99, file: !1, producer: "x", isOptimized: true, emissionKind: FullDebug)
!1 = !DIFile(filename: "big.c", directory: "/src")
!2 = !{i32 2, !"Debug Info Version", i32 3}
!3 = !{i32 7, !"Dwarf Version", i32 5}
!4 = distinct !DISubprogram(name: "big", file: !1, line: 7, type: !5, scopeLine: 8, unit: !0, spFlags: DISPFlagDefinition | DISPFlagOptimized, scope: !1)
!5 = !DISubroutineType(types: !7)
!6 = !DILocation(line: 9, scope: !4)
!7 = !{null}
