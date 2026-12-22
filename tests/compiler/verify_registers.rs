//! The register-lifetime verifier (`mir/verify_registers.rs`, Python's
//! `mir/verify_registers.py`) on allocated functions: what it accepts after register allocation
//! and the prologue, and the overlaps, clobbers and early clobbers it rejects (Python's
//! `test_register_verifier`, `test_regalloc_ssa`, `test_prologue_epilogue`, `test_frame_pointer`
//! and `test_asm2mir_calls`).
use llparse::driver::{self, Options, Selection};
use llparse::mir::Type;

const REGALLOC: &str = "x86.regalloc.x86_allocate_registers";
const PROLOGUE: &str = "x86.prologue_epilogue.x86_prologue_epilogue";

/// The MIR of the first function of `llvm` after the stage `stop_after`.
fn compiled(llvm: &str, stop_after: &str) -> String {
    let options = Options {
        selection: Selection {
            stop_after: Some(stop_after.into()),
            ..Selection::default()
        },
        ..Options::default()
    };
    driver::compile_llvm(llvm, &options)
        .unwrap()
        .into_utf8()
        .unwrap()
}

fn module(mir: &str) -> llparse::mir::Module {
    llparse::mir_parse::parse_file(mir).unwrap()
}

fn errors(mir: &str) -> String {
    errors_of(&module(mir))
}

fn errors_of(module: &llparse::mir::Module) -> String {
    module
        .verify()
        .into_iter()
        .map(|e| format!("{}: {}", e.context, e.message))
        .collect::<Vec<_>>()
        .join("\n")
}

/// `text` with `from` replaced once, which must be there.
fn replaced(text: &str, from: &str, to: &str) -> String {
    assert!(text.contains(from), "{from:?} in\n{text}");
    text.replacen(from, to, 1)
}

const DIAMOND: &str = "declare void @callee()
define double @restore(double %a, i32 %condition) {
entry:
  ; No heuristic predicts `ugt 7`: both ways are equally likely.
  %cond = icmp ugt i32 %condition, 7
  br i1 %cond, label %skip, label %call
skip:
  br label %join
call:
  call void @callee()
  br label %join
join:
  %result = fadd double %a, 1.0
  ret double %result
}
";

#[test]
fn an_allocated_function_verifies_also_after_a_round_trip() {
    let mir = compiled(DIAMOND, REGALLOC);
    assert_eq!(errors(&mir), "");
    // Serializing and parsing discards every allocator object; the text still carries everything
    // needed to verify the allocation.
    let again = llparse::mir_print::print_file(&module(&mir))
        .into_utf8()
        .unwrap();
    assert_eq!(errors(&again), "");
}

#[test]
fn an_old_unrewritten_use_is_rejected_even_with_the_correct_register() {
    // The value the call clobbers, in XMM0, instead of its reload after the call.
    let mir = compiled(DIAMOND, REGALLOC);
    let stale = replaced(&mir, "> ^exit %18, %20,", "> ^exit %18, %13,");
    let found = errors(&stale);
    assert!(
        found.contains("Clobber overwrites live value %13 in $XMM0"),
        "{found}"
    );
}

#[test]
fn a_stale_pre_call_argument_is_rejected() {
    // test_asm2mir_calls: a value in a register the call clobbers, read after the call. The
    // reload of the argument after the call becomes a copy of its register before the call.
    let mir = compiled(
        "declare void @g(i64)\ndefine i64 @f(i64 %x) {\n  call void @g(i64 %x)\n  ret i64 %x\n}\n",
        REGALLOC,
    );
    assert_eq!(errors(&mir), "");
    let entry = mir
        .lines()
        .find(|line| line.trim_start().starts_with("^entry("))
        .unwrap();
    let argument = entry
        .split(", ")
        .find_map(|part| part.strip_suffix(":x.rdi"))
        .expect("the argument in RDI");
    let reload = mir
        .lines()
        .find(|line| line.contains("= x.MOV64rm [stack]"))
        .unwrap();
    let (results, _) = reload.split_once(" = ").unwrap();
    let value = results.split(", ").nth(1).unwrap();
    let stale = replaced(
        &mir,
        reload,
        &format!("{value} = x.MOV64rr {argument}:x.gr64"),
    );
    let found = errors(&stale);
    assert!(
        found.contains(&format!("Clobber overwrites live value {argument} in $RDI")),
        "{found}"
    );
}

#[test]
fn an_old_rsp_live_across_the_prologue_is_rejected() {
    let mir = compiled(
        "declare i64 @g() define i64 @f() { %r = call i64 @g() ret i64 42 }",
        PROLOGUE,
    );
    assert_eq!(errors(&mir), "");
    let line = mir
        .lines()
        .find(|line| line.contains("= x.ADD64ri32"))
        .unwrap();
    let entry = mir
        .lines()
        .find(|line| line.contains("= x.SUB64ri32"))
        .unwrap();
    // The epilogue reads the RSP of before the prologue, which is then still live beside the
    // adjusted one.
    let before = entry
        .split("] ")
        .nth(1)
        .unwrap()
        .split(", ")
        .next()
        .unwrap();
    let after = line.split("] ").nth(1).unwrap().split(", ").next().unwrap();
    let stale = replaced(&mir, line, &line.replacen(after, before, 1));
    let found = errors(&stale);
    assert!(found.contains("Register overlap"), "{found}");
}

