//! Which lifetime regions share storage (`x86/stack_coloring.rs`, Python's
//! `regalloc/stack_lifetimes.py`): the cases that Python's `test/x86/frame_layout` covers only as
//! part of larger functions, or not at all.
use std::collections::BTreeSet;

use llparse::hash::HashMap;
use llparse::ir::OperationId;
use llparse::regalloc::stack_coloring::{LifetimeEvent, color_lifetime_regions};
use llparse::x86::extension_analysis::opcode_of;
use llparse::x86::instructions::{LIFETIME_END, LIFETIME_START, MOV64mr};

/// The objects that share storage, a set for each color, of the function with `blocks` and
/// objects `o0`, `o1`, ... of descending size. In the blocks, `+3` starts `o3`, `-3` ends it, `*3`
/// stores to it and `? a b` branches to `^a` or `^b`.
fn colors(objects: usize, blocks: &[(&str, &str)]) -> Vec<BTreeSet<usize>> {
    let mut text = String::from(
        "target triple = \"x86_64-unknown-linux-gnu\"\n\
         target datalayout = \"e-m:e-i64:64-n8:16:32:64-S128\"\n\
         g = import generic\nx = import x86\n\
         func @f scheduled {\n",
    );
    for (index, (name, body)) in blocks.iter().enumerate() {
        match index {
            0 => text += &format!("  ^{name}(%s:state, %v:x.rdi):\n"),
            _ => text += &format!("  ^{name}:\n"),
        }
        let mut words = body.split_whitespace();
        while let Some(word) = words.next() {
            let (kind, slot) = word.split_at(1);
            text += &match kind {
                "+" => format!("    %:state = x.LIFETIME_START [o{slot}] %s:state, %s:state\n"),
                "-" => format!("    %:state = x.LIFETIME_END [o{slot}] %s:state, %s:state\n"),
                "*" => format!("    %:state = x.MOV64mr [o{slot}] %s:state, %v:x.gr64\n"),
                "?" => {
                    let (a, b) = (words.next().unwrap(), words.next().unwrap());
                    format!(
                        "    %:x.eflags = x.TEST64rr %v:x.gr64, %v:x.gr64\n    \
                         x.JCC_1 [$x.equal] %:x.eflags\n    > ^{a}\n    > ^{b}\n"
                    )
                }
                ">" => format!("    x.JMP_1\n    > ^{}\n", words.next().unwrap()),
                _ => panic!("{word}"),
            };
        }
        if !body.contains(['?', '>']) {
            text += "    x.TRAP\n";
        }
    }
    text += "  frame {\n";
    for object in 0..objects {
        let size = 8 * (objects - object);
        text += &format!("    o{object}: size={size}, align=8, lifetime_scoped=true\n");
    }
    text += "  }\n}\n";
    // Number the results, which the cases do not name.
    let mut numbered = String::new();
    let mut last = 0;
    for (index, part) in text.split("%:").enumerate() {
        if index > 0 {
            // The branch reads what the TEST before it wrote.
            if !numbered.ends_with("[$x.equal] ") {
                last += 1;
            }
            numbered += &format!("%r{last}:");
        }
        numbered += part;
    }
    let module = llparse::mir_parse::parse_file(&numbered)
        .unwrap_or_else(|error| panic!("{error:?} in\n{numbered}"));
    let (cx, function) = (&module.contexts[0], &module.functions[0]);
    // The operations with events are in the order of their words.
    let operations = function
        .blocks(cx)
        .iter()
        .flat_map(|&block| cx.block(block).operations())
        .copied()
        .filter(|&operation| {
            [LIFETIME_START, LIFETIME_END, MOV64mr]
                .iter()
                .any(|&event| opcode_of(cx, operation) == Some(event))
        });
    let words = blocks
        .iter()
        .flat_map(|(_, body)| body.split_whitespace())
        .filter_map(|word| {
            let event = match word.as_bytes()[0] {
                b'+' => LifetimeEvent::Start,
                b'-' => LifetimeEvent::End,
                b'*' => LifetimeEvent::Access,
                _ => return None,
            };
            Some((word[1..].parse().unwrap(), event))
        });
    let mut slots: Vec<usize> = Vec::new();
    let mut events: HashMap<usize, HashMap<OperationId, LifetimeEvent>> = HashMap::default();
    for (operation, (slot, event)) in operations.zip(words) {
        if !slots.contains(&slot) {
            slots.push(slot);
        }
        events.entry(slot).or_default().insert(operation, event);
    }
    color_lifetime_regions(cx, function, &slots, &events)
        .unwrap()
        .colors
        .iter()
        .map(|color| color.objects.iter().copied().collect())
        .collect()
}

fn sets<const N: usize>(sets: [&[usize]; N]) -> Vec<BTreeSet<usize>> {
    sets.iter()
        .map(|set| set.iter().copied().collect())
        .collect()
}

