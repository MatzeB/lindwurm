target triple = "x86_64-unknown-linux-gnu"

; The remainder loop in front of an unrolled one (sqlite3VdbeSetNumCols):
; its count-down counter %left is read by its update, the exit phi and
; debug records only. Strength reduction rewrites the exit value from the
; trip count and the counter dies, with -g as without
; (lsr_exit_value_plain.ll is this module without its debug information).
define void @mark_records(ptr %records, ptr %owner, i32 %n) !dbg !5 {
entry:
  %any = icmp sgt i32 %n, 0
  br i1 %any, label %prologue, label %done

prologue:
  %extra = and i32 %n, 7
  %none = icmp eq i32 %extra, 0
  br i1 %none, label %main.entry, label %remainder

remainder:
  %left = phi i32 [ %left.next, %remainder ], [ %n, %prologue ]
  %p = phi ptr [ %p.next, %remainder ], [ %records, %prologue ]
  %k = phi i32 [ %k.next, %remainder ], [ 0, %prologue ]
    #dbg_value(i32 %left, !9, !DIExpression(), !10)
  %left.next = add nsw i32 %left, -1
    #dbg_value(i32 %left.next, !9, !DIExpression(), !10)
  %flags = getelementptr inbounds nuw i8, ptr %p, i64 36
  store i16 1, ptr %flags, align 4, !dbg !10
  %field = getelementptr inbounds nuw i8, ptr %p, i64 16
  store ptr %owner, ptr %field, align 8, !dbg !10
  %p.next = getelementptr inbounds nuw i8, ptr %p, i64 48
  %k.next = add i32 %k, 1
  %finished = icmp eq i32 %k.next, %extra
  br i1 %finished, label %main.entry, label %remainder, !dbg !10

main.entry:
  %count = phi i32 [ %n, %prologue ], [ %left.next, %remainder ]
  %start = phi ptr [ %records, %prologue ], [ %p.next, %remainder ]
  %short = icmp ult i32 %n, 8
  br i1 %short, label %done, label %main

main:
  %m = phi i32 [ %m.next, %main ], [ %count, %main.entry ]
  %q = phi ptr [ %q.next, %main ], [ %start, %main.entry ]
  %flags0 = getelementptr inbounds nuw i8, ptr %q, i64 36
  store i16 1, ptr %flags0, align 4, !dbg !10
  %field0 = getelementptr inbounds nuw i8, ptr %q, i64 16
  store ptr %owner, ptr %field0, align 8, !dbg !10
  %flags1 = getelementptr inbounds nuw i8, ptr %q, i64 84
  store i16 1, ptr %flags1, align 4, !dbg !10
  %field1 = getelementptr inbounds nuw i8, ptr %q, i64 64
  store ptr %owner, ptr %field1, align 8, !dbg !10
  %m.next = add nsw i32 %m, -8
  %q.next = getelementptr inbounds nuw i8, ptr %q, i64 384
  %again = icmp sgt i32 %m, 8
  br i1 %again, label %main, label %done, !dbg !10

done:
  ret void, !dbg !10
}

!llvm.dbg.cu = !{!0}
!llvm.module.flags = !{!2, !3}

!0 = distinct !DICompileUnit(language: DW_LANG_C11, file: !1, producer: "clang", isOptimized: true, runtimeVersion: 0, emissionKind: FullDebug)
!1 = !DIFile(filename: "count.c", directory: "/tmp")
!2 = !{i32 7, !"Dwarf Version", i32 5}
!3 = !{i32 2, !"Debug Info Version", i32 3}
!5 = distinct !DISubprogram(name: "mark_records", scope: !1, file: !1, line: 1, type: !6, scopeLine: 1, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !0, retainedNodes: !8)
!6 = !DISubroutineType(types: !7)
!7 = !{null}
!8 = !{}
!9 = !DILocalVariable(name: "count", scope: !5, file: !1, line: 2, type: !11)
!10 = !DILocation(line: 3, column: 5, scope: !5)
!11 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed)
