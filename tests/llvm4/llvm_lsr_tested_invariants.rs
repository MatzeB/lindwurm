use llparse::llvm_analysis::recurrence::LoopRecurrences;
use llparse::llvm_ir::{BlockId, FunctionId, InstructionId, Module, ValueId};
use llparse::llvm_transform::{
    self,
    lsr_expand::{ExpansionInputs, ExpansionOptions, ExpressionExpander},
};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/lsr_tested_invariants.ll");

fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn block(m: &Module, f: FunctionId, name: &str) -> BlockId {
    *m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| m.name_str(m.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
fn instruction(m: &Module, f: FunctionId, name: &str) -> InstructionId {
    m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| m.block(b).unwrap().instructions())
        .copied()
        .find(|&i| {
            m.instruction(i)
                .unwrap()
                .result
                .is_some_and(|v| m.name_str(v).unwrap() == Some(name))
        })
        .unwrap()
}
fn value(m: &Module, f: FunctionId, name: &str) -> ValueId {
    m.instruction(instruction(m, f, name))
        .unwrap()
        .result
        .unwrap()
}
fn terminator(m: &Module, b: BlockId) -> InstructionId {
    *m.block(b).unwrap().instructions().last().unwrap()
}
fn expand(
    m: &mut Module,
    f: FunctionId,
    source: ValueId,
    before: InstructionId,
    options: &ExpansionOptions,
) -> (ValueId, usize) {
    let h = block(m, f, "loop");
    let layout = llvm_transform::x86_default_data_layout();
    let mut analysis = LoopRecurrences::new(m, f, layout).unwrap();
    let expression = analysis.describe(h, source).unwrap().unwrap();
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    let mut expander = ExpressionExpander::new(m, f, layout, &inputs).unwrap();
    let result = expander.expand(&expression, h, before, options).unwrap();
    assert_eq!(
        expander.expand(&expression, h, before, options).unwrap(),
        result
    );
    let inserted = expander.inserted().len();
    drop(expander);
    m.verify().unwrap();
    (result, inserted)
}
fn stable(m: &Module) -> String {
    m.verify().unwrap();
    let text = llvm_print::print_module(m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn llvm_check(text: &str, execute: bool) {
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let path = std::env::temp_dir().join(format!(
        "llparse-tested-invariants-{}-{}.ll",
        std::process::id(),
        NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
    ));
    std::fs::write(&path, text).unwrap();
    let result = std::process::Command::new(&opt)
        .args(["-passes=verify", "-disable-output"])
        .arg(&path)
        .output()
        .unwrap();
    assert!(
        result.status.success(),
        "{}",
        String::from_utf8_lossy(&result.stderr)
    );
    if execute {
        let result = std::process::Command::new(std::path::Path::new(&opt).with_file_name("lli"))
            .arg(&path)
            .output()
            .unwrap();
        assert!(
            result.status.success(),
            "exit {:?}: {}",
            result.status.code(),
            String::from_utf8_lossy(&result.stderr)
        );
    }
    std::fs::remove_file(path).unwrap();
}

#[test]
fn tested_flagged_values_are_reused_only_after_the_consuming_branch() {
    for (name, anchor, expected) in [
        ("guarded", "preheader", true),
        ("guarded", "guard", false),
        ("guarded", "bypass", false),
        ("same_block", "entry", false),
        // The invariant goes in front of the loop, into `entry` before its branch (Python's
        // `_insertion_point` takes the one outside predecessor also where it can skip the
        // loop), so the branch has not consumed the flagged value there.
        ("same_block", "loop", false),
        ("frozen_guard", "preheader", false),
        ("unconsumed", "preheader", false),
        ("bypass_guard", "preheader", false),
    ] {
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        let f = function(&m, name);
        let twice = value(&m, f, "twice");
        let before = terminator(&m, block(&m, f, anchor));
        let (replacement, inserted) =
            expand(&mut m, f, twice, before, &ExpansionOptions::default());
        assert_eq!(replacement == twice, expected, "{name}/{anchor}");
        assert_eq!(inserted == 0, expected, "{name}/{anchor}");
        llvm_check(&stable(&m), false);
    }
}

#[test]
fn recurrence_free_reuse_is_independent_of_increment_options() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "guarded");
    let twice = value(&m, f, "twice");
    let before = terminator(&m, block(&m, f, "loop"));
    let mut options = ExpansionOptions::default();
    options.post_increment.insert(block(&m, f, "loop"));
    let (replacement, inserted) = expand(&mut m, f, twice, before, &options);
    assert_eq!(replacement, twice);
    assert_eq!(inserted, 0);
}

#[test]
fn algebra_only_inputs_do_not_claim_a_tested_value_proof() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "guarded");
    let h = block(&m, f, "loop");
    let twice = value(&m, f, "twice");
    let before = terminator(&m, block(&m, f, "preheader"));
    let layout = llvm_transform::x86_default_data_layout();
    let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
    let expression = analysis.describe(h, twice).unwrap().unwrap();
    let inputs = ExpansionInputs::from_data(analysis.into_data());
    let mut expander = ExpressionExpander::new(&mut m, f, layout, &inputs).unwrap();
    let replacement = expander
        .expand(&expression, h, before, &ExpansionOptions::default())
        .unwrap();
    assert_ne!(replacement, twice);
    assert!(!expander.inserted().is_empty());
    drop(expander);
    llvm_check(&stable(&m), false);
}

