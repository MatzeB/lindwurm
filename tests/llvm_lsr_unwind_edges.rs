use llparse::llvm_analysis::{
    lsr_policy::X86StrengthReductionPolicy, lsr_selection::SelectionOptions,
};
use llparse::llvm_ir::{BlockId, IrError, Module, Opcode};
use llparse::llvm_passes::{
    apply_lsr_solution_in_loop, prepare_lsr_phi_edges, run_lsr_pipeline, x86_default_data_layout,
};
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("fixtures/lsr_unwind_edges.ll");
fn block(m: &Module, name: &str) -> BlockId {
    m.functions()
        .flat_map(|(_, f)| f.blocks().iter().copied())
        .find(|&b| m.name(m.block(b).unwrap().value).unwrap() == Some(name))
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
fn llvm_check(text: &str) {
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    let mut child = std::process::Command::new(opt)
        .args(["-passes=verify", "-disable-output", "-"])
        .stdin(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped())
        .spawn()
        .unwrap();
    use std::io::Write;
    child
        .stdin
        .take()
        .unwrap()
        .write_all(text.as_bytes())
        .unwrap();
    let out = child.wait_with_output().unwrap();
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
}
#[test]
fn shared_unwind_fixups_prepare_each_pad_once_and_keep_original_slots() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = m
        .functions()
        .find(|(_, f)| m.name(f.value).unwrap() == Some("f"))
        .unwrap()
        .0;
    let handler = block(&m, "handler");
    let original = m.block(handler).unwrap().instructions()[..3].to_vec();
    let slots: Vec<_> = original[..2]
        .iter()
        .map(|&i| m.instruction(i).unwrap().operands().to_vec())
        .collect();
    let requests = [slots[0][0], slots[1][2], slots[0][2], slots[1][0]];
    let before = format!("{m:?}");
    assert_eq!(
        prepare_lsr_phi_edges(&mut m, f, &[requests[0], slots[1][1]]),
        Err(IrError::InvalidPhi)
    );
    assert_eq!(format!("{m:?}"), before);
    let added = prepare_lsr_phi_edges(&mut m, f, &requests).unwrap();
    assert_eq!(added.len(), 2);
    for (index, &phi) in original[..2].iter().enumerate() {
        assert_eq!(m.instruction(phi).unwrap().operands(), slots[index]);
        for (pair, &edge) in slots[index].chunks(2).zip(&added) {
            assert_eq!(m.phi_incoming_edge(pair[0]).unwrap().source, edge);
        }
    }
    assert_eq!(m.instruction(original[2]).unwrap().opcode, Opcode::Phi);
    assert!(
        prepare_lsr_phi_edges(&mut m, f, &requests)
            .unwrap()
            .is_empty()
    );
    llvm_check(&stable(&m));
}

#[test]
fn automatic_selection_and_default_pipeline_rebuild_after_unwind_preparation() {
    let mut text = SOURCE.to_string();
    let mut variants = 0;
    for pipeline in [false, true] {
        for options in [
            SelectionOptions::default(),
            SelectionOptions { max_states: 0 },
        ] {
            let mut m = llvm_parse::parse_module(SOURCE).unwrap();
            let f = m
                .functions()
                .find(|(_, f)| m.name(f.value).unwrap() == Some("f"))
                .unwrap()
                .0;
            let header = block(&m, "loop");
            let report = if pipeline {
                let pipeline = run_lsr_pipeline(
                    &mut m,
                    f,
                    x86_default_data_layout(),
                    &X86StrengthReductionPolicy::default(),
                    options,
                )
                .unwrap();
                assert!(pipeline.changed());
                pipeline.loops[0].formula_solution.clone().unwrap()
            } else {
                apply_lsr_solution_in_loop(
                    &mut m,
                    header,
                    x86_default_data_layout(),
                    &X86StrengthReductionPolicy::default(),
                    options,
                )
                .unwrap()
            };
            assert_eq!(
                report.prepared_edges.len(),
                2,
                "pipeline={pipeline}: {report:?}"
            );
            assert!(report.rewritten_slots > 0);
            let transformed = stable(&m);
            llvm_check(&transformed);
            let body = &transformed[transformed.find("define i32 @f").unwrap()..];
            text.push_str(&body.replace("@f(", &format!("@native{variants}(")));
            variants += 1;
        }
    }
    let mut widened = llvm_parse::parse_module(SOURCE).unwrap();
    widen_unwind_phi(&mut widened);
    let transformed = stable(&widened);
    let body = &transformed[transformed.find("define i32 @f").unwrap()..];
    text.push_str(&body.replace("@f(", &format!("@native{variants}(")));
    variants += 1;
    check_execution(text, variants, false, false);
}

