; Debug information with integers at and beyond 64 bits: enumerations of 128
; bits, signed and unsigned, whose enumerators are blocks of 16 bytes, as
; clang writes them; an unsigned one of 64 bits; and constant variables with
; negative DW_OP_consts operands, which LLVM prints as unsigned 64-bit
; numbers. The references of the variables to their types show whether the
; DIE sizes agree with what the assembler wrote.
target triple = "x86_64-unknown-linux-gnu"

@u = global i128 1, align 16, !dbg !0

!llvm.dbg.cu = !{!2}
!llvm.module.flags = !{!4, !5}

!0 = !DIGlobalVariableExpression(var: !1, expr: !DIExpression())
!1 = distinct !DIGlobalVariable(name: "u", scope: !2, file: !3, line: 2, type: !10, isLocal: false, isDefinition: true)
!2 = distinct !DICompileUnit(language: DW_LANG_C_plus_plus_14, file: !3, producer: "clang", isOptimized: true, runtimeVersion: 0, emissionKind: FullDebug, enums: !6, globals: !7)
!3 = !DIFile(filename: "wide.cpp", directory: "/src")
!4 = !{i32 7, !"Dwarf Version", i32 5}
!5 = !{i32 2, !"Debug Info Version", i32 3}
!6 = !{!10, !20, !30}
!7 = !{!0, !40, !42, !44}

!10 = !DICompositeType(tag: DW_TAG_enumeration_type, name: "Signed", file: !3, line: 1, baseType: !11, size: 128, flags: DIFlagEnumClass, elements: !12)
!11 = !DIBasicType(name: "__int128", size: 128, encoding: DW_ATE_signed)
!12 = !{!13, !14, !15, !16}
!13 = !DIEnumerator(name: "one", value: 1)
!14 = !DIEnumerator(name: "minus_one", value: -1)
!15 = !DIEnumerator(name: "zetta", value: 1180591620717411303424)
!16 = !DIEnumerator(name: "minus_zetta", value: -1180591620717411303424)

!20 = !DICompositeType(tag: DW_TAG_enumeration_type, name: "Unsigned", file: !3, line: 2, baseType: !21, size: 128, flags: DIFlagEnumClass, elements: !22)
!21 = !DIBasicType(name: "unsigned __int128", size: 128, encoding: DW_ATE_unsigned)
!22 = !{!23, !24, !25}
!23 = !DIEnumerator(name: "uone", value: 1, isUnsigned: true)
!24 = !DIEnumerator(name: "uzetta", value: 1180591620717411303424, isUnsigned: true)
!25 = !DIEnumerator(name: "umax", value: 340282366920938463463374607431768211455, isUnsigned: true)

!30 = !DICompositeType(tag: DW_TAG_enumeration_type, name: "Long", file: !3, line: 3, baseType: !31, size: 64, flags: DIFlagEnumClass, elements: !32)
!31 = !DIBasicType(name: "unsigned long", size: 64, encoding: DW_ATE_unsigned)
!32 = !{!33}
!33 = !DIEnumerator(name: "lmax", value: 18446744073709551615, isUnsigned: true)

!40 = !DIGlobalVariableExpression(var: !41, expr: !DIExpression(DW_OP_consts, 18446744073709551609, DW_OP_stack_value))
!41 = distinct !DIGlobalVariable(name: "minus_seven", scope: !2, file: !3, line: 4, type: !50, isLocal: true, isDefinition: true)
!42 = !DIGlobalVariableExpression(var: !43, expr: !DIExpression(DW_OP_consts, 9223372036854775808, DW_OP_stack_value))
!43 = distinct !DIGlobalVariable(name: "min", scope: !2, file: !3, line: 5, type: !50, isLocal: true, isDefinition: true)
!44 = !DIGlobalVariableExpression(var: !45, expr: !DIExpression(DW_OP_constu, 18446744073709551609, DW_OP_stack_value))
!45 = distinct !DIGlobalVariable(name: "unsigned_operand", scope: !2, file: !3, line: 6, type: !51, isLocal: true, isDefinition: true)
!50 = !DIBasicType(name: "long", size: 64, encoding: DW_ATE_signed)
!51 = !DIBasicType(name: "short", size: 16, encoding: DW_ATE_signed)
