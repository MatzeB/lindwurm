; The probe descriptor of a function whose name has one byte.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
declare void @llvm.pseudoprobe(i64, i64, i32, i64)

define void @k() !dbg !10 {
  call void @llvm.pseudoprobe(i64 11, i64 1, i32 0, i64 -1), !dbg !12
  ret void
}

!llvm.module.flags = !{!0, !1}
!llvm.dbg.cu = !{!2}
!llvm.pseudo_probe_desc = !{!20}
!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{i32 7, !"Dwarf Version", i32 5}
!2 = distinct !DICompileUnit(language: DW_LANG_C11, file: !3, producer: "hand", isOptimized: true, runtimeVersion: 0, emissionKind: NoDebug)
!3 = !DIFile(filename: "p.c", directory: "/")
!4 = !DISubroutineType(types: !5)
!5 = !{null}
!10 = distinct !DISubprogram(name: "k", scope: !3, file: !3, line: 1, type: !4, unit: !2, spFlags: DISPFlagDefinition)
!12 = !DILocation(line: 2, scope: !10)
!20 = !{i64 11, i64 4294967295, !"k"}
