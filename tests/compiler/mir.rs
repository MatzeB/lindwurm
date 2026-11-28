use llparse::mir::{self, FunctionProperty, OperationProperties, Type};

const HEADER: &str = "target triple = \"x86_64-unknown-linux-gnu\"\ntarget datalayout = \"e-p:64:64\"\ng = import generic\n";
fn parse(body: &str) -> mir::Module {
    llparse::mir_parse::parse_file(&format!("{HEADER}{body}")).unwrap()
}
fn assert_valid(module: &mir::Module) {
    let errors = module.verify();
    assert!(errors.is_empty(), "{errors:#?}");
}
#[test]
fn loop_example_roundtrips_and_tracks_all_uses() {
    let module = llparse::mir_parse::parse_file(include_str!("../../examples/count.mi")).unwrap();
    assert_valid(&module);
    let text = llparse::mir_print::print_file(&module);
    let again = llparse::mir_parse::parse_file(&text).unwrap();
    assert_valid(&again);
    assert_eq!(llparse::mir_print::print_file(&again), text);
    let c = &module.context;
    let f = &module.functions[0];
    assert_eq!(f.blocks(c).len(), 5);
    let header = f.blocks(c)[1];
    let i = c.block(header).arguments()[1];
    assert_eq!(c.value(i).uses().len(), 3); // comparison, increment, exit edge
}
#[test]
fn aliases_quoted_names_and_numeric_names_are_preserved() {
    let text = "target triple = \"generic\"\ntarget datalayout = \"e\"\nalias = import generic\nfunc @\"two words\\22\\C3\\A4\" {\n^\"with spaces\"(%0:i32, %\"0\":i32):\n  %\"value\\22\":i32 = alias.add %0, %\"0\"\n  alias.return\n  > ^exit %\"value\\22\"\n^exit(%result:i32):\n}\n";
    let module = llparse::mir_parse::parse_file(text).unwrap();
    assert_valid(&module);
    assert_eq!(module.functions[0].name, "two words\"ä");
    let canonical = llparse::mir_print::print_file(&module);
    assert!(canonical.contains("g = import generic"));
    assert!(canonical.contains("%\"0\":i32"));
    let parsed = llparse::mir_parse::parse_file(&canonical).unwrap();
    assert_valid(&parsed);
    assert_eq!(llparse::mir_print::print_file(&parsed), canonical);
}
#[test]
fn forward_values_resolve_but_only_scheduled_order_is_rejected() {
    let mut module = parse(
        "func @f {\n^entry:\n  %sum:i32 = g.add %later, %later\n  %later:i32 = g.iconst [3]\n  g.return\n  > ^exit %sum\n^exit(%result:i32):\n}\n",
    );
    assert_valid(&module);
    module.functions[0]
        .properties
        .insert(FunctionProperty::Scheduled);
    assert!(
        module
            .verify()
            .iter()
            .any(|e| e.message.contains("precedes definition"))
    );
}
#[test]
fn structured_data_types_constants_probabilities_and_frame_roundtrip() {
    let module = parse(
        r#"func @f {
  context {note: "quotes\" // literal\nline", data: [null, true, -3, 0.25, {key: "value"}],}
^entry(%state:state, %condition:i1, %p:i64<ptr>, %v:llvm<<4 x i32>>):
  %wide:i256 = g.iconst [123456789012345678901234567890123456789012345678901234567890]
  %f:llvm<double> = g.fconst [nan(0x42)]
  %g:llvm<ptr> = g.global [@"odd global", dso_local=true]
  %s:contents(slot) = g.arbitrary
  g.br [probabilities=(0x30000000, 0x50000000)] %condition
  > ^left
  > ^right
^left align=16 no_edge_hoist:
  g.return
  > ^exit %state
^right:
  g.return
  > ^exit %state
^exit(%out:state):
  frame {
    slot: size=32, align=16, does_not_escape=true, model=ssa, incoming=-8
    size=48
  }
}
"#,
    );
    assert_valid(&module);
    let text = llparse::mir_print::print_file(&module);
    let again = llparse::mir_parse::parse_file(&text).unwrap();
    assert_valid(&again);
    assert_eq!(llparse::mir_print::print_file(&again), text);
    let f = &module.functions[0];
    assert_eq!(f.stack_objects[0].incoming_offset, Some(-8));
    assert_eq!(f.frame_size, 48);
}
#[test]
fn multiple_functions_share_context_but_not_ssa_names() {
    let module = parse(
        "func @a {\n^entry(%x:i32):\n  g.return\n  > ^exit %x\n^exit(%y:i32):\n}\nfunc @b {\n^entry(%x:i32):\n  g.return\n  > ^exit %x\n^exit(%y:i32):\n}\n",
    );
    assert_valid(&module);
    assert_ne!(module.functions[0].body, module.functions[1].body);
    assert_ne!(
        module.functions[0].entry(&module.context),
        module.functions[1].entry(&module.context)
    );
}
#[test]
fn parser_reports_bad_input_with_source_locations() {
    for (body, message) in [
        ("func @f {\n^a:\n g.br\n > ^missing\n}\n", "never defined"),
        ("func @f {\n^a:\n g.br %missing\n > ^a\n}\n", "not defined"),
        ("func @f {\n^a(%x:i32, %x:i32):\n}\n", "defined twice"),
        ("func @f {\n^a:\n^a:\n}\n", "defined twice"),
        (
            "func @f {\n^a:\n g.no_such_opcode\n}\n",
            "unknown generic operation",
        ),
        ("func @f {\n^a:\n x.add\n}\n", "dialect alias"),
        (
            "func @f {\n^a:\n g.unreachable\n %x:i32 = g.iconst [1]\n}\n",
            "after terminator",
        ),
        ("func @f {\n^a:\n > ^a\n}\n", "follow a terminator"),
        ("func @f {\n^a(%x:i0):\n}\n", "positive"),
        ("func @f {\n^a(%x:llvm<>):\n}\n", "empty type"),
        ("func @f {\n^a:", "unterminated function"),
        (
            "func @f {\n context {a: 1, a: 2}\n}\n",
            "duplicate object key",
        ),
        (
            "func @f {\n^a:\n %x:i32 = g.iconst [garbage]\n}\n",
            "expected a number",
        ),
        ("func @f {\n^a align=3:\n}\n", "power of two"),
        ("func @f {\n# bad comment\n}\n", "comments use"),
    ] {
        let error = llparse::mir_parse::parse_file(&format!("{HEADER}{body}")).unwrap_err();
        assert!(error.message.contains(message), "{body:?}: {error}");
        assert!(error.line >= 4);
        assert!(error.column > 0);
    }
    assert!(
        llparse::mir_parse::parse_file("func @f {}\n")
            .unwrap_err()
            .message
            .contains("target triple")
    );
    assert!(
        llparse::mir_parse::parse_file("target triple = \"\"\n")
            .unwrap_err()
            .message
            .contains("nonempty")
    );
}
#[test]
fn verifier_reports_type_arity_probability_and_dependency_errors() {
    for (body, message) in [
        (
            "func @f {\n^a(%v:i32):\n g.br\n > ^exit %v\n^exit(%result:state):\n}\n",
            "operand type differs",
        ),
        (
            "func @f {\n^a:\n g.br\n > ^exit\n^exit(%result:i32):\n}\n",
            "operand count differs",
        ),
        (
            "func @f {\n^a(%v:i32):\n g.br %v\n > ^a %v\n > ^exit\n^exit:\n}\n",
            "condition must",
        ),
        (
            "func @f {\n^a:\n %x:i32 = g.add %y, %y\n %y:i32 = g.add %x, %x\n g.unreachable\n}\n",
            "cyclic operation",
        ),
        (
            "func @f {\n^a:\n g.br [probabilities=(1)]\n > ^exit\n^exit:\n}\n",
            "sum to 2^31",
        ),
        (
            "func @f {\n^a(%v:contents(missing)):\n}\n",
            "unknown stack object",
        ),
    ] {
        let module = parse(body);
        let errors = module.verify();
        assert!(
            errors.iter().any(|e| e.message.contains(message)),
            "{body:?}: {errors:#?}"
        );
    }
}
#[test]
fn dce_removes_unused_instructions_and_loop_argument_cycles() {
    let mut module = parse(
        "func @f {\n^entry(%state:state):\n %zero:i32 = g.iconst [0]\n g.br\n > ^loop %state, %zero\n^loop(%s:state, %dead:i32):\n %one:i32 = g.iconst [1]\n %next:i32 = g.add %dead, %one\n g.br\n > ^loop %s, %next\n^exit(%out:state):\n}\n",
    );
    assert_valid(&module);
    let f = &module.functions[0];
    assert!(mir::dead_code::remove_dead_code(&mut module.context, f));
    assert_valid(&module);
    let text = llparse::mir_print::print_file(&module);
    assert!(!text.contains("g.add"));
    assert!(!text.contains("g.iconst"));
    assert!(!text.contains("%dead"));
    assert!(!mir::dead_code::remove_dead_code(&mut module.context, f));
}
#[test]
fn mi_operand_removal_follows_constraints_and_use_lists() {
    let mut module = parse(
        "func @f {\n^entry(%a:state, %b:state):\n %joined:state = g.state_join %a:state, %b:state\n g.return\n > ^exit %joined\n^exit(%out:state):\n}\n",
    );
    assert_valid(&module);
    let f = &module.functions[0];
    let b = f.entry(&module.context).unwrap();
    let op = module.context.block(b).operations()[0];
    mir::remove_mi_operands(&mut module.context, op, 0, 1);
    let props = module
        .context
        .operation(op)
        .properties::<OperationProperties>()
        .unwrap();
    assert_eq!(props.operand_constraints, [Some(Type::State)]);
    assert_valid(&module);
}