#[test]
fn regions_that_meet_share() {
    // Either object may be live in ^resume, but no execution has both.
    let blocks = [
        ("entry", "+0 ? pad0 next"),
        ("next", "-0 +1 ? pad1 done"),
        ("done", "-1"),
        ("pad0", "> resume"),
        ("pad1", "> resume"),
        ("resume", ""),
    ];
    assert_eq!(colors(2, &blocks), sets([&[0, 1]]));
}

#[test]
fn a_start_in_a_live_region_conflicts_in_either_direction() {
    // The larger object is placed first; the start that conflicts is the first one's or the
    // second one's.
    assert_eq!(colors(2, &[("entry", "+0 +1 -0 -1")]), sets([&[0], &[1]]));
    assert_eq!(colors(2, &[("entry", "+1 +0 -1 -0")]), sets([&[0], &[1]]));
}

#[test]
fn an_access_outside_its_region_starts_the_object() {
    assert_eq!(
        colors(2, &[("entry", "+0 -0 +1 *0 -1")]),
        sets([&[0], &[1]])
    );
    assert_eq!(colors(2, &[("entry", "+0 -0 +1 -1 *0")]), sets([&[0, 1]]));
    // Before the START: live from there on.
    assert_eq!(
        colors(2, &[("entry", "*0 +1 -1 +0 -0")]),
        sets([&[0], &[1]])
    );
}

#[test]
fn contradictory_markers_share_nothing_and_leave_the_others_alone() {
    // ^loop starts o1 again while it is open, and o3 ends where it may be dead. Neither conflicts
    // with o0 and o2, nor gets a color.
    let blocks = [
        ("entry", "+0 -0 ? loop skip"),
        ("loop", "+1 ? loop skip"),
        ("skip", "-3 +3 -3 +2 -2"),
    ];
    assert_eq!(colors(4, &blocks), sets([&[0, 2]]));
    // Without a START, nothing shows where accesses begin.
    assert_eq!(colors(2, &[("entry", "*0 +1 -1")]), sets([&[1]]));
}

#[test]
fn unreachable_code_has_no_conflicts() {
    let blocks = [("entry", "+0 -0 +1 -1"), ("dead", "+0 +1 -0 -1")];
    assert_eq!(colors(2, &blocks), sets([&[0, 1]]));
}

#[test]
fn more_objects_than_a_word_of_the_sets_holds() {
    // Objects 0 to 69 one after the other, each left open on a path that does not return; 70 and
    // 71 live across all of them.
    let names: Vec<String> = (0..70).map(|i| format!("b{i}")).collect();
    let bodies: Vec<String> = (0..70)
        .map(|i| match i {
            0 => "+70 +71 +0 ? leave b1".to_string(),
            69 => "-68 +69 ? leave end".to_string(),
            _ => format!("-{} +{i} ? leave b{}", i - 1, i + 1),
        })
        .collect();
    let mut blocks: Vec<(&str, &str)> = names
        .iter()
        .zip(&bodies)
        .map(|(name, body)| (name.as_str(), body.as_str()))
        .collect();
    blocks.extend([("end", "-69 -70 -71"), ("leave", "")]);
    let sequence: Vec<usize> = (0..70).collect();
    assert_eq!(colors(72, &blocks), sets([&sequence, &[70], &[71]]));
}

#[test]
fn an_unwritten_save_disappears_while_the_other_slot_is_still_pushed() {
    let output = std::process::Command::new(env!("CARGO_BIN_EXE_cg_test"))
        .args(["--check", "tests/fixtures/unwritten_saves_asm.mi"])
        .output()
        .unwrap();
    assert!(output.status.success(), "{output:?}");
}

#[test]
fn keep_saves_across_exceptional_control_flow_clobbers_and_byte_writes() {
    let assembly = llparse::driver::compile_llvm(
        include_str!("../fixtures/callee_saves.ll"),
        &Default::default(),
    )
    .unwrap()
    .into_utf8()
    .unwrap();
    let body = |name: &str| {
        assembly
            .split_once(&format!("\n{name}:"))
            .unwrap()
            .1
            .split_once(".cfi_endproc")
            .unwrap()
            .0
    };
    for name in ["landing", "twice", "clobber", "low", "high"] {
        let code = body(name);
        assert!(
            code.contains("pushq\t%rbx") && code.contains("popq\t%rbx"),
            "{name} {code}"
        );
    }
    assert!(body("low").contains("%bl"));
    assert!(body("high").contains("%bh"));
    let fp = body("fp");
    assert!(
        fp.contains("pushq\t%rbp") && fp.contains("movq\t%rsp, %rbp") && fp.contains("popq\t%rbp"),
        "{fp}"
    );
}
