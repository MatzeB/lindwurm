  $ export PYTHONPATH=${TESTDIR}/../..

  $ python -m llvm_parse.parser ${TESTDIR}/function_headers.ll
  $group = comdat any
  $in_own_comdat = comdat any
  declare i32 @personality_routine(...)
  define fastcc i32 @conventions(i32 %a) {
  0:
    ret i32 %a
  }
  declare x86_stdcallcc void @stdcall(i32)
  declare cc 1023 void @numbered_convention()
  declare tailcc void @tail_convention()
  declare riscv_vls_cc(256) void @vector_length_convention()
  define void @placed() section ".text.cold" partition "part" comdat($group) align 32 {
  0:
    ret void
  }
  define void @preferred_alignment() comdat($group) align 32 prefalign(32) {
  0:
    ret void
  }
  declare void @preferred_only() prefalign(64)
  define void @in_own_comdat() comdat {
  0:
    ret void
  }
  define void @collected() gc "statepoint-example" {
  0:
    ret void
  }
  define void @with_data() prefix i32 123 prologue i8 -112 personality ptr @personality_routine {
  0:
    ret void
  }
  define void @forward_personality() personality ptr @declared_later {
  0:
    ret void
  }
  declare i32 @declared_later(...)
  define void @other_space() addrspace(1) {
  0:
    ret void
  }
  define hidden coldcc noundef ptr @everything(ptr noundef %p) local_unnamed_addr #0 section "s" comdat($group) align 8 prefalign(16) gc "g" prefix i8 1 prologue i8 2 personality ptr @personality_routine !note !0 {
  0:
    ret ptr %p
  }
  declare !note !0 !other !1 void @declared_with_metadata()
  declare void @before_named_metadata()
  define "on_return" void @odd_attributes(i32 "plain" %a, i32 "key"="value" %b, ptr dead_on_return %p, ptr initializes((0, 4), (8, 12)) %q) {
  0:
    ret void
  }
  define void @align_among_attributes() nounwind #0 align 16 prefalign(16) {
  0:
    ret void
  }
  define void @0() {
  0:
    ret void
  }
  define ptr @1() {
  0:
    call void @0()
    ret ptr @0
  }
  attributes #0 = { nounwind }
  !named = !{!0}
  !0 = !{}
  !1 = !{!"other"}

  $ check() { printf '%s\n' "$@" | python -m llvm_parse.parser; }
  $ check 'declare void @f() align 3'
  line 1: Alignment is not a power of two
  [1]
  $ check 'declare void @f() prefalign(3)'
  line 1: Alignment is not a power of two
  [1]
  $ check 'declare void @f() prefalign(0)'
  line 1: Alignment is not a power of two
  [1]
  $ check 'declare void @f() prefalign 16'
  line 1: Expected '(', got '16'
  [1]
  $ check 'declare void @f() prefalign(16) align 16'
  line 1: Expected global, got 'align'
  [1]
  $ check 'declare void @f() comdat($nowhere)'
  Use of undefined comdat '$nowhere'
  [1]
  $ check 'define void @f() personality ptr @missing {' '  ret void' '}'
  Referenced globals without definition: @missing
  [1]
  $ check 'define void @1() {' '  ret void' '}' 'define void @0() {' '  ret void' '}'
  line 4: Variable expected to be numbered '@2' or greater
  [1]

Only a '}' ends a function body: one that runs to the end of the file is
rejected, as llvm-as does, after a terminator, inside a block or right after a
label.

  $ check 'define void @f() {' '  ret void'
  line 3: Found end of file when expecting more instructions
  [1]
  $ check 'define void @f() {'
  line 2: Found end of file when expecting more instructions
  [1]
  $ check 'define i32 @f() {' '  %x = add i32 1, 2'
  line 3: Found end of file when expecting more instructions
  [1]
  $ check 'define void @f() {' '  br label %b' 'b:'
  line 4: Found end of file when expecting more instructions
  [1]
  $ check 'define void @f() {' '  ret void' '}' 'define void @g() {' '  ret void'
  line 6: Found end of file when expecting more instructions
  [1]
