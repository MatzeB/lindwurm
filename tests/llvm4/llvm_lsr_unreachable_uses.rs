use llparse::llvm_analysis::lsr_policy::X86StrengthReductionPolicy;
use llparse::llvm_analysis::lsr_selection::SelectionOptions;
use llparse::{
    llvm_ir::{Constant, FunctionId, Module, Opcode},
    llvm_parse, llvm_passes, llvm_print,
};
const SOURCE: &str = include_str!("../fixtures/lsr_unreachable_uses.ll");
fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn header(m: &Module, f: FunctionId) -> llparse::llvm_ir::BlockId {
    *m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| m.name(m.block(b).unwrap().value).unwrap() == Some("loop"))
        .unwrap()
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
        "llparse-unreachable-{}-{}.ll",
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
fn unreachable_slots_are_poisoned_without_changing_live_phi_inputs_or_native_identities() {
    for (name, expected) in [("f", 2), ("pointer_cycle", 4)] {
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        let f = function(&m, name);
        let loop_ = header(&m, f);
        let before: Vec<_> = m
            .function(f)
            .unwrap()
            .blocks()
            .iter()
            .flat_map(|&b| m.block(b).unwrap().instructions())
            .map(|&id| {
                (
                    id,
                    m.instruction(id).unwrap().result,
                    m.instruction(id)
                        .unwrap()
                        .operands()
                        .iter()
                        .map(|&s| (s, m.operand(s).unwrap().value.unwrap()))
                        .collect::<Vec<_>>(),
                )
            })
            .collect();
        let dominance = m.dominance_info(f).unwrap();
        let tree = dominance.dominator_tree().unwrap();
        let reachable: std::collections::HashSet<_> = before
            .iter()
            .flat_map(|(_, _, s)| s.iter())
            .filter(|(s, _)| tree.is_reachable(m.operand_use_block(*s).unwrap()))
            .map(|(s, _)| *s)
            .collect();
        let count = llvm_passes::poison_unreachable_counter_uses(
            &mut m,
            loop_,
            llvm_passes::x86_default_data_layout(),
        )
        .unwrap();
        assert_eq!(count, expected);
        let mut changed = 0;
        for (id, result, slots) in before {
            assert_eq!(m.instruction(id).unwrap().result, result);
            assert_eq!(
                m.instruction(id).unwrap().operands(),
                slots.iter().map(|(s, _)| *s).collect::<Vec<_>>()
            );
            for (slot, old) in slots {
                let new = m.operand(slot).unwrap().value.unwrap();
                if reachable.contains(&slot) {
                    assert_eq!(new, old);
                }
                if new != old {
                    changed += 1;
                    assert_eq!(m.value(new).unwrap().constant, Some(Constant::Poison));
                    assert_eq!(m.value(new).unwrap().ty, m.value(old).unwrap().ty);
                }
            }
        }
        assert_eq!(changed, count);
        let once = stable(&m);
        assert_eq!(
            llvm_passes::poison_unreachable_counter_uses(
                &mut m,
                loop_,
                llvm_passes::x86_default_data_layout()
            )
            .unwrap(),
            0
        );
        assert_eq!(stable(&m), once);
        llvm_check(&once, false);
    }
}
#[test]
fn invalid_and_foreign_headers_leave_the_source_unchanged() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "f");
    let entry = m.function(f).unwrap().blocks()[0];
    let other = llvm_parse::parse_module(SOURCE).unwrap();
    let foreign = header(&other, function(&other, "f"));
    let before = stable(&m);
    for bad in [entry, foreign] {
        assert!(
            llvm_passes::poison_unreachable_counter_uses(
                &mut m,
                bad,
                llvm_passes::x86_default_data_layout()
            )
            .is_err()
        );
        assert_eq!(stable(&m), before);
    }
}
#[test]
fn unreachable_only_uses_report_preparation_and_are_cleaned_up_without_a_solution() {
    for pipeline in [false, true] {
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        let f = function(&m, "only_dead");
        let loop_ = header(&m, f);
        let report = if pipeline {
            let report = llvm_passes::run_lsr_pipeline(
                &mut m,
                f,
                llvm_passes::x86_default_data_layout(),
                &X86StrengthReductionPolicy::default(),
                SelectionOptions::default(),
            )
            .unwrap();
            assert!(report.changed());
            assert_eq!(
                report.loops[0].outcome,
                llvm_passes::LoopStageOutcome::Reduced
            );
            report
                .loops
                .into_iter()
                .next()
                .unwrap()
                .formula_solution
                .unwrap()
        } else {
            llvm_passes::apply_lsr_solution_in_loop(
                &mut m,
                loop_,
                llvm_passes::x86_default_data_layout(),
                &X86StrengthReductionPolicy::default(),
                SelectionOptions::default(),
            )
            .unwrap()
        };
        assert_eq!(report.outcome, llvm_passes::SolutionOutcome::NoUses);
        assert_eq!(report.poisoned_unreachable_slots, 1);
        assert!(report.removed_instructions >= 2);
        assert!(
            !m.function(f)
                .unwrap()
                .blocks()
                .iter()
                .flat_map(|&b| m.block(b).unwrap().instructions())
                .any(|&i| m.instruction(i).unwrap().opcode == Opcode::Phi)
        );
        llvm_check(&stable(&m), false);
    }
}
#[test]
fn automatic_and_pipeline_rewrites_execute_with_dead_phi_edges_and_dead_cycles() {
    for pipeline in [false, true] {
        for max_states in [0, 100_000] {
            let mut m = llvm_parse::parse_module(SOURCE).unwrap();
            for name in ["f", "pointer_cycle"] {
                let f = function(&m, name);
                let loop_ = header(&m, f);
                let report = if pipeline {
                    llvm_passes::run_lsr_pipeline(
                        &mut m,
                        f,
                        llvm_passes::x86_default_data_layout(),
                        &X86StrengthReductionPolicy::default(),
                        SelectionOptions { max_states },
                    )
                    .unwrap()
                    .loops
                    .into_iter()
                    .next()
                    .unwrap()
                    .formula_solution
                    .unwrap()
                } else {
                    llvm_passes::apply_lsr_solution_in_loop(
                        &mut m,
                        loop_,
                        llvm_passes::x86_default_data_layout(),
                        &X86StrengthReductionPolicy::default(),
                        SelectionOptions { max_states },
                    )
                    .unwrap()
                };
                assert!(report.poisoned_unreachable_slots > 0);
            }
            let mut original = SOURCE.to_string();
            for name in ["f", "pointer_cycle", "only_dead", "g", "pg"] {
                original = original.replace(&format!("@{name}("), &format!("@original_{name}("));
            }
            let mut text = stable(&m);
            text.push_str(&original);
            text.push_str(
                "\n@data=global [64 x i8] zeroinitializer\ndefine i32 @main(){\nentry:\n",
            );
            let mut count = 0;
            for c in [false, true] {
                text.push_str(&format!(" %a{count}=call i64 @f(i1 false,i1 {c})\n %b{count}=call i64 @original_f(i1 false,i1 {c})\n %ok{count}=icmp eq i64 %a{count},%b{count}\n %all{count}=and i1 {},%ok{count}\n",if count==0 {"true".into()}else{format!("%all{}",count-1)}));
                count += 1;
                for n in [1, 2, 7, 16, 31] {
                    text.push_str(&format!(" %a{count}=call ptr @pointer_cycle(ptr @data,i32 {n},i1 {c})\n %b{count}=call ptr @original_pointer_cycle(ptr @data,i32 {n},i1 {c})\n %ok{count}=icmp eq ptr %a{count},%b{count}\n %all{count}=and i1 %all{},%ok{count}\n",count-1));
                    count += 1;
                }
            }
            assert_eq!(count, 12);
            text.push_str(&format!(
                " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
                count - 1
            ));
            llvm_check(&text, true);
        }
    }
}
