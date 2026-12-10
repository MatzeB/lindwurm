target triple = "x86_64-unknown-linux-gnu"

module asm "# module bytes: \FF\80\C3\A9\0Dend"
@"symbol\FE" = global i8 0, section ".data.raw\FF"

define void @inline_asm_bytes() {
  call void asm sideeffect "# bytes: \FF\80\C3\A9\0Dend", ""()
  ret void
}