/// Python's `test_store_state_layout`: a store takes its one state operand last and defines one
/// state result (75281766).
#[test]
fn store_state_layout() {
    for (operands, results, errors) in [
        ("%v, %p, %0", "%1:state", &[][..]),
        ("%v, %p", "", &["state operand", "state result"][..]),
        ("%0, %v, %p", "%1:state", &["state operand"][..]),
        ("%v, %p, %v", "%1:state", &["state operand"][..]),
        (
            "%v, %p, %0, %0",
            "%1:state, %2:state",
            &["state operand", "state result"][..],
        ),
    ] {
        let assign = if results.is_empty() {
            String::new()
        } else {
            format!("{results} = ")
        };
        let exit = if results.is_empty() { "%0" } else { "%1" };
        let text = format!(
            "target triple = \"x86_64-unknown-linux-gnu\"\ntarget datalayout = \"e-p:64:64\"\ng = import generic\nx = import x86\n\
             func @s32 {{\n  ^entry(%0:state, %p:i64<ptr>, %v:i32):\n    \
             {assign}g.store [align=4, volatile=true] {operands}\n    g.return\n    > ^exit {exit}\n  \
             ^exit(%9:state):\n}}\n"
        );
        let module = llparse::mir_parse::parse_file(&text).unwrap();
        let messages: Vec<String> = module.verify().iter().map(|e| e.to_string()).collect();
        for expected in errors {
            assert!(
                messages
                    .iter()
                    .any(|m| m.contains(&format!("Expected exactly one {expected}"))),
                "{operands} -> {results}: {messages:?}"
            );
        }
        if errors.is_empty() {
            assert!(
                !messages.iter().any(|m| m.contains("Expected exactly one")),
                "{messages:?}"
            );
        }
    }
}

