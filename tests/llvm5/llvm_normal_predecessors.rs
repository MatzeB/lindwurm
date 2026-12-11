use llparse::llvm_ir::{BlockId, IrError, Module, Opcode};
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/predecessor_normal_edges.ll");
fn block(m: &Module, name: &str) -> BlockId {
    m.functions()
        .flat_map(|(_, f)| f.blocks().iter().copied())
        .find(|&b| m.name_str(m.block(b).unwrap().value).unwrap() == Some(name))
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
        "llparse-normal-predecessors-{}-{}.ll",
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
            "exit {:?}: {}",
            out.status.code(),
            String::from_utf8_lossy(&out.stderr)
        );
    }
    std::fs::remove_file(path).unwrap();
}
#[test]
fn groups_mixed_normal_edges_and_parallel_branches_with_live_invoke_results() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let join = block(&m, "join");
    let invoke = block(&m, "invoke");
    let branch = block(&m, "branch");
    let asm = block(&m, "asm");
    let indirect = block(&m, "indirect");
    let handler = block(&m, "handler");
    let phi = m.block(join).unwrap().instructions()[0];
    let result = m.instruction(phi).unwrap().result;
    let slots = m.instruction(phi).unwrap().operands().to_vec();
    let sources = [invoke, branch, asm];
    let original: Vec<_> = sources
        .iter()
        .map(|&b| {
            let id = *m.block(b).unwrap().instructions().last().unwrap();
            (
                id,
                m.instruction(id).unwrap().operands().to_vec(),
                m.instruction(id).unwrap().data().clone(),
                m.instruction(id).unwrap().metadata().to_vec(),
            )
        })
        .collect();
    let before = format!("{m:?}");
    assert_eq!(m.predecessor_split_slots(branch, join).unwrap().len(), 2);
    assert_eq!(m.predecessor_split_slots(invoke, join).unwrap().len(), 1);
    assert_eq!(m.predecessor_split_slots(asm, join).unwrap().len(), 1);
    assert_eq!(
        m.predecessor_split_slots(invoke, handler),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(
        m.predecessor_split_slots(asm, indirect),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(format!("{m:?}"), before);
    let split = m
        .split_predecessors(join, &[asm, branch, invoke, asm], Some("merge".into()))
        .unwrap();
    assert_eq!(m.successors(invoke).unwrap(), [split, handler]);
    assert_eq!(m.successors(branch).unwrap(), [split, split]);
    assert_eq!(m.successors(asm).unwrap(), [split, indirect]);
    assert_eq!(m.instruction(phi).unwrap().result, result);
    assert_eq!(m.instruction(phi).unwrap().operands(), &slots[..4]);
    for (id, slots, data, metadata) in original {
        assert_eq!(m.instruction(id).unwrap().operands(), slots);
        assert_eq!(m.instruction(id).unwrap().data(), &data);
        assert_eq!(m.instruction(id).unwrap().metadata(), metadata);
    }
    let merge = m.block(split).unwrap().instructions()[0];
    assert_eq!(m.instruction(merge).unwrap().opcode, Opcode::Phi);
    assert_eq!(
        m.instruction(merge).unwrap().phi_incomings().unwrap().len(),
        4
    );
    let mut text = stable(&m);
    text.push_str(&SOURCE[SOURCE.find("define i32 @f").unwrap()..].replace("@f(", "@original_f("));
    text.push_str("\ndefine i32 @main() {\nentry:\n");
    let mut count = 0;
    for path in [-1, 0, 1, 2] {
        for x in [i32::MIN, -1, 0, 1, i32::MAX] {
            let expected = match path {
                0 | 1 => x,
                2 => 0,
                _ => x.wrapping_add(1),
            };
            text.push_str(&format!(" %a{count}=call i32 @f(i32 {path},i32 {x})\n %b{count}=call i32 @original_f(i32 {path},i32 {x})\n %eq{count}=icmp eq i32 %a{count},%b{count}\n %value{count}=icmp eq i32 %a{count},{expected}\n %ok{count}=and i1 %eq{count},%value{count}\n %all{count}=and i1 {},%ok{count}\n",if count==0 {"true".into()} else {format!("%all{}",count-1)}));
            count += 1;
        }
    }
    text.push_str(&format!(
        " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
        count - 1
    ));
    llvm_check(&text, true);
}

#[cfg(debug_assertions)]
#[test]
fn unsupported_and_foreign_queries_and_groups_leave_all_state_unchanged() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let other = llvm_parse::parse_module(SOURCE).unwrap();
    let join = block(&m, "join");
    let asm = block(&m, "asm");
    let indirect = block(&m, "indirect");
    let before = format!("{m:?}");
    assert_eq!(
        m.predecessor_split_slots(block(&other, "asm"), join),
        Err(IrError::ForeignHandle)
    );
    let entry = m.function(m.block(join).unwrap().parent).unwrap().blocks()[0];
    assert_eq!(
        m.predecessor_split_slots(entry, block(&m, "handler")),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(
        m.split_predecessors(indirect, &[asm], None),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(
        m.split_predecessors(join, &[asm, block(&m, "indirect")], None),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(format!("{m:?}"), before);
    llvm_check(&stable(&m), false);
}

#[test]
#[ignore = "Pins loop preparation across invoke, callbr or landing-pad edges, which Python declines (`_movable`); removed for Python parity"]
fn callbr_default_edges_create_hoistable_loop_preheaders() {
    use llparse::llvm_transform::simplify_loop;
    let source = r#"
define i32 @f(i32 %n) {
entry:
  callbr void asm sideeffect "", ""() to label %loop []
loop:
  %i = phi i32 [0, %entry], [%next, %loop]
  %next = add i32 %i, 1
  %again = icmp ult i32 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret i32 %next
}
"#;
    let mut m = llvm_parse::parse_module(source).unwrap();
    let header = block(&m, "loop");
    let f = m.block(header).unwrap().parent;
    assert!(
        m.loop_info(f)
            .unwrap()
            .loop_for_header(header)
            .unwrap()
            .unwrap()
            .preheader()
            .is_none()
    );
    let phi = m.block(header).unwrap().instructions()[0];
    let slots = m.instruction(phi).unwrap().operands().to_vec();
    let added = simplify_loop(&mut m, header).unwrap().unwrap();
    assert_eq!(added.len(), 1);
    assert_eq!(m.instruction(phi).unwrap().operands(), slots);
    assert_eq!(
        m.loop_info(f)
            .unwrap()
            .loop_for_header(header)
            .unwrap()
            .unwrap()
            .preheader(),
        Some(added[0])
    );
    let mut text = stable(&m);
    let before = format!("{m:?}");
    assert_eq!(simplify_loop(&mut m, header).unwrap(), Some(vec![]));
    assert_eq!(format!("{m:?}"), before);
    text.push_str(&source.replace("@f(", "@original_f("));
    text.push_str("\ndefine i32 @main() {\nentry:\n");
    for (index, n) in [1, 2, 4, 17].into_iter().enumerate() {
        text.push_str(&format!(" %a{index}=call i32 @f(i32 {n})\n %b{index}=call i32 @original_f(i32 {n})\n %eq{index}=icmp eq i32 %a{index},%b{index}\n %value{index}=icmp eq i32 %a{index},{n}\n %ok{index}=and i1 %eq{index},%value{index}\n %all{index}=and i1 {},%ok{index}\n",if index == 0 {"true".into()} else {format!("%all{}",index-1)}));
    }
    text.push_str(" %status=select i1 %all3,i32 0,i32 1\n ret i32 %status\n}\n");
    llvm_check(&text, true);
}

#[test]
fn grouping_rejects_a_destination_shared_by_default_and_indirect_occurrences() {
    let mut m = llvm_parse::parse_module(
        r#"
define i32 @f(i32 %x) {
entry:
  callbr void asm sideeffect "", "!i"() to label %join [label %join]
join:
  %p = phi i32 [%x, %entry], [%x, %entry]
  ret i32 %p
}
"#,
    )
    .unwrap();
    llvm_check(&stable(&m), false);
    let entry = block(&m, "entry");
    let join = block(&m, "join");
    let before = format!("{m:?}");
    assert_eq!(
        m.predecessor_split_slots(entry, join),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(
        m.split_predecessors(join, &[entry], None),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(format!("{m:?}"), before);
}

#[test]
#[ignore = "Pins loop preparation across invoke, callbr or landing-pad edges, which Python declines (`_movable`); removed for Python parity"]
fn invoke_normal_results_cross_new_dedicated_loop_exits_and_lcssa() {
    use llparse::llvm_transform::{form_lcssa, simplify_loop};
    let source = r#"
declare i32 @produce()
declare i32 @personality(...)
define i32 @f(i1 %enter) personality ptr @personality {
entry:
  br i1 %enter, label %loop, label %outside
loop:
  %i = phi i32 [0, %entry], [%next, %retry]
  %value = invoke i32 @produce() to label %exit unwind label %retry
retry:
  %exception = landingpad {ptr, i32} cleanup
  %next = add i32 %i, 1
  br label %loop
outside:
  br label %exit
exit:
  %result = phi i32 [%value, %loop], [0, %outside]
  ret i32 %result
}
"#;
    let mut m = llvm_parse::parse_module(source).unwrap();
    let header = block(&m, "loop");
    let f = m.block(header).unwrap().parent;
    let retry = block(&m, "retry");
    let exit = block(&m, "exit");
    let phi = m.block(exit).unwrap().instructions()[0];
    let result = m.instruction(phi).unwrap().result;
    let added = simplify_loop(&mut m, header).unwrap().unwrap();
    assert_eq!(added.len(), 2);
    let loops = m.loop_info(f).unwrap();
    let natural = loops.loop_for_header(header).unwrap().unwrap();
    assert!(natural.preheader().is_some());
    assert!(natural.has_dedicated_exits());
    assert_eq!(m.successors(header).unwrap()[1], retry);
    assert_eq!(m.instruction(phi).unwrap().result, result);
    llvm_check(&stable(&m), false);
    let temporary = form_lcssa(&mut m, header).unwrap().unwrap();
    assert_eq!(temporary.len(), 1);
    llvm_check(&stable(&m), false);
}
