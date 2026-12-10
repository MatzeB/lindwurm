use llparse::llvm_ir::{BlockId, IrError, Module};
use llparse::llvm_transform::prepare_lsr_phi_edges;
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/lsr_unwind_edges.ll");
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
        .find(|(_, f)| m.name_str(f.value).unwrap() == Some("f"))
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
    // Python expands in front of the invoke: the unwind edges stay unsplit.
    assert!(
        prepare_lsr_phi_edges(&mut m, f, &requests)
            .unwrap()
            .is_empty()
    );
    assert_eq!(format!("{m:?}"), before);
    llvm_check(&stable(&m));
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
            .find(|(_, f)| m.name_str(f.value).unwrap() == Some("f"))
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
        assert_eq!(added.len(), 2);
        assert_eq!(m.instruction(normal).unwrap().operands(), normal_slots);
        assert_eq!(m.instruction(unwind).unwrap().operands(), unwind_slots);
        for slot in [normal_slots[0], normal_slots[2]] {
            let edge = m.phi_incoming_edge(slot).unwrap();
            assert_eq!(m.block(edge.source).unwrap().instructions().len(), 1);
        }
        assert!(
            prepare_lsr_phi_edges(&mut m, f, &requests)
                .unwrap()
                .is_empty()
        );
        llvm_check(&stable(&m));
    }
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
