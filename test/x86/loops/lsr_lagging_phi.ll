; A phi one iteration behind another, `%prev = phi [%i, %loop]`, is
; congruent to the counter strength reduction makes. Its debug records once
; counted as uses and kept `%prev` apart until the congruence step, which
; then hoisted an increment in front of `%i`, among the phis
; (_replace_congruent_increment() in llvm_transform/strength_reduction.py
; puts it after them). Records count for nothing now, and the address uses
; rewritten, `%prev` dies first.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define i64 @lagging(ptr %dst, ptr %src, i64 %n) !dbg !5 {
entry:
  br label %loop

loop:
  %acc = phi <2 x i64> [ zeroinitializer, %entry ], [ %acc.next, %loop ]
  %i = phi i64 [ 32, %entry ], [ %i.next, %loop ]
  %prev = phi i64 [ 0, %entry ], [ %i, %loop ]
  %last = phi <2 x i64> [ zeroinitializer, %entry ], [ %v, %loop ]
    #dbg_value(i64 %prev, !9, !DIExpression(), !10)
  %s = getelementptr inbounds nuw i8, ptr %src, i64 %prev
  %v = load <2 x i64>, ptr %s, align 1
  %mixed = xor <2 x i64> %acc, %last
  %acc.next = xor <2 x i64> %mixed, %v
  %d = getelementptr inbounds nuw i8, ptr %dst, i64 %prev
  store <2 x i64> %acc.next, ptr %d, align 1
    #dbg_value(i64 %i, !9, !DIExpression(), !10)
  %i.next = add i64 %i, 32
  %done = icmp ugt i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i64 %i
}

!llvm.dbg.cu = !{!0}
!llvm.module.flags = !{!3, !4}

!0 = distinct !DICompileUnit(language: DW_LANG_C11, file: !1, producer: "clang", isOptimized: true, runtimeVersion: 0, emissionKind: FullDebug)
!1 = !DIFile(filename: "lagging.c", directory: "/tmp")
!3 = !{i32 2, !"Debug Info Version", i32 3}
!4 = !{i32 7, !"Dwarf Version", i32 5}
!5 = distinct !DISubprogram(name: "lagging", scope: !1, file: !1, line: 1, type: !6, scopeLine: 1, flags: DIFlagPrototyped, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !0)
!6 = !DISubroutineType(types: !7)
!7 = !{null}
!8 = !DIBasicType(name: "unsigned long", size: 64, encoding: DW_ATE_unsigned)
!9 = !DILocalVariable(name: "i", scope: !5, file: !1, line: 2, type: !8)
!10 = !DILocation(line: 2, column: 3, scope: !5)
