target datalayout = "e-m:o-p:64:64-Fi16-Fn32-S128"
@function_slot = global ptr @f
define void @f() align 64 {
entry:
  ret void
}
