; The TLS variable still has a DIE when the target omits its location.
source_filename = "counter.c"
target triple = "aarch64-unknown-linux-gnu"

@counter = thread_local global i64 0, align 8, !dbg !0
@limit = global i64 10, align 8, !dbg !6

define i64 @read_counter() !dbg !8 {
  %v = load i64, ptr @counter, !dbg !11
  ret i64 %v, !dbg !11
}

!llvm.dbg.cu = !{!2}
!llvm.module.flags = !{!12, !13}
!0 = !DIGlobalVariableExpression(var: !1, expr: !DIExpression())
!1 = distinct !DIGlobalVariable(name: "counter", scope: !2, file: !3, line: 1, type: !5, isLocal: false, isDefinition: true)
!2 = distinct !DICompileUnit(language: DW_LANG_C11, file: !3, producer: "clang", isOptimized: true, runtimeVersion: 0, emissionKind: FullDebug, globals: !4, nameTableKind: None)
!3 = !DIFile(filename: "counter.c", directory: "/src")
!4 = !{!0, !6}
!5 = !DIBasicType(name: "long", size: 64, encoding: DW_ATE_signed)
!6 = !DIGlobalVariableExpression(var: !7, expr: !DIExpression())
!7 = distinct !DIGlobalVariable(name: "limit", scope: !2, file: !3, line: 2, type: !5, isLocal: false, isDefinition: true)
!8 = distinct !DISubprogram(name: "read_counter", scope: !3, file: !3, line: 3, type: !9, scopeLine: 3, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2)
!9 = !DISubroutineType(types: !10)
!10 = !{!5}
!11 = !DILocation(line: 4, column: 3, scope: !8)
!12 = !{i32 7, !"Dwarf Version", i32 5}
!13 = !{i32 2, !"Debug Info Version", i32 3}

; The final call site and the function have distinct end labels.
declare i32 @__gxx_personality_v0(...)
declare i64 @may_throw()

define i64 @guarded() uwtable personality ptr @__gxx_personality_v0 !dbg !14 {
  %v = invoke i64 @may_throw() to label %ok unwind label %cleanup, !dbg !15
ok:
  ret i64 %v, !dbg !15
cleanup:
  %pad = landingpad { ptr, i32 } cleanup, !dbg !15
  resume { ptr, i32 } %pad, !dbg !15
}

!14 = distinct !DISubprogram(name: "guarded", scope: !3, file: !3, line: 6, type: !9, scopeLine: 6, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !2)
!15 = !DILocation(line: 7, column: 3, scope: !14)