fn check_execution(mut text: String, variants: usize, shared_exit: bool, seed_result: bool) {
    text.push_str("\ndefine i32 @main() {\nentry:\n");
    let mut count = 0;
    for variant in 0..variants {
        for n in [1i32, 2, 4, 9] {
            for trigger in [i32::MIN, -1, 0, 2, 20, i32::MAX] {
                for choice in [false, true] {
                    let mut expected = n;
                    for i in 0..n {
                        let argument = trigger.wrapping_sub(i);
                        if argument < 0 {
                            expected = i
                                .wrapping_mul(3)
                                .wrapping_add(argument)
                                .wrapping_add(if choice { 11 } else { 22 });
                            break;
                        }
                    }
                    if seed_result && trigger >= 0 {
                        expected = expected.wrapping_add(trigger);
                    }
                    if shared_exit && trigger < 0 {
                        expected = trigger.wrapping_add(133);
                    }
                    text.push_str(&format!(" %a{count}=call i32 @native{variant}(i32 {n},i32 {trigger},i1 {choice})\n %b{count}=call i32 @f(i32 {n},i32 {trigger},i1 {choice})\n %eq{count}=icmp eq i32 %a{count},%b{count}\n %value{count}=icmp eq i32 %a{count},{expected}\n %ok{count}=and i1 %eq{count},%value{count}\n %all{count}=and i1 {},%ok{count}\n", if count == 0 {"true".into()} else {format!("%all{}",count-1)}));
                    count += 1;
                }
            }
        }
    }
    assert_eq!(count, variants * 48);
    text.push_str(&format!(
        " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
        count - 1
    ));
    llvm_check(&text);
    execute_cpp(&text);
}

