source_filename = "\FFfile\00\22\5C"
target triple = "unknown-\80-\00"
module asm "\80asm\00\0A"
module asm "second\FF"
@g = global i32 0, section "\81section\00", partition "\82part\22\5C", code_model "large"
@alias = alias i32, ptr @g, partition "\83alias\00"
@dispatch = ifunc i32 (), ptr @resolver, partition "\84ifunc"
define ptr @resolver() {
entry:
  ret ptr null
}
define void @f() section "\85section" partition "\86partition" gc "\87gc\00" {
entry:
  ret void
}
