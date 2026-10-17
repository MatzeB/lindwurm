declare noundef nonnull align 8 dereferenceable(32) ptr @callee(ptr noundef nonnull align 8 dereferenceable(8))
define ptr @f(ptr %p, i32 %x) !dbg !8 {
entry:
  %v = load i32, ptr %p, !range !0, !noundef !1, !annotation !2, !custom !3, !dbg !13
  %q = load ptr, ptr %p, !nonnull !1, !align !4, !dereferenceable !5, !dereferenceable_or_null !6, !noundef !1
  %a = add nuw i32 %v, %x, !annotation !2, !custom !3, !dbg !13
  %r = call noundef nonnull align 8 dereferenceable(16) dereferenceable_or_null(32) ptr @callee(ptr noundef nonnull align 8 dereferenceable(8) dereferenceable_or_null(16) readonly %q) nounwind memory(read) [ "deopt"(i32 %a) ], !annotation !2, !custom !3, !dbg !13
  store ptr %r, ptr %p, !DIAssignID !7, !dbg !13
  ret ptr %r
}
!0 = !{i32 0, i32 16}
!1 = !{}
!2 = !{!"keep annotation"}
!3 = !{!"custom fact"}
!4 = !{i64 8}
!5 = !{i64 16}
!6 = !{i64 32}
!7 = distinct !DIAssignID()
!8 = distinct !DISubprogram(name: "f", scope: !9, file: !9, line: 1, type: !10, scopeLine: 1, spFlags: DISPFlagDefinition, unit: !11)
!9 = !DIFile(filename: "promises.c", directory: "/")
!10 = !DISubroutineType(types: !12)
!11 = distinct !DICompileUnit(language: DW_LANG_C, file: !9, producer: "llparse", isOptimized: false, runtimeVersion: 0, emissionKind: FullDebug)
!12 = !{null}
!13 = !DILocation(line: 1, column: 1, scope: !8)
!14 = !{i32 2, !"Debug Info Version", i32 3}
!llvm.dbg.cu = !{!11}
!llvm.module.flags = !{!14}