#[test]
fn an_enclosing_recurrence_cannot_bypass_the_requested_increment_phase() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "nested");
    let twice = value(&m, f, "twice");
    let before = instruction(&m, f, "answer");
    let mut options = ExpansionOptions::default();
    options.post_increment.insert(block(&m, f, "outer"));
    let (replacement, inserted) = expand(&mut m, f, twice, before, &options);
    assert_ne!(replacement, twice);
    assert!(inserted > 0);
    llvm_check(&stable(&m), false);
}

#[test]
fn transformed_functions_execute_like_the_originals_on_defined_paths() {
    for pipeline in [false, true] {
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        let names = [
            "guarded",
            "same_block",
            "frozen_guard",
            "unconsumed",
            "bypass_guard",
        ];
        for name in names {
            let f = function(&m, name);
            if pipeline {
                llvm_transform::x86_strength_reduce(&mut m, f).unwrap();
            } else {
                let twice = value(&m, f, "twice");
                let answer = instruction(&m, f, "answer");
                let slot = m.instruction(answer).unwrap().operands()[0];
                let (replacement, _) =
                    expand(&mut m, f, twice, answer, &ExpansionOptions::default());
                m.set_operands_and_verify(&[(slot, replacement)]).unwrap();
            }
        }
        let mut text = stable(&m);
        text.push_str(&SOURCE.replace("@", "@original_"));
        text.push_str("\ndefine i32 @main() {\nentry:\n");
        let mut count = 0;
        for name in names {
            for enter in [false, true] {
                for n in -128..128 {
                    if !(-64..64).contains(&n)
                        && (matches!(name, "same_block" | "frozen_guard")
                            || (matches!(name, "guarded" | "bypass_guard") && enter))
                    {
                        continue;
                    }
                    text.push_str(&format!(" %old{count} = call i8 @original_{name}(i8 {n}, i1 {enter})\n %new{count} = call i8 @{name}(i8 {n}, i1 {enter})\n %ok{count} = icmp eq i8 %old{count}, %new{count}\n %all{count} = and i1 {}, %ok{count}\n", if count==0 {"true".into()} else {format!("%all{}",count-1)}));
                    count += 1;
                }
            }
        }
        assert_eq!(count, 1792);
        text.push_str(&format!(
            " %status = select i1 %all{}, i32 0, i32 1\n ret i32 %status\n}}\n",
            count - 1
        ));
        llvm_check(&text, true);
    }
}

