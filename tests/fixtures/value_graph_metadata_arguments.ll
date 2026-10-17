declare void @llvm.test.sink(metadata, metadata)
define i32 @metadata_values(i32 %x) {
entry:
  call void @llvm.test.sink(metadata i32 %later, metadata !0)
  %later = add i32 %x, 1
  call void @llvm.test.sink(metadata !"string", metadata !DIExpression(DW_OP_plus_uconst, 4)) [ "tagged"(metadata !{}) ]
  ret i32 %later
}
!0 = !{}
