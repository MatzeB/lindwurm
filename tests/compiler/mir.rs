use llparse::mir::{self, FunctionProperty, OperationProperties, Type};

const HEADER: &str = "target triple = \"x86_64-unknown-linux-gnu\"\ntarget datalayout = \"e-p:64:64\"\ng = import generic\n";
fn parse(body: &str) -> mir::Module {
    llparse::mir_parse::parse_file(format!("{HEADER}{body}")).unwrap()
}
fn assert_valid(module: &mir::Module) {
    let errors = module.verify();
    assert!(errors.is_empty(), "{errors:#?}");
}
#[test]
fn loop_example_roundtrips_and_tracks_all_uses() {
    let module = llparse::mir_parse::parse_file(include_str!("../../examples/count.mi")).unwrap();
    assert_valid(&module);
    let text = llparse::mir_print::print_file(&module).into_utf8().unwrap();
    let again = llparse::mir_parse::parse_file(&text).unwrap();
    assert_valid(&again);
    assert_eq!(
        llparse::mir_print::print_file(&again).into_utf8().unwrap(),
        text
    );
    let c = &module.contexts[0];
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
    let canonical = llparse::mir_print::print_file(&module).into_utf8().unwrap();
    assert!(canonical.contains("g = import generic"));
    assert!(canonical.contains("%\"0\":i32"));
    let parsed = llparse::mir_parse::parse_file(&canonical).unwrap();
    assert_valid(&parsed);
    assert_eq!(
        llparse::mir_print::print_file(&parsed).into_utf8().unwrap(),
        canonical
    );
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
    slot: size=32, align=16, does_not_escape=true, model=ssa, incoming=-8, protected_array=2
    size=48
  }
}
"#,
    );
    assert_valid(&module);
    let text = llparse::mir_print::print_file(&module).into_utf8().unwrap();
    let again = llparse::mir_parse::parse_file(&text).unwrap();
    assert_valid(&again);
    assert_eq!(
        llparse::mir_print::print_file(&again).into_utf8().unwrap(),
        text
    );
    let f = &module.functions[0];
    assert_eq!(f.stack_objects[0].incoming_offset, Some(-8));
    assert_eq!(again.functions[0].stack_objects[0].protected_array, 2);
    assert!(text.contains("protected_array=2"));
    for rank in ["0", "3", "-1"] {
        let bad = text.replace("protected_array=2", &format!("protected_array={rank}"));
        let err = llparse::mir_parse::parse_file(bad).err().unwrap();
        assert_eq!(err.message, "expected array protection class 1 or 2");
    }
    assert_eq!(f.frame_size, 48);
}
#[test]
fn functions_have_contexts_of_their_own() {
    let module = parse(
        "func @a {\n^entry(%x:i32):\n  g.return\n  > ^exit %x\n^exit(%y:i32):\n}\nfunc @b {\n^entry(%x:i32):\n  g.return\n  > ^exit %x\n^exit(%y:i32):\n}\n",
    );
    assert_valid(&module);
    assert_eq!(module.contexts.len(), 2);
    for (context, function) in module.contexts.iter().zip(&module.functions) {
        let entry = function.entry(context).unwrap();
        assert_eq!(context.block(entry).arguments().len(), 1);
    }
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
        let error = llparse::mir_parse::parse_file(format!("{HEADER}{body}")).unwrap_err();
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
    assert_eq!(
        llparse::mir_parse::parse_file("target triple = \"\"\n")
            .unwrap_err()
            .message,
        "target triple must be non-empty"
    );
}
#[test]
fn verifier_reports_type_arity_probability_and_dependency_errors() {
    for (body, message) in [
        (
            "func @f {\n^a(%v:i32):\n g.br\n > ^exit %v\n^exit(%result:state):\n}\n",
            "Expected state value to match block argument",
        ),
        (
            "func @f {\n^a:\n g.br\n > ^exit\n^exit(%result:i32):\n}\n",
            "operand count differs",
        ),
        (
            "func @f {\n^a(%v:i32):\n g.br %v\n > ^a %v\n > ^exit\n^exit:\n}\n",
            "Expected an i1 condition",
        ),
        (
            "func @f {\n^a(%s:state):\n %x:i32 = g.add %y, %y\n %y:i32 = g.add %x, %x\n g.unreachable %s\n}\n",
            "Dependency cycle: g.add (%x) reads g.add (%y) reads g.add (%x)",
        ),
        (
            "func @f {\n^a:\n g.br [probabilities=(1)]\n > ^exit\n^exit:\n}\n",
            "1 successor probabilities for 1 outgoing edges",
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
    assert!(mir::dead_code::remove_dead_code(&mut module.contexts[0], f));
    assert_valid(&module);
    let text = llparse::mir_print::print_file(&module).into_utf8().unwrap();
    assert!(!text.contains("g.add"));
    assert!(!text.contains("g.iconst"));
    assert!(!text.contains("%dead"));
    assert!(!mir::dead_code::remove_dead_code(
        &mut module.contexts[0],
        f
    ));
}
#[test]
fn mi_operand_removal_follows_constraints_and_use_lists() {
    let mut module = parse(
        "func @f {\n^entry(%a:state, %b:state):\n %joined:state = g.state_join %a:state, %b:state\n g.return\n > ^exit %joined\n^exit(%out:state):\n}\n",
    );
    assert_valid(&module);
    let f = &module.functions[0];
    let b = f.entry(&module.contexts[0]).unwrap();
    let op = module.contexts[0].block(b).operations()[0];
    mir::remove_mi_operands(&mut module.contexts[0], op, 0, 1);
    let props = module.contexts[0]
        .properties::<OperationProperties>(op)
        .unwrap();
    assert!(props.operand_constraints.iter().eq(&[Some(Type::State)]));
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

/// A function with the state forms of generic MIR: calls, inline assembly, allocas with and
/// without state, divisions, a switch, an invoke and its landing pad, a resume and a return.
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
    %4:state = g.inline_asm_call [asm_string=b"nop", constraints=b"", function_type=llvm<"void ()">, side_effects=true] %3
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

/// Generic operations take the state their opcode declares and no other (Python's
/// `test/mir/verify.generic_state.t`): a call, an invoke and inline assembly have it last among
/// operands and results; an alloca or an intrinsic may have none; a division that reads the
/// arbitrary state writes none; a terminator without edges reads one and writes none; anything
/// else is pure.
#[test]
fn generic_operations_take_the_state_their_opcode_declares() {
    let errors = |text: &str| -> Vec<String> {
        let module = llparse::mir_parse::parse_file(text).unwrap();
        module.verify().iter().map(|e| e.to_string()).collect()
    };
    assert_eq!(errors(STATE), Vec::<String>::new());
    // ... or have none at all.
    let pure = STATE.replace(
        "%k:llvm<i32>, %9:state = g.call [function_type=llvm<\"i32 (i32)\">] %h, %d, %7",
        "%k:llvm<i32> = g.call [function_type=llvm<\"i32 (i32)\">] %h, %d",
    );
    assert_ne!(pure, STATE);
    assert_eq!(errors(&pure), Vec::<String>::new());
    for (old, new, expected) in [
        // A call needs its state, as the last operand.
        (
            "%g, %q, %2\n",
            "%g, %q\n",
            "Its attributes leave the call ordered: expected a state operand",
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
            "Its attributes leave the call ordered: expected a state operand",
        ),
        // A call whose attributes and callee's leave nothing to order (@h is speculatable,
        // willreturn, nounwind and memory(none)) may read the arbitrary state; any other call may
        // not.
        (
            "%h, %d, %7\n",
            "%g, %d, %7\n",
            "Its attributes leave the call ordered: it reads the arbitrary state",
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
            .any(|m| m.contains("missing result 0 (state)")),
        "{dropped:?}"
    );
}

fn verify_messages(text: &str) -> Vec<String> {
    let module = llparse::mir_parse::parse_file(text).unwrap();
    module.verify().iter().map(|e| e.to_string()).collect()
}

/// Generic operations relate their types as the LLVM instructions they stand for do, and a block
/// argument takes values of its own type (Python's `test/mir/verify.generic_types.t`).
#[test]
fn generic_operations_relate_their_types_as_llvm_does() {
    const TYPES: &str = r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
data {
declare i32 @f(i32, i32, <4 x i32>, i64, i1, { i32, i8 })
}
g = import generic
func @f {
  ^entry(%0:state, %a:llvm<i32>, %b:llvm<i32>, %v:llvm<<4 x i32>>, %i:llvm<i64>, %c:llvm<i1>, %s:llvm<{ i32, i8 }>):
    %1:llvm<i64> = g.iconst [0]
    %e:llvm<i32> = g.extract_element %v, %i
    %w:llvm<<4 x i32>> = g.insert_element %v, %e, %i
    %z:llvm<i32> = g.extract_element %w, %1
    %t:llvm<i8> = g.trunc %z
    %u:llvm<i32> = g.zext %t
    %m:llvm<i8> = g.extract_value [indices=(1)] %s
    %n:llvm<i32> = g.zext %m
    %r:llvm<{ i32, i8 }> = g.insert_value [indices=(1)] %s, %t
    %q:llvm<i1> = g.icmp [pred=$g.ult] %u, %n
    %x:llvm<i32> = g.add %a, %b
    %y:llvm<i32> = g.select %c, %x, %b
    g.br [probabilities=(0x40000000, 0x40000000)] %q
    > ^then %0
    > ^done %0, %y
  ^then(%2:state):
    g.br
    > ^done %2, %u
  ^done(%3:state, %p:llvm<i32>):
    g.return
    > ^exit %3, %p
  ^exit(%4:state, %5:llvm<i32>):
}
"#;
    assert_eq!(verify_messages(TYPES), Vec::<String>::new());
    // An i32 comparison result gives the branch on it a wrong condition too.
    let found = verify_messages(&TYPES.replace("%q:llvm<i1> = g.icmp", "%q:llvm<i32> = g.icmp"));
    assert!(
        found
            .iter()
            .any(|m| m.contains("g.br") && m.contains("Expected an i1 condition, got i32")),
        "{found:?}"
    );
    for (old, new, expected) in [
        (
            "%x:llvm<i32> = g.add %a, %b",
            "%x:llvm<i32> = g.add %a, %i",
            "Operands and result need one type, got i32, i64 -> i32",
        ),
        (
            "%y:llvm<i32> = g.select %c, %x, %b",
            "%y:llvm<i32> = g.select %q, %x, %i",
            "Both choices and the result need one type, got i32, i64 -> i32",
        ),
        (
            "%y:llvm<i32> = g.select %c, %x, %b",
            "%y:llvm<i32> = g.select %a, %x, %b",
            "Expected an i1 condition or one lane each, got i32",
        ),
        (
            "g.icmp [pred=$g.ult] %u, %n",
            "g.icmp [pred=$g.ult] %u, %i",
            "Operands need one type, got i32, i64",
        ),
        (
            "%q:llvm<i1> = g.icmp",
            "%q:llvm<i32> = g.icmp",
            "Expected i1 or a vector of i1 as long as the operands, got i32",
        ),
        (
            "%t:llvm<i8> = g.trunc %z",
            "%t:llvm<i8> = g.trunc %m",
            "Expected a narrower result, got i8 -> i8",
        ),
        (
            "%u:llvm<i32> = g.zext %t",
            "%u:llvm<i32> = g.zext %z",
            "Expected a wider result, got i32 -> i32",
        ),
        (
            "%z:llvm<i32> = g.extract_element %w, %1",
            "%z:llvm<i32> = g.extract_element %w, %v",
            "Expected an integer lane index, got <4 x i32>",
        ),
        (
            "g.insert_element %v, %e, %i",
            "g.insert_element %v, %i, %i",
            "Expected a lane of the vector and the vector, got <4 x i32>, i64 -> <4 x i32>",
        ),
        (
            "%m:llvm<i8> = g.extract_value [indices=(1)]",
            "%m:llvm<i8> = g.extract_value [indices=(0)]",
            "Member [0] of { i32, i8 } is not i8",
        ),
        (
            "g.insert_value [indices=(1)] %s, %t",
            "g.insert_value [indices=(1)] %s, %u",
            "Expected { i32, i8 } and its member [1], got i32 -> { i32, i8 }",
        ),
        (
            "> ^done %2, %u",
            "> ^done %2, %i",
            "Block argument of type i32 is passed i64",
        ),
    ] {
        assert_eq!(TYPES.matches(old).count(), 1, "{old}");
        let found = verify_messages(&TYPES.replace(old, new));
        assert!(
            found.iter().any(|m| m.contains(expected)),
            "{new}: {found:?}"
        );
    }

    // Once legalization has given an operation carriers, they agree instead and hold the width
    // it computes in.
    const LEGAL: &str = r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
data {
declare i1 @h(i8, i8, i64)
}
g = import generic
x = import x86
func @h {
  ^entry(%0:state, %a:i32<i8>[x.rdi], %b:i32<i8>[x.rsi], %c:i64[x.rdx]):
    %s:i32<i8> = g.add [bits=32] %a, %b
    %t:i32<i8> = g.trunc %c
    %q:i32<i1> = g.icmp [pred=$g.ult] %s, %t
    g.return
    > ^exit %0, %q
  ^exit(%1:state, %2:i32<i1>[x.rax]):
}
"#;
    assert_eq!(verify_messages(LEGAL), Vec::<String>::new());
    for (new, expected) in [
        (
            "g.add [bits=32] %a, %c",
            "Operands and result of a 32-bit operation need one carrier of at least 32 bits, got \
             i32, i64, i32",
        ),
        (
            "g.add [bits=64] %a, %b",
            "Operands and result of a 64-bit operation need one carrier of at least 64 bits, got \
             i32, i32, i32",
        ),
    ] {
        let found = verify_messages(&LEGAL.replace("g.add [bits=32] %a, %b", new));
        assert!(
            found.iter().any(|m| m.contains(expected)),
            "{new}: {found:?}"
        );
    }

    // Their source widths agree as well, as simplification reads values at them.
    for (changes, expected) in [
        (
            &[
                ("= g.trunc %c", "= g.iconst [3]"),
                ("%t:i32<i8>", "%t:i32<i7>"),
            ][..],
            "Integers of different widths: i8, i7 -> i1",
        ),
        (
            &[("%b:i32<i8>", "%b:i32<i7>")][..],
            "Integers of different widths: i8, i7 -> i8",
        ),
    ] {
        let mut text = LEGAL.to_string();
        for (old, new) in changes {
            assert_eq!(text.matches(old).count(), 1, "{old}");
            text = text.replace(old, new);
        }
        let found = verify_messages(&text);
        assert!(
            found.len() == 1 && found[0].contains(expected),
            "{changes:?}: {found:?}"
        );
    }
}

/// Generic terminators have the edges their opcode declares: `return` one to the exit block,
/// `unreachable` and `resume` none; a `br` and a `switch` as many as their operands say (Python's `test/mir/verify.generic_terminators.t`).
#[test]
fn generic_terminators_have_the_edges_their_opcode_declares() {
    for (old, new, expected) in [
        (
            "] %a, %5, %6\n",
            "] %a, %5\n",
            "A switch needs a selector and one case per edge past the default: 2 operands for 3 \
             edges",
        ),
        (
            "] %a, %5, %6\n",
            "] %a, %5, %n\n",
            "Cases need the selector's type, got i32, i32, i64",
        ),
        (
            "0x7c000000)] %c\n",
            "0x7c000000)] %e\n",
            "Expected an i1 condition, got i32",
        ),
        (
            "0x7c000000)] %c\n",
            "0x7c000000)]\n",
            "An unconditional branch needs 1 edge, got 2",
        ),
        (
            "    g.resume %14, %15\n",
            "    g.resume %14, %15\n    > ^lp %15\n",
            "NORETURN requires 0 outgoing edges, got 1",
        ),
        (
            "    > ^y %12\n    > ^lp.pad %12, %11\n",
            "    > ^lp.pad %12, %11\n    > ^y %12\n",
            // A generic invoke declares no shape (a funclet personality unwinds to blocks that
            // are no landing pads); the landing pad has its own check.
            "A landing pad is entered by the second edge of its invoke",
        ),
    ] {
        assert_eq!(STATE.matches(old).count(), 1, "{old}");
        let found = verify_messages(&STATE.replace(old, new));
        assert!(
            found.iter().any(|m| m.contains(expected)),
            "{new}: {found:?}"
        );
    }
}

/// Machine values before allocation: an operand's value must be in a register of the operand's
/// class, and an edge cannot pass a value of another register bank (Python's
/// `test/mir/verify.machine_values.t`).
#[test]
fn machine_values_fit_their_operands_and_edges() {
    const VALUES: &str = r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
x = import x86
func @flags scheduled {
  ^entry(%s:state, %a:x.rdi, %b:x.rsi):
    %f:x.eflags = x.CMP64rr %a:x.gr64, %b:x.gr64
    %g:x.eflags = x.CMP64rr %b:x.gr64, %a:x.gr64
    x.JCC_1 [$x.equal] %g:x.eflags
    > ^yes %s, %a
    > ^no %s, %b
  ^yes(%ys:state, %y:x.gr64):
    x.RET64
    > ^exit %ys, %y
  ^no(%ns:state, %n:x.gr64):
    x.RET64
    > ^exit %ns, %n
  ^exit(%xs:state, %xr:x.rax):
}
func @lanes {
  ^entry(%s:state, %a:x.ymm0):
    %w:x.vr256 = x.VPADDDYrr %a:x.vr256, %a:x.vr256
    %v:x.vr256 = x.VPADDDYrr %w:x.vr256, %w:x.vr256
    x.RET64
    > ^exit %s, %v
  ^exit(%xs:state, %xr:x.ymm0):
}
"#;
    assert_eq!(verify_messages(VALUES), Vec::<String>::new());
    // The edits of each case, and the messages it gives.
    type Case<'a> = (&'a [(&'a str, &'a str)], &'a [&'a str]);
    let cases: [Case<'_>; 3] = [
        // A YMM value has no XMM register, though they share units.
        (
            &[(
                "%v:x.vr256 = x.VPADDDYrr %w:x.vr256, %w:x.vr256",
                "%v:x.vr128 = x.VPADDDrr %w:x.vr128, %w:x.vr128",
            )],
            &["value of x.vr256 read by an operand of x.vr128"],
        ),
        (
            &[(
                "%w:x.vr256 = x.VPADDDYrr %a:x.vr256, %a:x.vr256",
                "%w:x.vr128 = x.VPADDDrr %a:x.vr128, %a:x.vr128",
            )],
            &[
                "value in YMM0 read by an operand of x.vr128",
                "value of x.vr128 read by an operand of x.vr256",
            ],
        ),
        (
            &[
                ("%b:x.rsi):", "%b:x.rsi, %z:x.ymm1):"),
                ("> ^yes %s, %a", "> ^yes %s, %z"),
            ],
            &["A value in YMM1 cannot be copied to a block argument in x.gr64"],
        ),
    ];
    for (edits, expected) in cases {
        let mut text = VALUES.to_string();
        for (old, new) in edits {
            assert_eq!(text.matches(old).count(), 1, "{old}");
            text = text.replace(old, new);
        }
        let found = verify_messages(&text);
        for expected in expected {
            assert!(
                found.iter().any(|m| m.contains(expected)),
                "{edits:?}: {found:?}"
            );
        }
    }
    // Once scheduled, a value of an unspillable register (the flags) must not be overwritten
    // while it is still read: the second comparison overwrites the flags the branch reads. The
    // check needs the registers, as the driver passes them.
    use llparse::x86::registers::RegisterUnits;
    let flags = [llparse::x86::registers::R_EFLAGS];
    let text = VALUES.replace(
        "x.JCC_1 [$x.equal] %g:x.eflags",
        "x.JCC_1 [$x.equal] %f:x.eflags",
    );
    let module = llparse::mir_parse::parse_file(&text).unwrap();
    assert!(module.verify().is_empty());
    let found: Vec<String> = module
        .verify_with(&flags, |_| RegisterUnits::EMPTY)
        .iter()
        .map(|e| e.to_string())
        .collect();
    assert!(
        found.iter().any(|m| m.contains("x.CMP64rr")
            && m.contains("Overwrites %f, which cannot be copied and is still read")),
        "{found:?}"
    );
    let module = llparse::mir_parse::parse_file(VALUES).unwrap();
    assert!(
        module
            .verify_with(&flags, |_| RegisterUnits::EMPTY)
            .is_empty()
    );
}

/// No value may be in a register the function's target does not have: results of a class and fixed
/// ones, block arguments and fixed operands (Python's `test_available_registers.py`).
#[test]
fn values_need_registers_the_target_has() {
    use llparse::x86::available_registers::missing_register_units;
    use llparse::x86::features::{FeatureAVX, FeatureAVX512, FeatureEGPR, Features};
    const MOVES: &str = r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
x = import x86
func @moves {
  ^entry(%s:state, %a:x.ymm1):
    %b:x.r16 = x.MOV64ri [1]
    %c:x.ymm0 = x.VPADDDYrr %a:x.vr256, %a:x.vr256
    x.JMP_1
    > ^next %s, %b, %c
  ^next(%ns:state, %d:x.r16, %e:x.ymm0):
    x.RET64
    > ^exit %ns, %e
  ^exit(%xs:state, %xr:x.ymm0):
}
"#;
    let module = llparse::mir_parse::parse_file(MOVES).unwrap();
    let messages = |list: &[_]| -> Vec<String> {
        let mut features = Features::default();
        for &feature in list {
            features.insert(feature);
        }
        let unavailable = missing_register_units(&features);
        let errors = module.verify_with(&[], |_| unavailable);
        errors.iter().map(|e| e.message.clone()).collect()
    };
    assert_eq!(messages(&[FeatureAVX, FeatureEGPR]), Vec::<String>::new());
    let lacks = |name: &str| format!("The target does not have register {name}");
    // The result and the block argument.
    assert_eq!(
        messages(&[FeatureAVX, FeatureAVX512]),
        vec![lacks("R16"); 2]
    );
    // Three arguments and the result; the exit block's argument is one of them.
    let found = messages(&[FeatureEGPR]);
    assert_eq!(found.iter().filter(|m| **m == lacks("YMM0")).count(), 3);
    assert_eq!(found.iter().filter(|m| **m == lacks("YMM1")).count(), 1);
}

/// An instruction has every result its opcode declares but those the opcode marks omissible: a
/// division without its EFLAGS result would let a flags value live across it (Python's
/// `test/mir/verify.machine_values.t`).
#[test]
fn instructions_keep_every_result_their_opcode_declares() {
    const DIVIDE: &str = r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
x = import x86
func @divide {
  ^entry(%s:state, %a:x.rdi, %b:x.rsi, %z:x.rdx):
    %t:state, %q:x.rax<sub_32bit>, %r:x.rdx<sub_32bit>, %f:x.eflags = x.DIV32r %s:state, %a:x.rax<sub_32bit>, %z:x.rdx<sub_32bit>, %b:x.gr64<sub_32bit>
    x.RET64
    > ^exit %t, %q
  ^exit(%xs:state, %xr:x.rax):
}
"#;
    assert_eq!(verify_messages(DIVIDE), Vec::<String>::new());
    let found = verify_messages(&DIVIDE.replace(", %f:x.eflags = x.DIV32r", " = x.DIV32r"));
    assert!(
        found
            .iter()
            .any(|m| m.contains("DIV32r") && m.contains("missing result 3 (EFLAGS)")),
        "{found:?}"
    );
}

/// What a legalized carrier holds above its source bits: a value's type declares it
/// (`[zeroext=32]`), a constant's value implies it. What reads the carrier above the source bits
/// needs it: a comparison wider than an operand, a store wider than its value, and a block
/// argument that declares one (Python's `test/mir/verify.extensions.t`).
#[test]
fn readers_above_the_source_bits_need_an_extension() {
    const EXTEND: &str = r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
data {
declare i1 @h(i8, i8, ptr)
}
g = import generic
x = import x86
func @h {
  ^entry(%0:state, %a:i32<i8>[x.rdi], %b:i32<i8>[x.rsi], %p:i64<ptr>[x.rdx]):
    %s:i32<i8> = g.add [bits=32] %a, %b
    %m:i32 = g.iconst [255]
    %z:i32<i8>[zeroext=32] = g.and [bits=32] %s, %m
    %c:i32<i8> = g.iconst [7]
    %q:i32<i1> = g.icmp [bits=32, pred=$g.ult] %z, %c
    %1:state = g.store [memory_bits=32] %z, %p, %0
    g.br %q
    > ^yes %1, %z
    > ^no %1, %z
  ^yes(%2:state, %y:i32<i8>[zeroext=32]):
    g.return
    > ^exit %2, %q
  ^no(%3:state, %n:i32<i8>):
    g.return
    > ^exit %3, %q
  ^exit(%4:state, %5:i32<i1>[x.rax]):
}
"#;
    assert_eq!(verify_messages(EXTEND), Vec::<String>::new());
    // The extension prints as it reads.
    let module = llparse::mir_parse::parse_file(EXTEND).unwrap();
    assert!(
        llparse::mir_print::print_file(&module)
            .into_utf8()
            .unwrap()
            .contains("%z:i32<i8>[zeroext=32] = g.and")
    );
    for (old, new, expected) in [
        // The sum of two i8 in a 32-bit carrier is unspecified above 8 bits; a signed comparison
        // needs a sign extension, which the mask is not.
        (
            "pred=$g.ult] %z, %c",
            "pred=$g.ult] %s, %c",
            "A 32-bit comparison reads its operands above their source bits, where they are not \
             zero- or sign-extended alike",
        ),
        (
            "pred=$g.ult] %z, %c",
            "pred=$g.slt] %z, %c",
            "A 32-bit comparison reads its operands above their source bits, where they are not \
             all sign-extended",
        ),
        (
            "g.store [memory_bits=32] %z, %p",
            "g.store [memory_bits=32] %s, %p",
            "A 32-bit store writes its value's carrier above its source bits, which hold no zero \
             extension of it",
        ),
        (
            "> ^yes %1, %z",
            "> ^yes %1, %s",
            "Block argument zero-extended to 32 bits is passed a value without that extension",
        ),
    ] {
        assert_eq!(EXTEND.matches(old).count(), 1, "{old}");
        let found = verify_messages(&EXTEND.replace(old, new));
        assert!(
            found.iter().any(|m| m.contains(expected)),
            "{new}: {found:?}"
        );
    }
}

/// The result may have a widened MIR constraint before the encoding is chosen; the final
/// instruction must be able to name its assigned register (cg.final_register_encoding.t).
#[test]
fn final_opcodes_name_their_registers() {
    let path = "python/test/x86/vector/final_register_encoding.mi";
    let module = llparse::mir_parse::parse_file(std::fs::read(path).unwrap()).unwrap();
    let messages = |final_register_classes: bool| -> Vec<String> {
        module.functions[0]
            .verify_with(
                &module.contexts[0],
                module.data.as_ref(),
                &[],
                &llparse::x86::registers::RegisterUnits::EMPTY,
                final_register_classes,
            )
            .into_iter()
            .map(|error| error.message)
            .collect()
    };
    assert_eq!(messages(false), Vec::<String>::new());
    assert_eq!(
        messages(true),
        ["result 1 (dst) uses $YMM17, which is not in the final opcode class vr256"]
    );
}

#[test]
fn unreachable_blocks_are_rejected() {
    let module = parse(
        "func @f {
  ^entry(%s:state):
    g.return
    > ^exit %s
  ^dead(%t:state):
    g.br
    > ^dead %t
  ^exit(%u:state):
}
",
    );
    let f = &module.functions[0];
    let c = &module.contexts[0];
    for errors in [f.verify_light(c), f.verify(c)] {
        assert_eq!(errors.len(), 1, "{errors:?}");
        assert_eq!(errors[0].context, "Block ^dead");
        assert_eq!(
            errors[0].message,
            "Not reachable from the entry (mir/unreachable.py)"
        );
    }
}

#[test]
fn builtin_names_belong_to_llvm_or_the_target() {
    let body = |attrs: &str| format!("func @f {{\n  ^entry:\n    g.builtin_call [{attrs}]\n}}\n");
    for attrs in ["", "callee_name=\"ordinary\""] {
        let error = llparse::mir_parse::parse_file(format!("{HEADER}{}", body(attrs))).unwrap_err();
        assert!(
            error
                .message
                .contains("LLVM intrinsic or target builtin callee_name"),
            "{error}"
        );
    }
    for name in ["llvm.sideeffect", "x86.example"] {
        parse(&body(&format!(
            "callee_name=\"{name}\", function_type=llvm<\"void ()\">"
        )));
    }
}

#[test]
fn reparse_keeps_siblings_and_module_footer() {
    use llparse::driver::{Options, compile_llvm, run_mir};
    let source = include_str!("../fixtures/reparse_module.ll");
    let mut capture = Options::default();
    capture.selection.stop_after = Some("llvm2mir".into());
    let mir = compile_llvm(source, &capture).unwrap();
    for from_mir in [false, true] {
        let mut options = Options::default();
        options.selection.sections.functions = true;
        if from_mir {
            options.selection.start_after = Some("llvm2mir".into());
        }
        let compile = |options: &Options| {
            if from_mir {
                run_mir(&mir, options).unwrap()
            } else {
                compile_llvm(source, options).unwrap()
            }
            .into_utf8()
            .unwrap()
        };
        let assembly = compile(&options);
        assert!(assembly.find("\nfirst:").unwrap() < assembly.find("\nsecond:").unwrap());
        assert_eq!(assembly.matches("\nnumber:").count(), 1);
        assert!(assembly.contains("alias"));
        options.selection.reparse_after = Some(vec!["all".into()]);
        assert_eq!(compile(&options), assembly);
    }
}

#[test]
fn tls_alias_uses_its_own_linkage_for_direct_and_intrinsic_references() {
    let source = include_str!("../fixtures/tls_alias.ll");
    let assembly = llparse::driver::compile_llvm(source, &Default::default())
        .unwrap()
        .into_utf8()
        .unwrap();
    assert!(assembly.contains("external_name@GOTTPOFF"), "{assembly}");
    assert!(assembly.contains("local_name@TPOFF"), "{assembly}");
    assert!(assembly.contains("%fs:"), "{assembly}");
}

const TLS_ALIAS_MIR: &str = r#"
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"
data {
@counter = thread_local global i32 3
@other = thread_local alias i32, ptr @counter
declare ptr @address()
}
g = import generic
func @address {
  ^entry(%0:state):
    %address:llvm<ptr> = g.thread_local [@other]
    g.return
    > ^exit %0, %address
  ^exit(%1:state, %2:llvm<ptr>):
}
"#;

#[test]
fn thread_local_checks_the_alias_itself_in_mir_data() {
    let source = TLS_ALIAS_MIR;
    llparse::mir_parse::parse_file(source).unwrap();
    let ordinary = source.replace("thread_local alias", "alias");
    let err = llparse::mir_parse::parse_file(ordinary).err().unwrap();
    assert_eq!(err.message, "@other is not thread-local");
}

#[test]
fn thread_local_rejects_an_ordinary_local_definition_in_mir_data() {
    let source = TLS_ALIAS_MIR.replace(
        "@other = thread_local alias i32, ptr @counter",
        "@other = dso_local global i32 3",
    );
    let err = llparse::mir_parse::parse_file(source).err().unwrap();
    assert_eq!(err.line, 13);
    assert_eq!(err.message, "@other is not thread-local");
}
