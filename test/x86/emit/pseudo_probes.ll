; Pseudo probes (doc/pseudo_probes.md): block probes as calls of the
; intrinsic, call probes in the discriminators of !dbg locations.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
declare void @llvm.pseudoprobe(i64, i64, i32, i64)
declare i32 @callee(i32)
declare void @other()
declare void @stop() noreturn

; A diamond: one probe per block, a call probe and an inlined block.
define i32 @diamond(i32 %x) !dbg !10 {
entry:
  call void @llvm.pseudoprobe(i64 11, i64 1, i32 0, i64 -1), !dbg !12
  %c = icmp eq i32 %x, 3
  br i1 %c, label %then, label %else
then:
  call void @llvm.pseudoprobe(i64 11, i64 2, i32 0, i64 -1), !dbg !12
  call void @llvm.pseudoprobe(i64 22, i64 1, i32 0, i64 -1), !dbg !13
  %r = call i32 @callee(i32 7), !dbg !14
  br label %end
else:
  call void @llvm.pseudoprobe(i64 11, i64 4, i32 0, i64 -1), !dbg !12
  call void @other(), !dbg !16
  br label %end
end:
  %v = phi i32 [ %r, %then ], [ %x, %else ]
  call void @llvm.pseudoprobe(i64 11, i64 6, i32 2, i64 -1), !dbg !12
  %w = add i32 %v, 1
  ret i32 %w
}

; A call behind a condition becomes a conditional jump to the callee, which
; has no address of its own where only the executed calls could be counted.
define void @conditional_tail(i32 %x) !dbg !30 {
entry:
  call void @llvm.pseudoprobe(i64 33, i64 1, i32 0, i64 -1), !dbg !32
  %c = icmp eq i32 %x, 3
  br i1 %c, label %then, label %end
then:
  call void @llvm.pseudoprobe(i64 33, i64 2, i32 0, i64 -1), !dbg !32
  tail call void @other(), !dbg !33
  br label %end
end:
  call void @llvm.pseudoprobe(i64 33, i64 4, i32 0, i64 -1), !dbg !32
  ret void
}

; An indirect tail call: kind 1.
define void @indirect_tail(ptr %f) !dbg !40 {
  call void @llvm.pseudoprobe(i64 44, i64 1, i32 0, i64 -1), !dbg !42
  tail call void %f(), !dbg !43
  ret void
}

; Both calls have one probe each, and become one call without any; the
; probes of their blocks differ too.
define void @merged(i32 %x) !dbg !50 {
entry:
  call void @llvm.pseudoprobe(i64 55, i64 1, i32 0, i64 -1), !dbg !52
  switch i32 %x, label %end [
    i32 1, label %one
    i32 2, label %two
  ]
one:
  call void @llvm.pseudoprobe(i64 55, i64 2, i32 0, i64 -1), !dbg !52
  call void @stop(), !dbg !53
  unreachable
two:
  call void @llvm.pseudoprobe(i64 55, i64 3, i32 0, i64 -1), !dbg !52
  call void @stop(), !dbg !54
  unreachable
end:
  call void @llvm.pseudoprobe(i64 55, i64 4, i32 0, i64 -1), !dbg !52
  ret void
}

; The subtraction moves up into the first block, or onto the way out, and
; leaves the block of probe 4 empty: its probe goes to the block behind it,
; which nothing else leads to.
define i32 @forwarded(i32 %x) !dbg !60 {
entry:
  call void @llvm.pseudoprobe(i64 66, i64 1, i32 0, i64 -1), !dbg !62
  %m = and i32 %x, 7
  %c = icmp eq i32 %m, 3
  br i1 %c, label %then, label %else
then:
  call void @llvm.pseudoprobe(i64 66, i64 2, i32 0, i64 -1), !dbg !62
  %r = tail call i32 @callee(i32 %x), !dbg !63
  br label %end
else:
  call void @llvm.pseudoprobe(i64 66, i64 4, i32 0, i64 -1), !dbg !62
  %d = add nsw i32 %x, -1
  br label %end
end:
  %v = phi i32 [ %r, %then ], [ %d, %else ]
  call void @llvm.pseudoprobe(i64 66, i64 5, i32 0, i64 -1), !dbg !62
  ret i32 %v
}

