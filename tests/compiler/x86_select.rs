//! x86 instruction selection, compared with Python's output (`cg_test.py
//! --stop-after=x86.isel.x86_select_instructions`) for the inputs of each work item of
//! doc/x86_isel_goal.md.
use llparse::driver::{self, Options, Selection};

fn select(path: &str) -> String {
    let text = std::fs::read_to_string(format!(
        "{}/tests/fixtures/{path}",
        env!("CARGO_MANIFEST_DIR")
    ))
    .unwrap();
    let mut selection = Selection::default();
    selection.stop_after = Some("x86.isel.x86_select_instructions".to_string());
    driver::compile(
        path,
        &text,
        &Options {
            selection,
            ..Options::default()
        },
    )
    .unwrap()
}

fn golden(input: &str, expected: &str) {
    let want = std::fs::read_to_string(format!(
        "{}/tests/fixtures/{expected}",
        env!("CARGO_MANIFEST_DIR")
    ))
    .unwrap();
    assert_eq!(select(input), want);
}

#[test]
fn constants_arguments_undef_and_void_returns() {
    golden(
        "x86_select_scalar_returns.ll",
        "x86_select_scalar_returns.mi",
    );
}

#[test]
fn loads_stores_globals_allocas_and_pointer_sums() {
    golden("x86_select_memory.ll", "x86_select_memory.mi");
}

#[test]
fn ptrtoaddr_is_selected_like_ptrtoint() {
    golden("x86_select_ptrtoaddr.ll", "x86_select_ptrtoaddr.mi");
}

#[test]
fn a_returned_parameter_does_not_change_the_calling_convention() {
    golden("x86_select_returned.ll", "x86_select_returned.mi");
}

#[test]
fn constant_gep_with_inrange_is_selected_like_one_without() {
    golden("x86_select_inrange_gep.ll", "x86_select_inrange_gep.mi");
}

#[test]
fn vector_float_lanes_may_be_bit_words_or_values() {
    golden(
        "x86_select_vector_float_lanes.ll",
        "x86_select_vector_float_lanes.mi",
    );
}

#[test]
fn llvm_load_relative_is_expanded_to_a_stateful_load_and_pointer_adds() {
    golden("x86_select_load_relative.ll", "x86_select_load_relative.mi");
}

#[test]
fn floating_lanes_of_split_vector_constants_are_floating_constants() {
    golden(
        "x86_select_float_splat_lanes.ll",
        "x86_select_float_splat_lanes.mi",
    );
}

#[test]
fn constant_ptrtoaddr_expands_like_ptrtoint() {
    golden(
        "x86_select_ptrtoaddr_constant.ll",
        "x86_select_ptrtoaddr_constant.mi",
    );
}

#[test]
fn vector_members_of_a_returned_struct_are_extracted_like_scalar_ones() {
    golden(
        "x86_select_vector_struct_return.ll",
        "x86_select_vector_struct_return.mi",
    );
}

#[test]
fn byval_arguments_of_an_indirect_call_come_from_the_call_site() {
    golden(
        "x86_select_byval_indirect.ll",
        "x86_select_byval_indirect.mi",
    );
}

#[test]
fn pointer_vector_lanes_that_are_constant_expressions_are_taken_apart_whole() {
    golden(
        "x86_select_pointer_vector_lanes.ll",
        "x86_select_pointer_vector_lanes.mi",
    );
}
