use llparse::llvm_analysis::{
    lsr_policy::X86StrengthReductionPolicy, lsr_selection::SelectionOptions,
};
use llparse::llvm_ir::{BlockId, IrError, Module, Opcode};
use llparse::llvm_passes::{
    apply_lsr_solution_in_loop, prepare_lsr_phi_edges, x86_default_data_layout,
};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = r#"
define i32 @f(i32 %n, i1 %c) {
entry:
  br i1 %c, label %preheader, label %join
preheader:
  br label %loop
loop:
  %i = phi i32 [0, %preheader], [%next, %side]
  %scaled = mul i32 %i, 3
  %next = add i32 %i, 1
  %done = icmp uge i32 %i, %n
  br i1 %done, label %join, label %side
side:
  br label %loop
join:
  %p = phi i32 [%scaled, %loop], [0, %entry]
  %q = phi i32 [0, %entry], [%scaled, %loop]
  %total = add i32 %p, %q
  ret i32 %total
}
"#;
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
fn llvm_check(text: &str, execute: bool) {
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let path = std::env::temp_dir().join(format!(
        "llparse-lsr-phi-{}-{}.ll",
        std::process::id(),
        NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
    ));
    std::fs::write(&path, text).unwrap();
    let out = std::process::Command::new(&opt)
        .args(["-passes=verify", "-disable-output"])
        .arg(&path)
        .output()
        .unwrap();
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    if execute {
        let out = std::process::Command::new(std::path::Path::new(&opt).with_file_name("lli"))
            .arg(&path)
            .output()
            .unwrap();
        assert!(
            out.status.success(),
            "{:?}: {}",
            out.status.code(),
            String::from_utf8_lossy(&out.stderr)
        );
    }
    std::fs::remove_file(path).unwrap();
}

#[test]
fn prepares_shared_phi_edge_once_and_validates_all_slots_before_mutation() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = m.functions().next().unwrap().0;
    let join = block(&m, "join");
    let loop_ = block(&m, "loop");
    let phis = m.block(join).unwrap().instructions()[..2].to_vec();
    let p = m.instruction(phis[0]).unwrap().operands()[0];
    let q = m.instruction(phis[1]).unwrap().operands()[2];
    let label = m.instruction(phis[1]).unwrap().operands()[3];
    let before = format!("{m:?}");
    assert_eq!(
        prepare_lsr_phi_edges(&mut m, f, &[p, label]),
        Err(IrError::InvalidPhi)
    );
    assert_eq!(format!("{m:?}"), before);
    let slots: Vec<_> = phis
        .iter()
        .map(|&i| m.instruction(i).unwrap().operands().to_vec())
        .collect();
    let edges = prepare_lsr_phi_edges(&mut m, f, &[p, q, p]).unwrap();
    assert_eq!(edges.len(), 1);
    assert_eq!(m.phi_incoming_edge(p).unwrap().source, edges[0]);
    assert_eq!(m.phi_incoming_edge(q).unwrap().source, edges[0]);
    assert_eq!(m.successors(loop_).unwrap()[0], edges[0]);
    for (i, old) in phis.into_iter().zip(slots) {
        assert_eq!(m.instruction(i).unwrap().operands(), old);
    }
    assert!(
        prepare_lsr_phi_edges(&mut m, f, &[p, q])
            .unwrap()
            .is_empty()
    );
    llvm_check(&stable(&m), false);
}

#[test]
fn automatically_prepares_selected_edges_and_executes_after_reanalysis() {
    for options in [
        SelectionOptions::default(),
        SelectionOptions { max_states: 0 },
    ] {
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        let header = block(&m, "loop");
        let report = apply_lsr_solution_in_loop(
            &mut m,
            header,
            x86_default_data_layout(),
            &X86StrengthReductionPolicy::default(),
            options,
        )
        .unwrap();
        assert_eq!(report.prepared_edges.len(), 1, "{report:?}");
        assert!(report.rewritten_slots > 0);
        assert_eq!(
            m.instruction(
                *m.block(report.prepared_edges[0])
                    .unwrap()
                    .instructions()
                    .last()
                    .unwrap()
            )
            .unwrap()
            .opcode,
            Opcode::Br
        );
        let mut text = stable(&m);
        text.push_str(&SOURCE.replace("@f", "@original_f"));
        text.push_str("\ndefine i32 @main() {\nentry:\n");
        let mut count = 0;
        for n in [1, 2, 3, 7, 16, 31] {
            for c in [false, true] {
                text.push_str(&format!(" %a{count}=call i32 @f(i32 {n},i1 {c})\n %b{count}=call i32 @original_f(i32 {n},i1 {c})\n %ok{count}=icmp eq i32 %a{count},%b{count}\n %all{count}=and i1 {},%ok{count}\n", if count == 0 { "true".into() } else {format!("%all{}", count-1)}));
                count += 1;
            }
        }
        text.push_str(&format!(
            " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
            count - 1
        ));
        llvm_check(&text, true);
        let again = apply_lsr_solution_in_loop(
            &mut m,
            header,
            x86_default_data_layout(),
            &X86StrengthReductionPolicy::default(),
            options,
        )
        .unwrap();
        assert!(again.prepared_edges.is_empty());
        stable(&m);
    }
}