; No probes at all, in a module that has some.
define void @without() {
  call void @other()
  ret void
}

!llvm.module.flags = !{!0, !1}
!llvm.dbg.cu = !{!2}
!llvm.pseudo_probe_desc = !{!20, !21, !22, !23, !24, !25}
!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{i32 7, !"Dwarf Version", i32 5}
!2 = distinct !DICompileUnit(language: DW_LANG_C11, file: !3, producer: "hand", isOptimized: true, runtimeVersion: 0, emissionKind: NoDebug)
!3 = !DIFile(filename: "p.c", directory: "/")
!4 = !DISubroutineType(types: !5)
!5 = !{null}
!10 = distinct !DISubprogram(name: "diamond", scope: !3, file: !3, line: 1, type: !4, unit: !2, spFlags: DISPFlagDefinition)
!11 = distinct !DISubprogram(name: "inlined", scope: !3, file: !3, line: 9, type: !4, unit: !2, spFlags: DISPFlagDefinition)
!12 = !DILocation(line: 2, scope: !10)
!13 = !DILocation(line: 10, scope: !11, inlinedAt: !15)
; 134217759 is 7 | 3 << 3 | 2 << 26, 134217775 the same with index 5.
!14 = !DILocation(line: 3, scope: !17)
!15 = distinct !DILocation(line: 3, scope: !17)
!16 = !DILocation(line: 4, scope: !18)
!17 = !DILexicalBlockFile(scope: !10, file: !3, discriminator: 134217759)
!18 = !DILexicalBlockFile(scope: !10, file: !3, discriminator: 134217775)
!30 = distinct !DISubprogram(name: "conditional_tail", scope: !3, file: !3, line: 30, type: !4, unit: !2, spFlags: DISPFlagDefinition)
!32 = !DILocation(line: 30, scope: !30)
; Probe 3 of kind 2: 7 | 3 << 3 | 2 << 26.
!33 = !DILocation(line: 30, scope: !36)
!36 = !DILexicalBlockFile(scope: !30, file: !3, discriminator: 134217759)
!40 = distinct !DISubprogram(name: "indirect_tail", scope: !3, file: !3, line: 40, type: !4, unit: !2, spFlags: DISPFlagDefinition)
!42 = !DILocation(line: 40, scope: !40)
; Probe 2 of kind 1: 7 | 2 << 3 | 1 << 26.
!43 = !DILocation(line: 40, scope: !46)
!46 = !DILexicalBlockFile(scope: !40, file: !3, discriminator: 67108887)
!50 = distinct !DISubprogram(name: "merged", scope: !3, file: !3, line: 50, type: !4, unit: !2, spFlags: DISPFlagDefinition)
!52 = !DILocation(line: 50, scope: !50)
; Probe 5 of kind 2: 7 | 5 << 3 | 2 << 26.
!53 = !DILocation(line: 50, scope: !56)
!56 = !DILexicalBlockFile(scope: !50, file: !3, discriminator: 134217775)
; Probe 6 of kind 2: 7 | 6 << 3 | 2 << 26.
!54 = !DILocation(line: 50, scope: !57)
!57 = !DILexicalBlockFile(scope: !50, file: !3, discriminator: 134217783)
!60 = distinct !DISubprogram(name: "forwarded", scope: !3, file: !3, line: 60, type: !4, unit: !2, spFlags: DISPFlagDefinition)
!62 = !DILocation(line: 60, scope: !60)
!63 = !DILocation(line: 60, scope: !66)
!66 = !DILexicalBlockFile(scope: !60, file: !3, discriminator: 134217759)
!20 = !{i64 11, i64 4294967295, !"diamond"}
!21 = !{i64 22, i64 4294967295, !"inlined"}
!22 = !{i64 33, i64 4294967295, !"conditional_tail"}
!23 = !{i64 44, i64 4294967295, !"indirect_tail"}
!24 = !{i64 55, i64 4294967295, !"merged"}
!25 = !{i64 66, i64 4294967295, !"forwarded"}