#[test]
fn the_primary_pipeline_preserves_the_previously_tested_remainder() {
    let source = include_str!("../fixtures/lsr_tested_remainder.ll");
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "f");
    let count = value(&m, f, "count");
    llvm_transform::x86_strength_reduce(&mut m, f).unwrap();
    // The original branch already uses count. Require it to feed a newly
    // materialized counter's start, directly or through initial arithmetic.
    let reused_for_initial_value = m.function(f).unwrap().blocks().iter().any(|&b| {
        m.block(b).unwrap().instructions().iter().any(|&i| {
            m.instruction(i)
                .unwrap()
                .phi_incomings()
                .is_some_and(|incoming| {
                    incoming.into_iter().any(|edge| {
                        let source = m.operand(edge.value).unwrap().value.unwrap();
                        // A countdown starts at the tested count itself.
                        if source == count {
                            return true;
                        }
                        let llparse::llvm_ir::ValueKind::Instruction(source) =
                            m.value(source).unwrap().kind
                        else {
                            return false;
                        };
                        let source = m.instruction(source).unwrap();
                        source.opcode == llparse::llvm_ir::Opcode::Sub
                            && source
                                .operands()
                                .iter()
                                .any(|&slot| m.operand(slot).unwrap().value == Some(count))
                    })
                })
        })
    });
    assert!(reused_for_initial_value);
    llvm_check(&stable(&m), true);
}

#[test]
#[ignore = "Pins reuse of a guarded value built from an enclosing recurrence; Python excludes every node with a recurrence"]
fn guarded_enclosing_reads_keep_phase_and_guard_context_in_the_cache() {
    let nested = &SOURCE[SOURCE.find("define i8 @nested(").unwrap()..];
    let source = format!(
        "declare void @observe(i8)\n{}",
        nested.replace(
            "  %answer = add i8 %twice, %i\n",
            "  %answer = add i8 %twice, %i\n  call void @observe(i8 %answer)\n"
        )
    );
    for post_read in [false, true] {
        for unguarded_first in [false, true] {
            let mut m = llvm_parse::parse_module(&source).unwrap();
            let f = function(&m, "nested");
            let inner = block(&m, f, "loop");
            let outer = block(&m, f, "outer");
            let twice = value(&m, f, "twice");
            let answer = instruction(&m, f, "answer");
            let slot = m.instruction(answer).unwrap().operands()[0];
            let before_guard = terminator(&m, outer);
            let layout = llvm_transform::x86_default_data_layout();
            let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
            let expression = analysis.describe(inner, twice).unwrap().unwrap();
            let inputs = ExpansionInputs::capture(analysis).unwrap();
            let mut e = ExpressionExpander::new(&mut m, f, layout, &inputs).unwrap();
            let plain = ExpansionOptions::default();
            let mut post = plain.clone();
            post.post_increment.insert(outer);
            if unguarded_first {
                assert_ne!(
                    e.expand(&expression, inner, before_guard, &plain).unwrap(),
                    twice
                );
            }
            let current = e.expand(&expression, inner, answer, &plain).unwrap();
            assert_eq!(current, twice);
            let incremented = e.expand(&expression, inner, answer, &post).unwrap();
            assert_ne!(incremented, twice);
            assert_eq!(e.expand(&expression, inner, answer, &plain).unwrap(), twice);
            assert_eq!(
                e.expand(&expression, inner, answer, &post).unwrap(),
                incremented
            );
            assert_ne!(
                e.expand(&expression, inner, before_guard, &plain).unwrap(),
                twice
            );
            drop(e);
            m.set_operands_and_verify(&[(slot, if post_read { incremented } else { current })])
                .unwrap();
            let mut text = stable(&m).replace("declare void @observe(i8)\n", "");
            text.push_str("@trace=global i64 0\n@calls=global i32 0\ndefine void @observe(i8 %x){\n %wide=zext i8 %x to i64\n %old=load i64,ptr @trace\n %scale=mul i64 %old,131\n %next=add i64 %scale,%wide\n store i64 %next,ptr @trace\n %count=load i32,ptr @calls\n %more=add i32 %count,1\n store i32 %more,ptr @calls\n ret void\n}\n");
            let mut expected = 0u64;
            for n in 0..3 {
                for i in 0..2 {
                    expected = expected
                        .wrapping_mul(131)
                        .wrapping_add(n + i + u64::from(post_read));
                }
            }
            text.push_str(&format!("define i32 @main(){{\n %result=call i8 @nested(i8 0,i1 true)\n %trace=load i64,ptr @trace\n %count=load i32,ptr @calls\n %retok=icmp eq i8 %result,3\n %traceok=icmp eq i64 %trace,{expected}\n %countok=icmp eq i32 %count,6\n %a=and i1 %retok,%traceok\n %ok=and i1 %a,%countok\n %status=select i1 %ok,i32 0,i32 1\n ret i32 %status\n}}\n"));
            llvm_check(&text, true);
        }
    }
}