/// Generic operations take the state their opcode declares and no other (Python's
/// `test/mir/verify.generic_state.t`): a call, an invoke and inline assembly have it last among
/// operands and results; an alloca or an intrinsic may have none; a division that reads the
/// arbitrary state writes none; a terminator without edges reads one and writes none; anything
/// else is pure.
#[test]
fn generic_operations_take_the_state_their_opcode_declares() {
    const STATE: &str = r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
data {
declare void @g(ptr)
declare i32 @h(i32) nounwind willreturn speculatable memory(none)
declare i32 @f(i32, i32, i64)
}
g = import generic
func @f {
  personality ptr null
  ^entry(%0:state, %a:llvm<i32>, %b:llvm<i32>, %n:llvm<i64>):
    %q:llvm<ptr>, %1:state = g.alloca [allocated_type=llvm<i8>] %n, %0
    %d:llvm<i32>, %2:state = g.udiv %a, %b, %1
    %g:llvm<ptr> = g.global [@g]
    %3:state = g.call [function_type=llvm<"void (ptr)">] %g, %q, %2
    %4:state = g.inline_asm_call [asm_string=bytes("6e6f70"), constraints=bytes(""), function_type=llvm<"void ()">, side_effects=true] %3
    %5:llvm<i32> = g.iconst [1]
    %6:llvm<i32> = g.iconst [2]
    %p:llvm<ptr> = g.alloca [allocated_type=llvm<i32>] %5
    %7:state = g.arbitrary_state
    %8:llvm<i32> = g.iconst [7]
    %e:llvm<i32> = g.udiv %a, %8, %7
    %h:llvm<ptr> = g.global [@h]
    %k:llvm<i32>, %9:state = g.call [function_type=llvm<"i32 (i32)">] %h, %d, %7
    g.switch [probabilities=(0x2aaaaaab, 0x2aaaaaab, 0x2aaaaaab)] %a, %5, %6
    > ^x %4
    > ^y %4
    > ^z %4
  ^x(%10:state):
    %11:llvm<{ ptr, i32 }> = g.arbitrary [state]
    %12:state = g.invoke [function_type=llvm<"void (ptr)">, probabilities=(0x7ffff800, 0x00000800)] %g, %p, %10
    > ^y %12
    > ^lp.pad %12, %11
  ^lp.pad(%13:state, %14:llvm<{ ptr, i32 }>) landing_pad(cleanup):
    g.br
    > ^lp %13
  ^lp(%15:state):
    g.resume %14, %15
  ^y(%16:state):
    %c:llvm<i1> = g.icmp [pred=$g.eq] %e, %k
    g.br [probabilities=(0x04000000, 0x7c000000)] %c
    > ^z %16
    > ^x %16
  ^z(%17:state):
    g.return
    > ^exit %17, %e
  ^exit(%18:state, %19:llvm<i32>):
}
"#;
    let errors = |text: &str| -> Vec<String> {
        let module = llparse::mir_parse::parse_file(text).unwrap();
        module.verify().iter().map(|e| e.to_string()).collect()
    };
    assert_eq!(errors(STATE), Vec::<String>::new());
    for (old, new, expected) in [
        // A call needs its state, as the last operand.
        (
            "%g, %q, %2\n",
            "%g, %q\n",
            "Expected a state operand, the last",
        ),
        (
            "%g, %q, %2\n",
            "%g, %2, %q\n",
            "Expected exactly one state operand, the last",
        ),
        // A division that may trap writes the state it reads.
        (
            "%d:llvm<i32>, %2:state = g.udiv %a, %b, %1\n    %g:llvm<ptr> = g.global [@g]\n    %3:state = g.call [function_type=llvm<\"void (ptr)\">] %g, %q, %2",
            "%d:llvm<i32> = g.udiv %a, %b, %1\n    %g:llvm<ptr> = g.global [@g]\n    %3:state = g.call [function_type=llvm<\"void (ptr)\">] %g, %q, %1",
            "Expected exactly one state result, the last",
        ),
        // An alloca without state writes none, and a pure operation takes none.
        (
            "%p:llvm<ptr> = g.alloca",
            "%p:llvm<ptr>, %99:state = g.alloca",
            "A state result needs a state operand",
        ),
        (
            "g.icmp [pred=$g.eq] %e, %k\n",
            "g.icmp [pred=$g.eq] %e, %k, %16\n",
            "The opcode reads no state",
        ),
        // A terminator without edges reads its state last and writes none; an invoke needs one.
        (
            "g.resume %14, %15",
            "g.resume %15, %14",
            "Expected exactly one state operand, the last",
        ),
        (
            "%g, %p, %10\n",
            "%g, %p\n",
            "Expected a state operand, the last",
        ),
    ] {
        assert_eq!(STATE.matches(old).count(), 1, "{old}");
        let found = errors(&STATE.replace(old, new));
        assert!(
            found.iter().any(|m| m.contains(expected)),
            "{new}: {found:?}"
        );
    }
}