const KINDS: [&str; 5] = ["none", "reserved", "non-leaf", "non-leaf-no-reserve", "all"];

/// The opcodes of the operations that define RBP.
fn rbp_definitions(mir: &str) -> Vec<String> {
    mir.lines()
        .filter_map(|line| {
            let (results, operation) = line.split_once(" = ")?;
            if !(results.contains(":x.rbp") || results.contains("[x.rbp]")) {
                return None;
            }
            let name = operation.split([' ', '\t']).next()?;
            Some(name.trim_start_matches("x.").to_string())
        })
        .collect()
}

#[test]
fn the_frame_record_verifies_for_every_frame_pointer_kind() {
    for kind in KINDS {
        for (body, nonleaf) in [
            ("ret i64 1", false),
            ("%v = tail call i64 @g() ret i64 %v", false),
            ("%v = call i64 @g() %r = add i64 %v, 1 ret i64 %r", true),
        ] {
            let mir = compiled(
                &format!(
                    "declare i64 @g()\ndefine i64 @f() #0 {{ {body} }}\n\
                     attributes #0 = {{ \"frame-pointer\"=\"{kind}\" }}\n"
                ),
                PROLOGUE,
            );
            assert_eq!(errors(&mir), "", "{kind}, {body}");
            let framed =
                kind == "all" || (matches!(kind, "non-leaf" | "non-leaf-no-reserve") && nonleaf);
            let expected: Vec<String> = if framed {
                vec!["MOV64rr".into(), "POP64r".into()]
            } else {
                vec![]
            };
            assert_eq!(rbp_definitions(&mir), expected, "{kind}, {body}\n{mir}");
            let again = llparse::mir_print::print_file(&module(&mir))
                .into_utf8()
                .unwrap();
            assert_eq!(errors(&again), "", "{kind}, {body}");
        }
    }
}

/// A leaf function that needs more registers than there are, after the prologue.
fn pressured_leaf(kind: &str) -> String {
    let loads: String = (0..20)
        .map(|i| {
            format!(
                "%p{i} = getelementptr i64, ptr %p, i64 {i}\n%v{i} = load volatile i64, ptr %p{i}\n"
            )
        })
        .collect();
    let sums: String = (1..19)
        .map(|i| format!("%s{i} = add i64 %s{}, %v{i}\n", i - 1))
        .collect();
    let mir = compiled(
        &format!(
            "define i64 @f(ptr %p) \"frame-pointer\"=\"{kind}\" {{\n{loads}%s0 = add i64 %v19, %v0\n\
             {sums}ret i64 %s18\n}}\n"
        ),
        PROLOGUE,
    );
    assert_eq!(errors(&mir), "", "{kind}");
    mir
}

fn uses_rbp(mir: &str) -> bool {
    mir.lines().any(|line| {
        line.split_once(" = ")
            .is_some_and(|(results, _)| results.contains("[x.rbp]") || results.contains(":x.rbp"))
    })
}

#[test]
fn a_pressured_leaf_reserves_rbp_only_where_the_kind_says_so() {
    for kind in ["reserved", "non-leaf"] {
        assert!(!uses_rbp(&pressured_leaf(kind)), "{kind}");
    }
    // Without calls, non-leaf-no-reserve leaves RBP to the allocator, as none does.
    for kind in ["none", "non-leaf-no-reserve"] {
        assert!(uses_rbp(&pressured_leaf(kind)), "{kind}");
    }
}

const EARLY_CLOBBER_DIVISOR: &str =
    include_str!("../../python/test/x86/arith/early_clobber_divisor.mi");

#[test]
fn a_guarded_divide_cannot_read_its_divisor_in_rdx() {
    for opcode in ["DIV64r_GUARDED", "IDIV64r_GUARDED", "DIV64r_FAST32"] {
        let text = EARLY_CLOBBER_DIVISOR.replace("x.DIV64r_GUARDED", &format!("x.{opcode}"));
        let found = errors(&text);
        assert!(found.contains("Early-clobber result"), "{opcode}: {found}");
        let separate = text.replace("%divisor:x.rdx", "%divisor:x.rcx");
        assert_eq!(errors(&separate), "", "{opcode}");
        // Without the mark, the verifier of the operand descriptions asks for it.
        let mut module = module(&separate);
        let context = &mut module.contexts[0];
        let function = &module.functions[0];
        let entry = function.blocks(context)[0];
        let division = context.block(entry).operations()[0];
        let remainder = context.operation(division).results()[2];
        let mut ty = context.value(remainder).ty.clone();
        let Type::Register(fixed) = &mut ty else {
            panic!("a fixed remainder")
        };
        fixed.early_clobber = false;
        context.set_value_type(remainder, ty);
        let found = errors_of(&module);
        assert!(
            found.contains("it must be early_clobber"),
            "{opcode}: {found}"
        );
    }
}