#[test]
fn result_producing_normal_edges_prepare_without_a_critical_edge() {
    let mut m =
        llvm_parse::parse_module(include_str!("../fixtures/lsr_invoke_phi_edge.ll")).unwrap();
    let f = m
        .functions()
        .find(|(_, f)| m.name(f.value).unwrap() == Some("f"))
        .unwrap()
        .0;
    let join = block(&m, "join");
    let slot = m
        .instruction(m.block(join).unwrap().instructions()[0])
        .unwrap()
        .operands()[0];
    let edges = prepare_lsr_phi_edges(&mut m, f, &[slot]).unwrap();
    assert_eq!(edges.len(), 1);
    assert_eq!(m.phi_incoming_edge(slot).unwrap().source, edges[0]);
    assert!(
        prepare_lsr_phi_edges(&mut m, f, &[slot])
            .unwrap()
            .is_empty()
    );
    llvm_check(&stable(&m), false);
}

/// Python's `_split_edge` puts one block on all the edges between two blocks and
/// `_redirect_incoming` leaves one PHI entry for it.
#[test]
fn parallel_occurrences_share_one_block_and_one_phi_entry_as_in_python() {
    let mut m = llvm_parse::parse_module(
        r#"
define i32 @f(i32 %tag, i32 %x) {
entry:
  switch i32 %tag, label %join [i32 0, label %join i32 1, label %other]
other:
  br label %join
join:
  %p = phi i32 [%x, %entry], [0, %other], [%x, %entry]
  ret i32 %p
}
"#,
    )
    .unwrap();
    let f = m.functions().next().unwrap().0;
    let phi = m.block(block(&m, "join")).unwrap().instructions()[0];
    let slots = m.instruction(phi).unwrap().operands().to_vec();
    let edges = prepare_lsr_phi_edges(&mut m, f, &[slots[0], slots[4], slots[0]]).unwrap();
    assert_eq!(edges.len(), 1);
    assert_eq!(m.instruction(phi).unwrap().operands(), &slots[..4]);
    assert_eq!(m.phi_incoming_edge(slots[0]).unwrap().source, edges[0]);
    assert_eq!(
        m.phi_incoming_edge(slots[2]).unwrap().source,
        block(&m, "other")
    );
    assert_eq!(m.successors(block(&m, "entry")).unwrap().len(), 3);
    assert!(
        m.successors(block(&m, "entry"))
            .unwrap()
            .iter()
            .all(|&b| b != block(&m, "join"))
    );
    assert!(
        prepare_lsr_phi_edges(&mut m, f, &[slots[0]])
            .unwrap()
            .is_empty()
    );
    llvm_check(&stable(&m), false);
}

