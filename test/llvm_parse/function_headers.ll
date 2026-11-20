; Everything a function header can carry.
$group = comdat any
$in_own_comdat = comdat any

declare i32 @personality_routine(...)

define fastcc i32 @conventions(i32 %a) {
  ret i32 %a
}

declare x86_stdcallcc void @stdcall(i32)
declare cc 1023 void @numbered_convention()
declare tailcc void @tail_convention()
declare riscv_vls_cc(256) void @vector_length_convention()

define void @placed() section ".text.cold" partition "part" comdat($group) align 32 {
  ret void
}

; The preferred alignment follows the minimum, as clang 23 writes them for
; a function declared aligned; either may stand alone.
define void @preferred_alignment() comdat($group) align 32 prefalign(32) {
  ret void
}

declare void @preferred_only() prefalign(64)

define void @in_own_comdat() comdat {
  ret void
}

define void @collected() gc "statepoint-example" {
  ret void
}

define void @with_data() prefix i32 123 prologue i8 -112 personality ptr @personality_routine {
  ret void
}

define void @forward_personality() personality ptr @declared_later {
  ret void
}

declare i32 @declared_later(...)

define void @other_space() addrspace(1) {
  ret void
}

define dso_local hidden coldcc noundef ptr @everything(ptr noundef %p) local_unnamed_addr #0 section "s" comdat($group) align 8 prefalign(16) gc "g" prefix i8 1 prologue i8 2 personality ptr @personality_routine !note !0 {
  ret ptr %p
}

; A declaration has its attachments in front; what follows it is not one.
declare !note !0 !other !1 void @declared_with_metadata()
declare void @before_named_metadata()

; String attributes and attributes this parser has no keyword for.
define "on_return" void @odd_attributes(i32 "plain" %a, i32 "key"="value" %b, ptr dead_on_return %p, ptr initializes((0, 4), (8, 12)) %q) {
  ret void
}

; `align` may stand between the attributes.
define void @align_among_attributes() nounwind align 16 #0 prefalign(16) {
  ret void
}

define void @0() {
  ret void
}

define ptr @1() {
  call void @0()
  ret ptr @0
}

attributes #0 = { nounwind }

!named = !{!0}
!0 = !{}
!1 = !{!"other"}