/// An AVX2 gather faults unless its destination, mask and index are three registers: its results
/// are early clobbers, from the opcode on, so that the register verifier keeps them out of the
/// registers of the other operands (Python's `test_gather_early_clobber`). The pass-through and
/// the index are one value, as the zeros of a gather through a broadcast address are.
const GATHER: &str = "target triple = \"x86_64-unknown-linux-gnu\"
target datalayout = \"e-m:e-i64:64-f80:128-n8:16:32:64-S128\"
x = import x86
func @f {
  ^entry(%0:state, %base:x.gr64, %zero:x.vr256, %mask:x.vr256):
    %1:state, %value:x.vr256, %done:x.vr256 = x.VPGATHERDDYrm [(#3,#4)] %0:state, %zero:x.vr256, %mask:x.vr256, %base:x.gr64, %zero:x.vr256
    x.RET64
    > ^exit %1
  ^exit(%2:state):
}
";

/// The sixteen VEX gathers selection makes (Python's `_FORMS`).
const AVX2_GATHERS: [&str; 16] = [
    "VGATHERDPDrm",
    "VGATHERDPDYrm",
    "VGATHERQPDrm",
    "VGATHERQPDYrm",
    "VGATHERDPSrm",
    "VGATHERDPSYrm",
    "VGATHERQPSrm",
    "VGATHERQPSYrm",
    "VPGATHERDQrm",
    "VPGATHERDQYrm",
    "VPGATHERQQrm",
    "VPGATHERQQYrm",
    "VPGATHERDDrm",
    "VPGATHERDDYrm",
    "VPGATHERQDrm",
    "VPGATHERQDYrm",
];

#[test]
fn every_avx2_gather_writes_its_results_early() {
    use llparse::x86::instructions::{Opcode, OperandSpec};
    for name in AVX2_GATHERS {
        let opcode = Opcode::by_name(name).unwrap();
        let results: Vec<_> = opcode
            .info()
            .operands()
            .iter()
            .filter_map(|spec| match spec {
                OperandSpec::WriteRegister {
                    early_clobber,
                    tied_to,
                    ..
                } => Some((*early_clobber, *tied_to)),
                _ => None,
            })
            .collect();
        assert_eq!(results.len(), 2, "{name}");
        for (early_clobber, tied_to) in results {
            assert!(early_clobber && tied_to.is_some(), "{name}");
        }
    }
}

#[test]
fn parsed_gather_results_take_the_mark_from_the_opcode() {
    let module = module(GATHER);
    let context = &module.contexts[0];
    let entry = module.functions[0].blocks(context)[0];
    let gather = context.block(entry).operations()[0];
    for &result in &context.operation(gather).results()[1..] {
        let Type::Class(constraint) = &context.value(result).ty else {
            panic!("a register class result")
        };
        assert!(constraint.early_clobber);
    }
    assert_eq!(errors_of(&module), "");
}

#[test]
fn verifier_requires_the_gather_mark() {
    let mut module = module(GATHER);
    let context = &mut module.contexts[0];
    let entry = module.functions[0].blocks(context)[0];
    let gather = context.block(entry).operations()[0];
    let result = context.operation(gather).results()[1];
    let mut ty = context.value(result).ty.clone();
    let Type::Class(constraint) = &mut ty else {
        panic!("a register class result")
    };
    constraint.early_clobber = false;
    context.set_value_type(result, ty);
    let found = errors_of(&module);
    assert!(
        found.contains("result 1 (dst) is written before the operands are read"),
        "{found}"
    );
}

/// The same class operand and result occupy RAX. Only a call can consume
/// the input before writing its clobbers and produce the output afterwards.
#[test]
fn only_calls_can_read_and_return_class_values_in_clobbers() {
    use llparse::x86::registers::RegisterUnits;
    for (opcode, call) in [
        (r#"x.INLINEASM ["", ("r1", "o1"), 0x3]"#, false),
        ("x.CALL64r [0x3]", true),
    ] {
        let m = module(&format!(
            r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e"
x = import x86
func @f scheduled registers_assigned {{
  ^entry(%0:state, %1:x.gr64[x.rax]):
    %2:state, %3:x.gr64[x.rax] = {opcode} %0:state, %1:x.gr64
    x.RET64
    > ^exit %2, %3
  ^exit(%4:state, %5:x.rax):
}}
"#
        ));
        for quick in [false, true] {
            let errors = m.functions[0].verify_asking(
                &m.contexts[0],
                None,
                &[],
                &RegisterUnits::EMPTY,
                false,
                quick,
            );
            if call {
                assert!(errors.is_empty(), "{errors:?}");
            } else {
                assert_eq!(errors.len(), 2, "{errors:?}");
                assert!(errors[0].message.starts_with("Operand 1,"));
                assert!(errors[1].message.starts_with("Result "));
                assert!(
                    errors
                        .iter()
                        .all(|e| e.message.ends_with("which the operation clobbers"))
                );
            }
        }
    }
}
