; Adapted from LLVM test/Verifier/noalias_scope_decl.ll at
; 096d061c1c2f91edef7186bd8b61067020f49898. Malformed argument cases are covered
; separately in llvm_noalias_declarations.rs. The default verifier accepts
; these functions; the optional domination check rejects test_dom02/dom03.

define void @test_single_scope01() {
  tail call void @llvm.experimental.noalias.scope.decl(metadata !2)
  ret void
}

define void @test_dom01() {
  tail call void @llvm.experimental.noalias.scope.decl(metadata !2)
  tail call void @llvm.experimental.noalias.scope.decl(metadata !8)
  ret void
}

define void @test_dom02() {
  tail call void @llvm.experimental.noalias.scope.decl(metadata !2)
  tail call void @llvm.experimental.noalias.scope.decl(metadata !6)
  ret void
}

define void @test_dom03() {
  tail call void @llvm.experimental.noalias.scope.decl(metadata !2)
  tail call void @llvm.experimental.noalias.scope.decl(metadata !2)
  ret void
}

declare void @llvm.experimental.noalias.scope.decl(metadata)
!2 = !{!3}
!3 = distinct !{!3, !4, !"test: pA"}
!4 = distinct !{!4, !"test"}
!6 = !{!3}
!7 = distinct !{!7, !4, !"test: pB"}
!8 = !{!7}
