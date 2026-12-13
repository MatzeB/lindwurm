//! Strength reduction on loops it once failed on, against Python's assembly.

use llparse::driver::{self, Options};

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
