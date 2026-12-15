; scopes.cpp as clang 23 describes it at -O2 -gline-tables-only: a
; subprogram only for a function with inlined code, with its name.
; The directory is /src.
; ModuleID = 'scopes_lines.cpp'
source_filename = "scopes_lines.cpp"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%"struct.lib::Handle" = type { i32 }

@_ZZL5scaleiE5calls = internal unnamed_addr global i32 0, align 4

; Function Attrs: mustprogress uwtable
define dso_local noundef i32 @_Z3usei(i32 noundef %0) local_unnamed_addr #0 !dbg !13 {
  %2 = alloca %"struct.lib::Handle", align 4
  call void @llvm.lifetime.start.p0(ptr nonnull %2) #4, !dbg !16
  store i32 %0, ptr %2, align 4, !dbg !17, !tbaa !18
  call void @_ZN3lib7releaseEPNS_6HandleE(ptr noundef nonnull %2), !dbg !20
  %3 = load i32, ptr @_ZZL5scaleiE5calls, align 4, !dbg !21, !tbaa !24
  %4 = add nsw i32 %3, 1, !dbg !25
  store i32 %4, ptr @_ZZL5scaleiE5calls, align 4, !dbg !26, !tbaa !24
  %5 = call noundef i32 @_ZN3lib10open_countEv(), !dbg !27
  %6 = call noundef i32 @_ZN3lib10open_countEv(), !dbg !34
  %7 = add i32 %5, 3, !dbg !35
  %8 = mul i32 %7, %0, !dbg !35
  %9 = add i32 %6, %4, !dbg !36
  %10 = add i32 %9, %8, !dbg !35
  call void @llvm.lifetime.end.p0(ptr nonnull %2) #4, !dbg !37
  ret i32 %10, !dbg !38
}

; Function Attrs: mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.start.p0(ptr captures(none)) #1

declare !dbg !39 void @_ZN3lib7releaseEPNS_6HandleE(ptr noundef) local_unnamed_addr #2

declare !dbg !40 noundef i32 @_ZN3lib10open_countEv() local_unnamed_addr #2

; Function Attrs: mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.end.p0(ptr captures(none)) #1

; Function Attrs: mustprogress nofree norecurse nosync nounwind willreturn memory(argmem: readwrite) uwtable
define dso_local noundef i32 @_Z7widgetsP6Widget(ptr nofree noundef captures(none) %0) local_unnamed_addr #3 !dbg !41 {
  %2 = load i32, ptr %0, align 4, !dbg !42, !tbaa !45
  %3 = add nsw i32 %2, 2, !dbg !47
  %4 = add nsw i32 %2, 5, !dbg !48
  store i32 %4, ptr %0, align 4, !dbg !50, !tbaa !45
  %5 = add nsw i32 %3, %4, !dbg !51
  ret i32 %5, !dbg !52
}

; Function Attrs: mustprogress uwtable
define dso_local noundef i32 @_Z5earlyi(i32 noundef %0) local_unnamed_addr #0 !dbg !53 {
  %2 = tail call noundef i32 @_ZN3lib10open_countEv(), !dbg !54
  %3 = add nsw i32 %2, %0, !dbg !55
  ret i32 %3, !dbg !56
}

; Function Attrs: mustprogress uwtable
define dso_local noundef i32 @_Z4latei(i32 noundef %0) local_unnamed_addr #0 !dbg !57 {
  %2 = tail call noundef i32 @_ZN3lib10open_countEv(), !dbg !58
  %3 = add nsw i32 %2, %0, !dbg !60
  %4 = mul nsw i32 %3, 3, !dbg !61
  ret i32 %4, !dbg !62
}

attributes #0 = { mustprogress uwtable }
attributes #1 = { mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }
attributes #2 = { nounwind }
attributes #3 = { mustprogress nofree norecurse nosync nounwind willreturn memory(argmem: readwrite) uwtable }
attributes #4 = { nounwind }

!llvm.dbg.cu = !{!0}
!llvm.module.flags = !{!2, !3, !4, !5, !6}
!llvm.ident = !{!7}
!llvm.errno.tbaa = !{!8}