#[test]
fn header_backedges_and_unsupported_indirect_edges_are_retained() {
    let mut m = llvm_parse::parse_module(
        r#"
define i32 @f(i1 %c) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %latch]
  br label %latch
latch:
  %next = add i32 %i, 1
  br i1 %c, label %loop, label %exit
exit:
  ret i32 %next
}
define i32 @g() {
entry:
  %r = callbr i32 asm "", "=r,!i"() to label %normal [label %indirect]
normal:
  %p = phi i32 [%r, %entry]
  ret i32 %p
indirect:
  %q = phi i32 [%r, %entry]
  ret i32 %q
}
"#,
    )
    .unwrap();
    let f = m
        .functions()
        .find(|(_, f)| m.name(f.value).unwrap() == Some("f"))
        .unwrap()
        .0;
    let g = m
        .functions()
        .find(|(_, f)| m.name(f.value).unwrap() == Some("g"))
        .unwrap()
        .0;
    let phi = m.block(block(&m, "loop")).unwrap().instructions()[0];
    let backedge = m.instruction(phi).unwrap().operands()[2];
    let indirect = m.block(block(&m, "indirect")).unwrap().instructions()[0];
    let unsupported = m.instruction(indirect).unwrap().operands()[0];
    let indirect_source = m.phi_incoming_edge(unsupported).unwrap().source;
    let before = format!("{m:?}");
    assert!(
        prepare_lsr_phi_edges(&mut m, f, &[backedge])
            .unwrap()
            .is_empty()
    );
    assert!(
        prepare_lsr_phi_edges(&mut m, g, &[unsupported])
            .unwrap()
            .is_empty()
    );
    assert_eq!(
        prepare_lsr_phi_edges(&mut m, f, &[backedge, unsupported]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(format!("{m:?}"), before);
    let normal = m.block(block(&m, "normal")).unwrap().instructions()[0];
    let normal_slot = m.instruction(normal).unwrap().operands()[0];
    let edges = prepare_lsr_phi_edges(&mut m, g, &[normal_slot, unsupported]).unwrap();
    assert_eq!(edges.len(), 1);
    assert_eq!(m.phi_incoming_edge(normal_slot).unwrap().source, edges[0]);
    assert_eq!(
        m.phi_incoming_edge(unsupported).unwrap().source,
        indirect_source
    );
    llvm_check(&stable(&m), false);
}

#[test]
fn automatic_edge_splits_preserve_planning_context_and_all_exit_values() {
    const SOURCE: &str = include_str!("../fixtures/lsr_phi_edge_context.ll");
    for pipeline in [false, true] {
        for max_states in [0, 100_000] {
            let mut m = llvm_parse::parse_module(SOURCE).unwrap();
            let f = m.functions().next().unwrap().0;
            let header = block(&m, "loop");
            let options = SelectionOptions { max_states };
            let report = if pipeline {
                llparse::llvm_passes::run_lsr_pipeline(
                    &mut m,
                    f,
                    x86_default_data_layout(),
                    &X86StrengthReductionPolicy::default(),
                    options,
                )
                .unwrap()
                .loops
                .into_iter()
                .find_map(|l| l.formula_solution)
                .unwrap()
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
            assert_eq!(report.prepared_edges.len(), 10, "{report:?}");
            assert!(report.rewritten_slots > 0, "{report:?}");
            if max_states != 0 {
                let phis = m
                    .block(header)
                    .unwrap()
                    .instructions()
                    .iter()
                    .filter(|&&i| m.instruction(i).unwrap().opcode == Opcode::Phi)
                    .count();
                assert_eq!(phis, 1, "pipeline={pipeline}: {report:?}");
            }
            let mut text = stable(&m);
            text.push_str(&SOURCE.replace("@scan(", "@original_scan("));
            text.push_str("\ndefine i32 @main() {\nentry:\n");
            let mut index = 0;
            for base in [0u32, 1, 9, 100, u32::MAX, u32::MAX - 16] {
                for limit in [
                    0u32,
                    1,
                    2,
                    3,
                    4,
                    5,
                    6,
                    7,
                    8,
                    9,
                    10,
                    16,
                    25,
                    64,
                    126,
                    127,
                    128,
                    129,
                    u32::MAX,
                ] {
                    let phase = (1u32..=126)
                        .find(|&phase| base.wrapping_add(phase) >= limit)
                        .unwrap_or(127);
                    let expected = u64::from(phase) * 2;
                    text.push_str(&format!(" %a{index}=call i64 @scan(i32 {base},i32 {limit})\n %b{index}=call i64 @original_scan(i32 {base},i32 {limit})\n %same{index}=icmp eq i64 %a{index},%b{index}\n %expected{index}=icmp eq i64 %a{index},{expected}\n %ok{index}=and i1 %same{index},%expected{index}\n %all{index}=and i1 {},%ok{index}\n", if index==0 {"true".into()} else {format!("%all{}",index-1)}));
                    index += 1;
                }
            }
            assert_eq!(index, 114);
            text.push_str(&format!(
                " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
                index - 1
            ));
            llvm_check(&text, true);
        }
    }
}

#[test]
fn independently_prepared_outside_edges_remain_eligible_for_special_formulas() {
    use llparse::llvm_analysis::{
        iv_users::collect_counter_uses,
        lsr_candidates::{CandidateInputs, CandidatePlan},
        lsr_fixups::group_fixups,
        lsr_uses::{UseKind, classify_counter_uses},
        recurrence::LoopRecurrences,
    };
    let mut m =
        llvm_parse::parse_module(include_str!("../fixtures/lsr_phi_edge_context.ll")).unwrap();
    let f = m.functions().next().unwrap().0;
    let header = block(&m, "loop");
    let exit = block(&m, "exit");
    let slots: Vec<_> = m
        .block(exit)
        .unwrap()
        .instructions()
        .iter()
        .take_while(|&&i| m.instruction(i).unwrap().opcode == Opcode::Phi)
        .flat_map(|&i| {
            m.instruction(i)
                .unwrap()
                .phi_incomings()
                .unwrap()
                .map(|p| p.value)
        })
        .collect();
    assert_eq!(prepare_lsr_phi_edges(&mut m, f, &slots).unwrap().len(), 10);
    let policy = X86StrengthReductionPolicy::default();
    let mut analysis = LoopRecurrences::new(&m, f, x86_default_data_layout()).unwrap();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let uses = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    let inputs = CandidateInputs::collect(&mut analysis, header, &uses).unwrap();
    let groups = group_fixups(&mut analysis, header, &uses, &policy).unwrap();
    let mut plan = CandidatePlan::new(&mut analysis, &groups, inputs, &policy).unwrap();
    plan.collect_invariant_fixups(&mut analysis, &policy)
        .unwrap();
    while plan
        .generate_next(&mut analysis, &policy)
        .unwrap()
        .is_some()
    {}
    assert!(plan.uses().iter().any(|u| u.group.kind == UseKind::Special));
    llvm_check(&stable(&m), false);
}

#[test]
fn exit_merges_share_the_preincrement_cast_and_preserve_callback_values() {
    const SOURCE: &str = include_str!("../fixtures/lsr_shared_exit_cast.ll");
    for max_states in [0, 100_000] {
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        let f = m.functions().find(|(_, f)| !f.declaration).unwrap().0;
        llparse::llvm_passes::run_lsr_pipeline(
            &mut m,
            f,
            x86_default_data_layout(),
            &X86StrengthReductionPolicy::default(),
            SelectionOptions { max_states },
        )
        .unwrap();
        if max_states != 0 {
            let casts = m
                .function(f)
                .unwrap()
                .blocks()
                .iter()
                .flat_map(|&b| m.block(b).unwrap().instructions())
                .filter(|&&i| m.instruction(i).unwrap().opcode == Opcode::Trunc)
                .count();
            // Python reuses only a cast among the instructions just before, so
            // the source's casts stay, unlike the earlier sharing of every
            // equal cast.
            assert!((1..=3).contains(&casts));
        }
        let native = stable(&m);
        let original = SOURCE.replace("@search(", "@original_search(");
        let mut text = [native.as_str(), original.as_str()]
            .iter()
            .map(|s| {
                s.lines()
                    .filter(|l| !l.starts_with("declare "))
                    .collect::<Vec<_>>()
                    .join("\n")
            })
            .collect::<Vec<_>>()
            .join("\n");
        text.push_str("\n@trace=global i64 0\ndefine void @consume(i64 %x){\n %old=load i64,ptr @trace\n %scaled=mul i64 %old,131\n %next=add i64 %scaled,%x\n store i64 %next,ptr @trace\n ret void\n}\ndefine i32 @main(){\nentry:\n");
        let mut index = 0;
        for n in [0u32, 1, 2, 3, 7, 16, 31, 64, u32::MAX, 0x80000000] {
            for found in [false, true] {
                let positive = (n as i32) > 0;
                let result = if !positive || found { n } else { 0 };
                let mut trace = 0u64;
                if positive {
                    let count = if found { 1 } else { n };
                    for i in 0..count {
                        trace = trace.wrapping_mul(131).wrapping_add(u64::from(n - i - 1));
                    }
                }
                text.push_str(&format!(" store i64 0,ptr @trace\n %a{index}=call i32 @search(i32 {n},i1 {found})\n %ta{index}=load i64,ptr @trace\n store i64 0,ptr @trace\n %b{index}=call i32 @original_search(i32 {n},i1 {found})\n %tb{index}=load i64,ptr @trace\n %same{index}=icmp eq i32 %a{index},%b{index}\n %value{index}=icmp eq i32 %a{index},{result}\n %ca{index}=icmp eq i64 %ta{index},{trace}\n %cb{index}=icmp eq i64 %tb{index},{trace}\n %results{index}=and i1 %same{index},%value{index}\n %callbacks{index}=and i1 %ca{index},%cb{index}\n %ok{index}=and i1 %results{index},%callbacks{index}\n %all{index}=and i1 {},%ok{index}\n",if index==0 {"true".into()}else{format!("%all{}",index-1)}));
                index += 1;
            }
        }
        assert_eq!(index, 20);
        text.push_str(&format!(
            " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
            index - 1
        ));
        llvm_check(&text, true);
    }
}
