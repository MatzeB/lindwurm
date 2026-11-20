; Function alignment: the preferred one, `prefalign(N)`, in place of the
; target's 16 bytes, raised to the minimum, `align N`. Optimizing for size
; drops the default, not an explicit preference. llc writes the same
; `.p2align` for an assembler other than its own.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @plain() {
  ret void
}

; What clang 23 writes for a function declared aligned, like snappy's
; DecompressAllTags.
define void @declared_aligned() align 32 prefalign(32) {
  ret void
}

define void @preferred_above_minimum() align 8 prefalign(64) {
  ret void
}

define void @minimum_above_preferred() align 64 prefalign(16) {
  ret void
}

define void @preferred_unaligned() prefalign(1) {
  ret void
}

define void @minimum_only() align 32 {
  ret void
}

define void @size() optsize {
  ret void
}

define void @size_preferred() optsize prefalign(32) {
  ret void
}

define void @size_minimum() minsize align 4 {
  ret void
}
