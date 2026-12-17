//! Strength reduction on loops it once failed on, against Python's assembly.

use llparse::driver::{self, Options, Selection};

/// The instructions and labels of `@f`.
fn code(input: &str) -> Vec<String> {
    let assembly = driver::compile_llvm(input, &Options::default()).unwrap();
    assembly
        .into_utf8()
        .unwrap()
        .lines()
        .skip_while(|&line| line != "f:")
        .skip(1)
        .take_while(|line| !line.starts_with(".Lfunc_end"))
        .filter(|line| !line.trim_start().starts_with(".cfi") && !line.contains(".p2align"))
        .map(|line| line.trim().replace('\t', " "))
        .collect()
}

/// The sum's description reads `%m`, which is deleted before the exit values are looked at.
#[test]
fn exit_values_of_a_sum_with_a_deleted_part() {
    let input = "target triple = \"x86_64-unknown-linux-gnu\"
define double @f() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %sum.next, %loop ]
  %t = trunc i64 %i to i32
  %m = mul i32 1, %t
  %s = sext i32 %m to i64
  %sum.next = add i64 %sum, %s
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, 0
  br i1 %done, label %exit, label %loop
exit:
  %r = sitofp i64 %sum.next to double
  ret double %r
}
";
    assert_eq!(
        code(input),
        [
            "xorl %eax, %eax",
            "xorl %ecx, %ecx",
            ".LBB0_1:",
            "movslq %ecx, %rdx",
            "addq %rdx, %rax",
            "incq %rcx",
            "jne .LBB0_1",
            "cvtsi2sd %rax, %xmm0",
            "retq",
        ]
    );
}

/// `%p` does not vary in the outer loop either, whose only outside predecessor ends with the
/// invoke that makes it: its expansion is `%p` itself, although it is not available there.
#[test]
fn the_result_of_the_invoke_in_front_of_the_loops() {
    let input = "target triple = \"x86_64-unknown-linux-gnu\"
define void @f(ptr %callee) personality ptr null {
entry:
  %p = invoke ptr %callee(i64 0)
          to label %outer unwind label %lpad
outer:
  br label %loop
lpad:
  %lp = landingpad { ptr, i32 }
          cleanup
  ret void
loop:
  %i = phi i64 [ 0, %outer ], [ %i.next, %loop ]
  %addr = getelementptr i16, ptr %p, i64 %i
  store i16 0, ptr %addr, align 2
  %i.next = add i64 %i, 1
  %t = trunc nsw i64 %i to i32
  %unused = call i32 @llvm.smin.i32(i32 %t, i32 0)
  br i1 false, label %outer, label %loop
}
declare i32 @llvm.smin.i32(i32, i32)
";
    assert!(code(input).contains(&"movw $0, (%rax,%rdx,2)".to_string()));
}

/// The inner loop's count after the loop is computed from the outer loop's counter, which Python
/// reuses although its update has wrap flags, and takes those off; a second counter of the same
/// values is what a refusal makes.
#[test]
fn an_exit_value_from_a_flagged_counter_around_the_loop() {
    let input = "target triple = \"x86_64-unknown-linux-gnu\"
define i64 @f(ptr %p, i64 %n) {
entry:
  br label %outer
outer:
  %offset = phi i64 [ 24, %entry ], [ %offset.next, %latch ]
  %row = phi i64 [ 0, %entry ], [ %row.next, %latch ]
  %sum = phi i64 [ 0, %entry ], [ %sum.next, %latch ]
  %end = getelementptr i8, ptr %p, i64 %offset
  %count = udiv exact i64 %offset, 24
  %extra = and i64 %n, 7
  br label %inner
inner:
  %left = phi i64 [ %count, %outer ], [ %left.next, %inner ]
  %at = phi ptr [ %end, %outer ], [ %before, %inner ]
  %i = phi i64 [ 0, %outer ], [ %i.next, %inner ]
  %before = getelementptr i8, ptr %at, i64 -24
  %v = load i64, ptr %before
  store i64 %v, ptr %at
  %left.next = add nsw i64 %left, -1
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %extra
  br i1 %done, label %latch, label %inner
latch:
  %left.out = phi i64 [ %left.next, %inner ]
  %sum.next = add i64 %sum, %left.out
  %row.next = add i64 %row, 1
  %offset.next = add nuw nsw i64 %offset, 24
  %last = icmp eq i64 %offset.next, 384
  br i1 %last, label %exit, label %outer
exit:
  ret i64 %sum.next
}
";
    let options = Options {
        selection: Selection {
            stop_after: Some("x86.strength_reduction.x86_strength_reduce".into()),
            ..Selection::default()
        },
        ..Options::default()
    };
    let reduced = driver::compile_llvm(input, &options)
        .unwrap()
        .into_utf8()
        .unwrap();
    assert_eq!(reduced.matches("[ 24, %entry ]").count(), 1, "{reduced}");
    assert!(
        reduced.contains("%lsr.udiv = udiv i64 %offset, 24"),
        "{reduced}"
    );
    assert!(
        reduced.contains("%offset.next = add i64 %offset, 24"),
        "{reduced}"
    );
}

/// The inner loop's start, `%p + 4 + %base`, finds `%next` right before it and reuses it. The
/// operands of `%next` would let a new sum stand in front of the outer loop, where `%next` is not
/// available.
#[test]
fn a_reused_offset_stays_in_the_outer_loop() {
    let input = "target triple = \"x86_64-unknown-linux-gnu\"
define void @f(ptr %p, ptr %q, i1 %c) {
entry:
  br label %outer
outer:
  %base = load i64, ptr %q
  %next = getelementptr i8, ptr %p, i64 4
  br label %inner
inner:
  %i = phi i64 [ 0, %outer ], [ %i.next, %inner ]
  %offset = add i64 %i, %base
  %addr = getelementptr i8, ptr %next, i64 %offset
  store i32 1, ptr %addr
  %i.next = add i64 %i, 1
  br i1 %c, label %outer, label %inner
}
";
    assert_eq!(
        code(input),
        [
            ".LBB0_1:",
            "movq (%rsi), %rax",
            "leaq (%rdi,%rax), %rax",
            "addq $4, %rax",
            ".LBB0_2:",
            "movl $1, (%rax)",
            "incq %rax",
            "testb $1, %dl",
            "je .LBB0_2",
            "jmp .LBB0_1",
        ]
    );
}
