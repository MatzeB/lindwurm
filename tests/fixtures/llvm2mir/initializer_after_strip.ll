; Loads from constant globals fold to their initializers, which the load folding reads with
; the transfer's naming of the module: after @stripped is transferred and its definition
; stripped, a `blockaddress` of its unnamed block keeps its number, and an unnamed global
; its name.
target triple = "x86_64-unknown-linux-gnu"

@target = internal constant ptr blockaddress(@stripped, %2)
@named = internal constant ptr blockaddress(@stripped, %done)
@unnamed = internal constant ptr @0
@0 = internal constant i32 11

define i32 @stripped(i32 %x, i32) {
entry:
  %1 = add i32 %x, %0
  %c = icmp eq i32 %1, 0
  br i1 %c, label %2, label %done
2:
  ret i32 1
done:
  ret i32 0
}

define ptr @reader() {
  %p = load ptr, ptr @target
  ret ptr %p
}

define ptr @named_reader() {
  %p = load ptr, ptr @named
  ret ptr %p
}

define ptr @unnamed_reader() {
  %p = load ptr, ptr @unnamed
  ret ptr %p
}
