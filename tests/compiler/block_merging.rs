//! Block merging asks its caller what has to agree at the top of two blocks: blocks with
//! different entry states, or without one, stay apart (Python's `test_block_merging.py`).
use llparse::hash::HashMap;
use llparse::ir::BlockId;
use llparse::mir::{Context, MIFunction};
use llparse::x86::block_merging::merge_identical_blocks;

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
    assert_eq!(merge_identical_blocks(&mut cx, &function, equal), 2);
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
    assert_eq!(merge_identical_blocks(&mut cx, &function, distinct), 0);
    assert_eq!(function.blocks(&cx), blocks);
}

#[test]
fn unlisted_blocks_stay() {
    let (mut cx, function) = returns();
    let none = |_: &Context, _: &MIFunction| -> HashMap<BlockId, i32> { HashMap::default() };
    assert_eq!(merge_identical_blocks(&mut cx, &function, none), 0);
}
