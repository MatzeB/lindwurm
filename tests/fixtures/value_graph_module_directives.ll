source_filename = "demo\22.c"
target datalayout = "e-p:64:64"
target triple = "x86_64-apple-darwin"
module asm ".globl test"
module asm "nop"
$group = comdat any
$"quoted group" = comdat largest
define void @f() {
entry:
  ret void
}
