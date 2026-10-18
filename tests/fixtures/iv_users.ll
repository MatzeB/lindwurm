declare void @sink(i64, i64)
declare i64 @read(i64)

define i64 @users(i64 %start, i64 %stride, i64 %limit, ptr %base) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %scaled = mul i64 %iv, 4
  %address = getelementptr i8, ptr %base, i64 %scaled
  %load = load i64, ptr %address
  %mixed = add i64 %load, %scaled
  %twice = add i64 %mixed, %mixed
  call void @sink(i64 %iv, i64 %iv)
  %opaque = call i64 @read(i64 %iv)
  %next = add i64 %iv, %stride
  %go = icmp ult i64 %next, %limit
  br i1 %go, label %loop, label %exit
exit:
  %closed = phi i64 [ %twice, %loop ]
  %outside = add i64 %scaled, 17
  call void @sink(i64 %outside, i64 %closed)
  ret i64 %iv
}

define void @pointers(ptr %base, i64 %stride, i1 %again) {
entry:
  br label %loop
loop:
  %p = phi ptr [ %base, %entry ], [ %next, %loop ]
  store ptr %p, ptr %p
  %load = load ptr, ptr %p
  %next = getelementptr i8, ptr %p, i64 %stride
  br i1 %again, label %loop, label %exit
exit:
  ret void
}

define i64 @prepared(ptr %base, i64 %stride, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ 0, %entry ], [ %next, %loop ]
  %address = getelementptr i32, ptr %base, i64 %iv
  %load = load i32, ptr %address
  %next = add i64 %iv, %stride
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}

define void @unsupported(i1 %again) {
entry:
  br label %loop
loop:
  %wide = phi i128 [ 0, %entry ], [ %wide_next, %loop ]
  %bit = phi i1 [ false, %entry ], [ %bit_next, %loop ]
  %float = phi float [ 0.0, %entry ], [ %float_next, %loop ]
  %wide_next = add i128 %wide, 1
  %bit_next = xor i1 %bit, true
  %float_next = fadd float %float, 1.0
  br i1 %again, label %loop, label %exit
exit:
  ret void
}

define void @debug(i1 %again) !dbg !4 {
entry:
  br label %loop
loop:
  %iv = phi i64 [ 0, %entry ], [ %next, %loop ]
  #dbg_value(i64 %iv, !7, !DIExpression(), !8)
  %next = add i64 %iv, 1
  call void @sink(i64 %iv, i64 %iv)
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
!llvm.dbg.cu = !{!0}
!llvm.module.flags = !{!3, !9}
!0 = distinct !DICompileUnit(language: DW_LANG_C, file: !1, producer: "llparse", isOptimized: true, runtimeVersion: 0, emissionKind: FullDebug)
!1 = !DIFile(filename: "users.c", directory: "/")
!2 = !DISubroutineType(types: !5)
!3 = !{i32 2, !"Dwarf Version", i32 4}
!4 = distinct !DISubprogram(name: "debug", scope: !1, file: !1, line: 1, type: !2, scopeLine: 1, spFlags: DISPFlagDefinition, unit: !0, retainedNodes: !5)
!5 = !{}
!7 = !DILocalVariable(name: "iv", scope: !4, file: !1, line: 1, type: !10)
!8 = !DILocation(line: 1, column: 1, scope: !4)
!9 = !{i32 2, !"Debug Info Version", i32 3}
!10 = !DIBasicType(name: "long", size: 64, encoding: DW_ATE_signed)
