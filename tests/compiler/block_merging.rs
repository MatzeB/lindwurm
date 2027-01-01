//! Block merging asks its caller what has to agree at the top of two blocks: blocks with
//! different entry states, or without one, stay apart (Python's `test_block_merging.py`).
use llparse::hash::HashMap;
use llparse::ir::BlockId;
use llparse::mir::{Context, MIFunction};
use llparse::scheduler::block_merging::{CommonTails, make_jump, merge_identical_blocks};

fn returns() -> (Context, MIFunction) {
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/python/test/x86/frame_layout/block_merging.mi"
    );
    let text = std::fs::read_to_string(path).unwrap();
    let llparse::mir::Module {
        functions,
        contexts,
        ..
    } = llparse::mir_parse::parse_file(&text).unwrap();
    let index = functions.iter().position(|f| f.name == "returns").unwrap();
    let context = contexts.into_iter().nth(index).unwrap();
    let function = functions.into_iter().nth(index).unwrap();
    (context, function)
}

#[test]
fn equal_states_merge() {
    let (mut cx, function) = returns();
    let blocks = function.blocks(&cx).len();
    let equal = |cx: &Context, f: &MIFunction| -> HashMap<BlockId, i32> {
        f.blocks(cx).iter().map(|&b| (b, 0)).collect()
    };
    assert_eq!(
        merge_identical_blocks(&mut cx, &function, equal, None, None),
        2
    );
    assert_eq!(function.blocks(&cx).len(), blocks - 2);
}

#[test]
fn different_states_stay() {
    let (mut cx, function) = returns();
    let blocks = function.blocks(&cx).to_vec();
    let distinct = |cx: &Context, f: &MIFunction| -> HashMap<BlockId, usize> {
        f.blocks(cx)
            .iter()
            .enumerate()
            .map(|(i, &b)| (b, i))
            .collect()
    };
    assert_eq!(
        merge_identical_blocks(&mut cx, &function, distinct, None, None),
        0
    );
    assert_eq!(function.blocks(&cx), blocks);
}

#[test]
fn unlisted_blocks_stay() {
    let (mut cx, function) = returns();
    let none = |_: &Context, _: &MIFunction| -> HashMap<BlockId, i32> { HashMap::default() };
    assert_eq!(
        merge_identical_blocks(&mut cx, &function, none, None, None),
        0
    );
}

// It also asks how often blocks run before it lets one jump to a tail.

fn exits() -> (Context, MIFunction) {
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/python/test/x86/frame_layout/common_tails.mi"
    );
    let text = std::fs::read_to_string(path).unwrap();
    let llparse::mir::Module {
        functions,
        contexts,
        ..
    } = llparse::mir_parse::parse_file(&text).unwrap();
    let index = functions.iter().position(|f| f.name == "exits").unwrap();
    let context = contexts.into_iter().nth(index).unwrap();
    let function = functions.into_iter().nth(index).unwrap();
    (context, function)
}

fn same_state(_: &Context, state: &i32, _: &[llparse::ir::OperationId]) -> i32 {
    *state
}

fn tails(visits: f64) -> CommonTails<i32> {
    CommonTails {
        minimum: 3,
        short_tails: 0,
        frequency: 0.5,
        visits: Box::new(move |cx, f| f.blocks(cx).iter().map(|&b| (b, visits)).collect()),
        state_after: same_state,
        make_jump,
    }
}

fn returning(cx: &Context, function: &MIFunction) -> usize {
    cx.block(function.exit(cx).unwrap()).incoming().len()
}

fn equal_states(cx: &Context, f: &MIFunction) -> HashMap<BlockId, i32> {
    f.blocks(cx).iter().map(|&b| (b, 0)).collect()
}

#[test]
fn rare_blocks_share_their_tail() {
    let (mut cx, function) = exits();
    assert_eq!(returning(&cx, &function), 3);
    assert_eq!(
        merge_identical_blocks(&mut cx, &function, equal_states, Some(&tails(0.25)), None),
        2
    );
    assert_eq!(returning(&cx, &function), 1);
}

#[test]
fn frequent_blocks_keep_their_tail() {
    let (mut cx, function) = exits();
    let blocks = function.blocks(&cx).to_vec();
    assert_eq!(
        merge_identical_blocks(&mut cx, &function, equal_states, Some(&tails(1.0)), None),
        0
    );
    assert_eq!(function.blocks(&cx), blocks);
}

#[test]
fn tails_need_equal_states() {
    let (mut cx, function) = exits();
    let distinct = |cx: &Context, f: &MIFunction| -> HashMap<BlockId, i32> {
        f.blocks(cx)
            .iter()
            .enumerate()
            .map(|(i, &b)| (b, i as i32))
            .collect()
    };
    assert_eq!(
        merge_identical_blocks(&mut cx, &function, distinct, Some(&tails(0.25)), None),
        0
    );
}

/// A terminator's result is available on its outgoing edges only.
#[test]
fn equal_products_of_an_asm_goto_output_stay_after_the_branch() {
    let source = r#"target triple = "x86_64-unknown-linux-gnu"
define i64 @scale(i64 %x) {
entry:
  %y = callbr i64 asm "testq $0,$0; js ${2:l}", "=r,0,!i,~{flags}"(i64 %x)
       to label %normal [label %negative]
normal:
  %a = mul i64 %y, 12345
  ret i64 %a
negative:
  %b = mul i64 %y, 12345
  %c = add i64 %b, 7
  ret i64 %c
}
"#;
    let assembly = llparse::driver::compile_llvm(source, &Default::default())
        .unwrap()
        .to_text();
    let (_, after) = assembly.split_once("testq").unwrap();
    assert!(after.contains("imulq"), "{assembly}");
}
