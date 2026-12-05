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
    driver::compile_llvm(llvm, &options).unwrap()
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
    let again = llparse::mir_print::print_file(&module(&mir));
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
            let again = llparse::mir_print::print_file(&module(&mir));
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
