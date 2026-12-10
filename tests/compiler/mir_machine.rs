//! Machine instructions in MIR: properties, constraints and what the verifier rejects.

const HEADER: &str = "target triple = \"x86_64-unknown-linux-gnu\"\ntarget datalayout = \"e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128\"\nx = import x86\n";

fn errors(body: &str) -> Vec<String> {
    let module = llparse::mir_parse::parse_file(&format!("{HEADER}{body}")).unwrap();
    module.verify().into_iter().map(|e| e.message).collect()
}

fn parse_error(body: &str) -> String {
    llparse::mir_parse::parse_file(&format!("{HEADER}{body}"))
        .unwrap_err()
        .to_string()
}

const GOOD: &str = "func @f {\n  ^entry(%s:state, %a:x.rdi):\n    %t:state, %v:x.gr64 = x.MOV64rm [(#1)] %s:state, %a:x.gr64\n    x.RET64\n    > ^exit %t, %v\n  ^exit(%e:state, %o:x.rax):\n}\n";

#[test]
fn a_well_formed_load_verifies_and_round_trips() {
    assert_eq!(errors(GOOD), Vec::<String>::new());
    let module = llparse::mir_parse::parse_file(&format!("{HEADER}{GOOD}")).unwrap();
    let text = llparse::mir_print::print_file(&module).into_utf8().unwrap();
    assert!(
        text.contains("%t:state, %v:x.gr64 = x.MOV64rm [(#1)] %s:state, %a:x.gr64"),
        "{text}"
    );
}

#[test]
fn operand_classes_must_match_the_opcode() {
    // A load's state operand has to be a state.
    let bad = GOOD.replace(
        "%s:state, %a:x.gr64\n    x.RET64",
        "%a:x.gr64, %a:x.gr64\n    x.RET64",
    );
    let found = errors(&bad);
    assert!(
        found.iter().any(|e| e.contains("must be a state")),
        "{found:?}"
    );
    // The address base must be a 64-bit register, not a flags value.
    let bad = "func @f {\n  ^entry(%s:state, %f:x.eflags):\n    %t:state, %v:x.gr64 = x.MOV64rm [(#1)] %s:state, %f:x.gr64\n    x.RET64\n    > ^exit %t, %v\n  ^exit(%e:state, %o:x.rax):\n}\n";
    let found = errors(bad);
    assert!(
        found
            .iter()
            .any(|e| e.contains("read by an operand of x.gr64")),
        "{found:?}"
    );
}

#[test]
fn addresses_refer_to_existing_operands_and_slots() {
    let bad = GOOD.replace("(#1)", "(#7)");
    assert!(
        errors(&bad)
            .iter()
            .any(|e| e.contains("refers to operand 7"))
    );
    let bad = GOOD.replace("[(#1)]", "[slot(#1)]");
    assert!(
        errors(&bad)
            .iter()
            .any(|e| e.contains("unknown stack slot 'slot'"))
    );
}

#[test]
fn properties_and_opcodes_are_checked_when_parsed() {
    assert!(
        parse_error("func @f {\n  ^entry(%s:state):\n    x.MOV64rm %s:state\n}\n")
            .contains("expected '['")
    );
    assert!(
        parse_error("func @f {\n  ^entry(%s:state):\n    x.NOPE\n}\n")
            .contains("unknown x86 operation")
    );
    assert!(
        parse_error("func @f {\n  ^entry(%s:state):\n    %v:x.nonsense = x.RET64\n}\n")
            .contains("unknown register class")
    );
    assert!(
        parse_error("func @f {\n  ^entry(%s:state):\n    x.JMP_1 [$x.nonsense]\n}\n")
            .contains("expected")
    );
}

#[test]
fn edges_to_register_arguments_compare_registers_not_types() {
    // x.gr64<sub_32bit> feeding an x.gr64 argument is fine before allocation.
    let text = "func @f {\n  ^entry(%s:state, %a:x.rdi):\n    x.RET64\n    > ^exit %s, %a\n  ^exit(%e:state, %o:x.gr64):\n}\n";
    assert_eq!(errors(text), Vec::<String>::new());
    // After allocation a different register is an error.
    let text = "func @f registers_assigned {\n  ^entry(%s:state, %a:x.rdi):\n    x.RET64\n    > ^exit %s, %a\n  ^exit(%e:state, %o:x.rax):\n}\n";
    let found = errors(text);
    assert!(
        found
            .iter()
            .any(|e| e.contains("Register does not match block argument")),
        "{found:?}"
    );
}

#[test]
fn immediates_conditions_and_clobbers_round_trip() {
    let text = "func @f {\n  ^entry(%s:state, %a:x.rdi):\n    %f:x.eflags = x.CMP64ri32 [-5] %a:x.gr64\n    %b:x.gr64<sub_8bit> = x.SETCCr [$x.below] %f:x.eflags\n    %w:x.gr64 = x.MOV64ri [18446744073709551615]\n    x.RET64\n    > ^exit %s, %w, %b\n  ^exit(%e:state, %o:x.rax, %p:x.rdx):\n}\n";
    let module = llparse::mir_parse::parse_file(&format!("{HEADER}{text}")).unwrap();
    assert_eq!(module.verify().len(), 0);
    let printed = llparse::mir_print::print_file(&module).into_utf8().unwrap();
    assert!(printed.contains("x.CMP64ri32 [-5]") && printed.contains("[$x.below]"));
    assert!(
        printed.contains("x.MOV64ri [18446744073709551615]"),
        "{printed}"
    );
}

/// Python's `test_verifier_checks_how_a_landing_pad_is_entered`: the exception value of a pad is
/// fed by an `arbitrary`, and the pad is entered by the second edge of its invoke.
#[test]
fn the_verifier_checks_how_a_landing_pad_is_entered() {
    for (edges, message) in [
        ("> ^done %1\n    > ^pad %1, %x", "set by the unwinder"),
        ("> ^pad %1, %u\n    > ^done %1", "second edge of its invoke"),
        ("> ^done %1\n    > ^pad %1, %u", ""),
    ] {
        let body = format!(
            "g = import generic\nfunc @bad {{\n  ^entry(%0:state, %x:llvm<{{ ptr, i32 }}>, %f:llvm<ptr>):\n    \
             %u:llvm<{{ ptr, i32 }}> = g.arbitrary [state]\n    \
             %1:state = g.invoke [function_type=llvm<\"void ()\">] %f, %0\n    {edges}\n  \
             ^done(%2:state):\n    g.return\n    > ^exit %2\n  \
             ^pad(%3:state, %e:llvm<{{ ptr, i32 }}>) landing_pad(cleanup):\n    \
             g.resume %e, %3\n  ^exit(%4:state):\n}}\n"
        );
        let found = errors(&body);
        if message.is_empty() {
            assert!(
                !found.iter().any(|e| e.contains("landing pad")),
                "{found:?}"
            );
        } else {
            assert!(found.iter().any(|e| e.contains(message)), "{found:?}");
        }
    }
}
