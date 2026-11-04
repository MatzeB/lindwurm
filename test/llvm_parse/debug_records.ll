; Debug records, use-list order directives, the ThinLTO summary and the bare
; operand list of a GenericDINode.
@global = global i32 0
@both = global [2 x ptr] [ptr @global, ptr @global]

define i32 @records(i32 %x, ptr %p) !dbg !6 {
entry:
    #dbg_value(i32 %later, !1, !DIExpression(), !2)
  %later = add i32 %x, 1
    #dbg_declare(ptr %p, !1, !DIExpression(DW_OP_plus_uconst, 8), !2)
    #dbg_value(!DIArgList(i32 %x, i32 %later), !1, !DIExpression(DW_OP_LLVM_arg, 0), !2)
    #dbg_label(!3, !2)
    #dbg_value(!DIArgList(i32 %x, i32 %sum), !1, !DIExpression(DW_OP_LLVM_arg, 1), !2)
    #dbg_assign(i32 7, !1, !DIExpression(), !4, ptr %p, !DIExpression(), !2)
  %sum = add i32 %later, %x
  ret i32 %sum
  uselistorder i32 %x, { 1, 0 }
}

; A kind name that starts with a digit is escaped.
define void @odd_kind() {
  ret void, !\342abc !5
}

define void @blocks(i32 %x) {
  %zero = icmp eq i32 %x, 0
  br i1 %zero, label %next, label %other

other:
  br label %next

next:
  ret void
  uselistorder label %next, { 1, 0 }
}

uselistorder ptr @global, { 1, 0 }

!0 = !GenericDINode(tag: 3, header: "some\00header", operands: {!5, !5, null})
!1 = !DILocalVariable(name: "x", scope: !6, file: !7, line: 1, type: !10)
!2 = !DILocation(line: 1, scope: !6)
!3 = !DILabel(scope: !6, name: "label", file: !7, line: 1)
!4 = distinct !DIAssignID()
!5 = !{}
!6 = distinct !DISubprogram(name: "records", scope: !7, file: !7, line: 1, type: !9, unit: !8, spFlags: DISPFlagDefinition)
!7 = !DIFile(filename: "debug_records.c", directory: "/")
!8 = distinct !DICompileUnit(language: DW_LANG_C11, file: !7, emissionKind: FullDebug)
!9 = !DISubroutineType(types: !5)
!10 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed)
!11 = !{i32 2, !"Debug Info Version", i32 3}
!llvm.dbg.cu = !{!8}
!llvm.module.flags = !{!11}

^0 = module: (path: "debug_records.ll", hash: (0, 0, 0, 0, 0))
^1 = gv: (name: "records", summaries: (function: (module: ^0, flags: (linkage: external), insts: 3)))
^2 = gv: (name: "odd_kind", summaries: (function: (module: ^0, flags: (linkage: external), insts: 1)))
^3 = gv: (name: "blocks", summaries: (function: (module: ^0, flags: (linkage: external), insts: 4)))
^4 = gv: (name: "global", summaries: (variable: (module: ^0, flags: (linkage: external), varFlags: (readonly: 0, writeonly: 0))))
^5 = gv: (name: "both", summaries: (variable: (module: ^0, flags: (linkage: external), varFlags: (readonly: 0, writeonly: 0), refs: (^4))))
^6 = blockcount: 3