!0 = distinct !DICompileUnit(language: DW_LANG_C_plus_plus_14, file: !1, producer: "clang", isOptimized: true, runtimeVersion: 0, emissionKind: LineTablesOnly, splitDebugInlining: false, nameTableKind: None)
!1 = !DIFile(filename: "scopes_lines.cpp", directory: "/src", checksumkind: CSK_MD5, checksum: "6be69f9a2362a03899e6ec9fc234e45c")
!2 = !{i32 7, !"Dwarf Version", i32 5}
!3 = !{i32 2, !"Debug Info Version", i32 3}
!4 = !{i32 8, !"PIC Level", i32 2}
!5 = !{i32 7, !"PIE Level", i32 2}
!6 = !{i32 7, !"uwtable", i32 2}
!7 = !{!"clang"}
!8 = !{!9, !10, i64 0}
!9 = !{!"__libc_errno", !10, i64 0}
!10 = !{!"int", !11, i64 0}
!11 = !{!"omnipotent char", !12, i64 0}
!12 = !{!"Simple C++ TBAA"}
!13 = distinct !DISubprogram(name: "use", scope: !1, file: !1, line: 30, type: !14, scopeLine: 30, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !0, keyInstructions: true)
!14 = !DISubroutineType(types: !15)
!15 = !{}
!16 = !DILocation(line: 32, column: 3, scope: !13)
!17 = !DILocation(line: 32, column: 11, scope: !13, atomGroup: 2, atomRank: 1)
!18 = !{!19, !10, i64 0}
!19 = !{!"_ZTSN3lib6HandleE", !10, i64 0}
!20 = !DILocation(line: 33, column: 3, scope: !13)
!21 = !DILocation(line: 19, column: 3, scope: !22, inlinedAt: !23)
!22 = distinct !DISubprogram(name: "scale", scope: !1, file: !1, line: 15, type: !14, scopeLine: 15, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition | DISPFlagOptimized, unit: !0, keyInstructions: true)
!23 = distinct !DILocation(line: 34, column: 10, scope: !13)
!24 = !{!10, !10, i64 0}
!25 = !DILocation(line: 19, column: 3, scope: !22, inlinedAt: !23, atomGroup: 1, atomRank: 2)
!26 = !DILocation(line: 19, column: 3, scope: !22, inlinedAt: !23, atomGroup: 1, atomRank: 1)
!27 = !DILocation(line: 27, column: 41, scope: !28, inlinedAt: !29)
!28 = distinct !DISubprogram(name: "operator()", scope: !1, file: !1, line: 27, type: !14, scopeLine: 27, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition | DISPFlagOptimized, unit: !0, keyInstructions: true)
!29 = distinct !DILocation(line: 8, column: 50, scope: !30, inlinedAt: !31)
!30 = distinct !DISubprogram(name: "apply<(lambda at scopes_lines.cpp:27:18)>", scope: !1, file: !1, line: 8, type: !14, scopeLine: 8, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition | DISPFlagOptimized, unit: !0, keyInstructions: true)
!31 = distinct !DILocation(line: 27, column: 12, scope: !32, inlinedAt: !33)
!32 = distinct !DISubprogram(name: "twice", scope: !1, file: !1, line: 25, type: !14, scopeLine: 25, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition | DISPFlagOptimized, unit: !0, keyInstructions: true)
!33 = distinct !DILocation(line: 34, column: 21, scope: !13)
!34 = !DILocation(line: 34, column: 32, scope: !13)
!35 = !DILocation(line: 34, column: 30, scope: !13, atomGroup: 4, atomRank: 2)
!36 = !DILocation(line: 34, column: 19, scope: !13)
!37 = !DILocation(line: 35, column: 1, scope: !13)
!38 = !DILocation(line: 34, column: 3, scope: !13, atomGroup: 4, atomRank: 1)
!39 = !DISubprogram(name: "release", scope: !1, file: !1, line: 4, type: !14, flags: DIFlagPrototyped, spFlags: DISPFlagOptimized)
!40 = !DISubprogram(name: "open_count", scope: !1, file: !1, line: 5, type: !14, flags: DIFlagPrototyped, spFlags: DISPFlagOptimized)
!41 = distinct !DISubprogram(name: "widgets", scope: !1, file: !1, line: 42, type: !14, scopeLine: 42, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !0, keyInstructions: true)
!42 = !DILocation(line: 39, column: 34, scope: !43, inlinedAt: !44)
!43 = distinct !DISubprogram(name: "grow", scope: !1, file: !1, line: 39, type: !14, scopeLine: 39, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !0, keyInstructions: true)
!44 = distinct !DILocation(line: 42, column: 36, scope: !41)
!45 = !{!46, !10, i64 0}
!46 = !{!"_ZTS6Widget", !10, i64 0}
!47 = !DILocation(line: 39, column: 34, scope: !43, inlinedAt: !44, atomGroup: 1, atomRank: 2)
!48 = !DILocation(line: 39, column: 34, scope: !43, inlinedAt: !49, atomGroup: 1, atomRank: 2)
!49 = distinct !DILocation(line: 42, column: 49, scope: !41)
!50 = !DILocation(line: 39, column: 34, scope: !43, inlinedAt: !49, atomGroup: 2, atomRank: 1)
!51 = !DILocation(line: 42, column: 44, scope: !41, atomGroup: 1, atomRank: 2)
!52 = !DILocation(line: 42, column: 26, scope: !41, atomGroup: 1, atomRank: 1)
!53 = distinct !DISubprogram(name: "early", scope: !1, file: !1, line: 44, type: !14, scopeLine: 44, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !0, keyInstructions: true)
!54 = !DILocation(line: 44, column: 31, scope: !53)
!55 = !DILocation(line: 44, column: 29, scope: !53, atomGroup: 1, atomRank: 2)
!56 = !DILocation(line: 44, column: 20, scope: !53, atomGroup: 1, atomRank: 1)
!57 = distinct !DISubprogram(name: "late", scope: !1, file: !1, line: 45, type: !14, scopeLine: 45, flags: DIFlagPrototyped | DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition | DISPFlagOptimized, unit: !0, keyInstructions: true)
!58 = !DILocation(line: 44, column: 31, scope: !53, inlinedAt: !59)
!59 = distinct !DILocation(line: 45, column: 26, scope: !57)
!60 = !DILocation(line: 44, column: 29, scope: !53, inlinedAt: !59, atomGroup: 1, atomRank: 2)
!61 = !DILocation(line: 45, column: 35, scope: !57, atomGroup: 1, atomRank: 2)
!62 = !DILocation(line: 45, column: 19, scope: !57, atomGroup: 1, atomRank: 1)