fn execute_cpp(text: &str) {
    let (Some(opt), Some(cxx)) = (std::env::var_os("LLVM_OPT"), std::env::var_os("LLVM_CXX"))
    else {
        return;
    };
    static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let dir = std::env::temp_dir().join(format!(
        "llparse-lsr-unwind-execute-{}-{}",
        std::process::id(),
        NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
    ));
    std::fs::create_dir_all(&dir).unwrap();
    let cpp = dir.join("thrower.cpp");
    let library = dir.join(if cfg!(target_os = "macos") {
        "thrower.dylib"
    } else {
        "thrower.so"
    });
    let ir = dir.join("test.ll");
    std::fs::write(
        &cpp,
        "extern \"C\" int thrower(int x) { if (x < 0) throw x; return x; }\n",
    )
    .unwrap();
    std::fs::write(&ir, text).unwrap();
    let mut command = std::process::Command::new(cxx);
    if cfg!(target_os = "macos") {
        command.arg("-dynamiclib");
    } else {
        command.args(["-shared", "-fPIC"]);
    }
    let output = command
        .arg("-fexceptions")
        .arg(&cpp)
        .arg("-o")
        .arg(&library)
        .output()
        .unwrap();
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
    let output = std::process::Command::new(std::path::Path::new(&opt).with_file_name("lli"))
        .arg(format!("--dlopen={}", library.display()))
        .arg(&ir)
        .output()
        .unwrap();
    assert!(
        output.status.success(),
        "exit {:?}: {}",
        output.status.code(),
        String::from_utf8_lossy(&output.stderr)
    );
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn mixed_normal_and_unwind_requests_do_not_reuse_changed_predecessor_labels() {
    let source = SOURCE.replace(
        "latch:\n",
        "latch:\n  %normal = phi i32 [%av, %a], [%bv, %b]\n",
    );
    for unwind_first in [false, true] {
        let mut m = llvm_parse::parse_module(&source).unwrap();
        let f = m
            .functions()
            .find(|(_, f)| m.name(f.value).unwrap() == Some("f"))
            .unwrap()
            .0;
        let normal = m.block(block(&m, "latch")).unwrap().instructions()[0];
        let unwind = m.block(block(&m, "handler")).unwrap().instructions()[0];
        let normal_slots = m.instruction(normal).unwrap().operands().to_vec();
        let unwind_slots = m.instruction(unwind).unwrap().operands().to_vec();
        let requests = if unwind_first {
            [
                unwind_slots[0],
                normal_slots[0],
                unwind_slots[2],
                normal_slots[2],
            ]
        } else {
            [
                normal_slots[0],
                unwind_slots[0],
                normal_slots[2],
                unwind_slots[2],
            ]
        };
        let added = prepare_lsr_phi_edges(&mut m, f, &requests).unwrap();
        assert_eq!(added.len(), 4);
        assert_eq!(m.instruction(normal).unwrap().operands(), normal_slots);
        assert_eq!(m.instruction(unwind).unwrap().operands(), unwind_slots);
        for slot in [normal_slots[0], normal_slots[2]] {
            let edge = m.phi_incoming_edge(slot).unwrap();
            assert_eq!(m.block(edge.source).unwrap().instructions().len(), 1);
        }
        for slot in [unwind_slots[0], unwind_slots[2]] {
            let edge = m.phi_incoming_edge(slot).unwrap();
            let first = m.block(edge.source).unwrap().instructions()[0];
            assert_eq!(m.instruction(first).unwrap().opcode, Opcode::LandingPad);
        }
        assert!(
            prepare_lsr_phi_edges(&mut m, f, &requests)
                .unwrap()
                .is_empty()
        );
        llvm_check(&stable(&m));
    }
}

fn widen_unwind_phi(m: &mut Module) {
    use llparse::llvm_analysis::{
        lsr_fixups::{Fixup, FixupGroup},
        lsr_formula::Formula,
        lsr_uses::UseKind,
        recurrence::LoopRecurrences,
    };
    use llparse::llvm_passes::lsr_expand::{ApplicationPlan, ExpansionInputs, ExpressionExpander};
    let header = block(m, "loop");
    let f = m.block(header).unwrap().parent;
    let phi = m.block(block(m, "handler")).unwrap().instructions()[0];
    let slot = m.instruction(phi).unwrap().operands()[0];
    let operand = m.operand(slot).unwrap().value.unwrap();
    let added = prepare_lsr_phi_edges(m, f, &[slot]).unwrap();
    assert_eq!(added.len(), 2);
    let layout = x86_default_data_layout();
    let mut analysis = LoopRecurrences::new(m, f, layout).unwrap();
    let expression = analysis.describe_any(header, operand).unwrap().unwrap();
    let wide = analysis
        .describe_extended_any(header, operand, false, 64)
        .unwrap()
        .unwrap();
    let group = FixupGroup {
        expression,
        kind: UseKind::Basic,
        access: None,
        fixups: vec![Fixup {
            user: phi,
            operand,
            slot,
            post_increment: false,
            offset: 0,
            fully_outside_loop: true,
        }],
        min_offset: 0,
        max_offset: 0,
        all_fixups_outside_loop: true,
    };
    let selected = [(
        group,
        Formula {
            base_regs: vec![wide],
            ..Formula::default()
        },
    )];
    let plan = ApplicationPlan::prepare(
        &mut analysis,
        header,
        &selected,
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap();
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    let report = ExpressionExpander::new(m, f, layout, &inputs)
        .unwrap()
        .apply(&plan)
        .unwrap();
    assert_eq!(report.rewritten_slots, 1);
    let body = m.block(added[0]).unwrap().instructions();
    assert_eq!(m.instruction(body[0]).unwrap().opcode, Opcode::LandingPad);
    assert!(
        report
            .inserted
            .iter()
            .any(|&id| m.instruction(id).unwrap().parent == added[0]
                && m.instruction(id).unwrap().opcode == Opcode::Trunc)
    );
    for id in report.inserted {
        if m.instruction(id).unwrap().parent == added[0] {
            assert!(body.iter().position(|&i| i == id).unwrap() > 0);
        }
    }
    llvm_check(&stable(m));
}

#[test]
fn windows_funclet_inputs_remain_unchanged() {
    let mut m = llvm_parse::parse_module(
        r#"
declare i32 @__CxxFrameHandler3(...)
declare void @callee()
define void @f(i1 %choice) personality ptr @__CxxFrameHandler3 {
entry:
  br i1 %choice, label %a, label %b
a:
  invoke void @callee() to label %normal unwind label %handler
b:
  invoke void @callee() to label %normal unwind label %handler
normal:
  ret void
handler:
  %tag = phi i32 [11, %a], [22, %b]
  %pad = cleanuppad within none []
  cleanupret from %pad unwind to caller
}
"#,
    )
    .unwrap();
    let handler = block(&m, "handler");
    let f = m.block(handler).unwrap().parent;
    let phi = m.block(handler).unwrap().instructions()[0];
    let slots = m.instruction(phi).unwrap().operands().to_vec();
    let before = format!("{m:?}");
    assert!(
        prepare_lsr_phi_edges(&mut m, f, &[slots[0], slots[2]])
            .unwrap()
            .is_empty()
    );
    assert_eq!(format!("{m:?}"), before);
    llvm_check(&stable(&m));
}

#[test]
fn shared_eh_exits_and_invoke_preheaders_feed_lcssa_and_pipeline_stages() {
    use llparse::llvm_passes::{form_lcssa, remove_trivial_phis, run_lsr_stages, simplify_loop};
    const SHARED: &str = include_str!("fixtures/lsr_shared_unwind.ll");
    for invoke_preheader in [false, true] {
        let source = if invoke_preheader {
            include_str!("fixtures/lsr_invoke_preheader.ll")
        } else {
            SHARED
        };
        let expected_blocks = 3 + usize::from(invoke_preheader);
        let mut text = source.to_string();
        for variant in 0..4 {
            let mut m = llvm_parse::parse_module(source).unwrap();
            let header = block(&m, "loop");
            let f = m.block(header).unwrap().parent;
            let handler = block(&m, "handler");
            let original = m.block(handler).unwrap().instructions()[..3].to_vec();
            let slots: Vec<_> = original[..2]
                .iter()
                .map(|&id| m.instruction(id).unwrap().operands().to_vec())
                .collect();
            match variant {
                0 => {
                    let added = simplify_loop(&mut m, header).unwrap().unwrap();
                    assert_eq!(added.len(), expected_blocks);
                    for (&id, old) in original[..2].iter().zip(&slots) {
                        assert_eq!(m.instruction(id).unwrap().operands(), old);
                    }
                    let temporary = form_lcssa(&mut m, header).unwrap().unwrap();
                    assert!(!temporary.is_empty());
                    assert_eq!(
                        remove_trivial_phis(&mut m, &temporary).unwrap(),
                        temporary.len()
                    );
                }
                1 => {
                    let report = run_lsr_stages(&mut m, f, x86_default_data_layout()).unwrap();
                    assert!(report.changed());
                    assert_eq!(report.loops[0].added_blocks.len(), expected_blocks);
                    assert!(!matches!(
                        report.loops[0].outcome,
                        llparse::llvm_passes::LoopStageOutcome::UnsupportedPreparation
                            | llparse::llvm_passes::LoopStageOutcome::UnsupportedLcssa
                    ));
                }
                _ => {
                    let options = if variant == 2 {
                        SelectionOptions::default()
                    } else {
                        SelectionOptions { max_states: 0 }
                    };
                    let report = run_lsr_pipeline(
                        &mut m,
                        f,
                        x86_default_data_layout(),
                        &X86StrengthReductionPolicy::default(),
                        options,
                    )
                    .unwrap();
                    assert!(report.changed());
                    assert_eq!(report.loops[0].added_blocks.len(), expected_blocks);
                    assert!(report.loops[0].formula_solution.is_some());
                }
            }
            assert!(
                m.loop_info(f)
                    .unwrap()
                    .loop_for_header(header)
                    .unwrap()
                    .unwrap()
                    .has_dedicated_exits()
            );
            let transformed = stable(&m);
            llvm_check(&transformed);
            let before = format!("{m:?}");
            assert_eq!(simplify_loop(&mut m, header).unwrap(), Some(vec![]));
            assert_eq!(format!("{m:?}"), before);
            let body = &transformed[transformed.find("define i32 @f").unwrap()..];
            text.push_str(&body.replace("@f(", &format!("@native{variant}(")));
        }
        check_execution(text, 4, true, invoke_preheader);
    }
}