/// A store goes on ordering what follows it: the state result its opcode describes stays
/// (Python's `test_mir_verify.py`).
#[test]
fn machine_instructions_keep_their_state_results() {
    let text = |store: &str| {
        format!(
            "target triple = \"x86_64-unknown-linux-gnu\"\ntarget datalayout = \"e-p:64:64\"\nx = import x86\n\
             func @f {{\n  ^entry(%s:state, %a:x.gr64, %b:x.gr64):\n    {store}\n    x.RET64\n    > ^exit %s\n  \
             ^exit(%9:state):\n}}\n"
        )
    };
    let errors = |text: &str| -> Vec<String> {
        let module = llparse::mir_parse::parse_file(text).unwrap();
        module.verify().iter().map(|e| e.to_string()).collect()
    };
    let kept = errors(&text(
        "%t:state = x.MOV64mr [(#2)] %s:state, %a:x.gr64, %b:x.gr64",
    ));
    assert!(
        !kept.iter().any(|m| m.contains("missing result")),
        "{kept:?}"
    );
    let dropped = errors(&text("x.MOV64mr [(#2)] %s:state, %a:x.gr64, %b:x.gr64"));
    assert!(
        dropped
            .iter()
            .any(|m| m.contains("missing result 0 (None)")),
        "{dropped:?}"
    );
}
