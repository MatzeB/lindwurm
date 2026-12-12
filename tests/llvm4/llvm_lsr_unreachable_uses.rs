use llparse::{
    llvm_ir::{Constant, FunctionId, Module},
    llvm_parse, llvm_print, llvm_transform,
};
const SOURCE: &str = include_str!("../fixtures/lsr_unreachable_uses.ll");
fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn header(m: &Module, f: FunctionId) -> llparse::llvm_ir::BlockId {
    *m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| m.name_str(m.block(b).unwrap().value).unwrap() == Some("loop"))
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
        let reachable: llparse::hash::HashSet<_> = before
            .iter()
            .flat_map(|(_, _, s)| s.iter())
            .filter(|(s, _)| tree.is_reachable(m.operand_use_block(*s).unwrap()))
            .map(|(s, _)| *s)
            .collect();
        let count = llvm_transform::poison_unreachable_counter_uses(
            &mut m,
            loop_,
            llvm_transform::x86_default_data_layout(),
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
                    assert_eq!(m.value(new).unwrap().constant(), Some(&Constant::Poison));
                    assert_eq!(m.value(new).unwrap().ty, m.value(old).unwrap().ty);
                }
            }
        }
        assert_eq!(changed, count);
        let once = stable(&m);
        assert_eq!(
            llvm_transform::poison_unreachable_counter_uses(
                &mut m,
                loop_,
                llvm_transform::x86_default_data_layout()
            )
            .unwrap(),
            0
        );
        assert_eq!(stable(&m), once);
        llvm_check(&once, false);
    }
}
#[cfg(debug_assertions)]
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
            llvm_transform::poison_unreachable_counter_uses(
                &mut m,
                bad,
                llvm_transform::x86_default_data_layout()
            )
            .is_err()
        );
        assert_eq!(stable(&m), before);
    }
}
