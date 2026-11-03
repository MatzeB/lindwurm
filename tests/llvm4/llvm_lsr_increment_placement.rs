use llparse::llvm_ir::{BlockId, FunctionId, InstructionId, Module};
use llparse::llvm_passes::{self, IncrementPlacementError};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/lsr_increment_placement.ll");
fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn block(m: &Module, f: FunctionId, name: &str) -> BlockId {
    *m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| m.name(m.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
fn instruction(m: &Module, f: FunctionId, name: &str) -> InstructionId {
    m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| m.block(b).unwrap().instructions())
        .copied()
        .find(|&id| {
            m.instruction(id)
                .unwrap()
                .result
                .is_some_and(|v| m.name(v).unwrap() == Some(name))
        })
        .unwrap()
}
fn position(m: &Module, f: FunctionId, name: &str) -> InstructionId {
    if name == "speculative" {
        *m.block(block(m, f, "loop"))
            .unwrap()
            .instructions()
            .last()
            .unwrap()
    } else {
        instruction(m, f, "stop")
    }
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
        "llparse-increment-placement-{}-{}.ll",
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
fn constant_updates_move_only_when_the_point_reaches_every_use() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let functions: Vec<_> = m
        .functions()
        .map(|(f, data)| (f, m.name(data.value).unwrap().unwrap().to_owned()))
        .collect();
    for (f, name) in functions {
        let h = block(&m, f, "loop");
        let anchor = position(&m, f, &name);
        let id = instruction(&m, f, "next");
        let before = m.instruction(id).unwrap();
        let before = (
            before.result,
            before.operands().to_vec(),
            before.data().clone(),
            before.metadata().to_vec(),
        );
        let before_text = stable(&m);
        let expected = usize::from(matches!(
            name.as_str(),
            "add" | "commuted" | "subtract" | "speculative"
        ));
        let report = llvm_passes::place_lsr_increments(&mut m, h, anchor).unwrap();
        assert_eq!(report.moved_increments, expected, "{name}");
        let after = m.instruction(id).unwrap();
        assert_eq!(after.result, before.0);
        assert_eq!(after.operands(), before.1);
        assert_eq!(after.data(), &before.2);
        assert_eq!(after.metadata(), before.3);
        if expected == 0 {
            assert_eq!(stable(&m), before_text, "{name}");
        } else {
            assert_eq!(after.parent, m.instruction(anchor).unwrap().parent);
        }
        assert!(
            !llvm_passes::place_lsr_increments(&mut m, h, anchor)
                .unwrap()
                .changed()
        );
    }
    llvm_check(&stable(&m), false);
}

#[test]
fn a_debug_operand_conservatively_retains_the_increment_at_its_source() {
    let source = SOURCE
        .split("define i8 @commuted")
        .next()
        .unwrap()
        .replace("i1 %enter) {", "i1 %enter) !dbg !5 {")
        .replace(
            "  %next = add i8 %iv, 1",
            "  %next = add i8 %iv, 1\n  #dbg_value(i8 %next, !10, !DIExpression(), !7)",
        );
    let debug = include_str!("../fixtures/value_graph_rewrite.ll")
        .split("!llvm.dbg.cu")
        .nth(1)
        .unwrap()
        .replace("size: 32", "size: 8")
        .replace("name: \"scale\"", "name: \"add\"");
    let mut m = llvm_parse::parse_module(&(source + "!llvm.dbg.cu" + &debug)).unwrap();
    let f = function(&m, "add");
    let h = block(&m, f, "loop");
    let anchor = position(&m, f, "add");
    let before = stable(&m);
    assert!(
        !llvm_passes::place_lsr_increments(&mut m, h, anchor)
            .unwrap()
            .changed()
    );
    assert_eq!(stable(&m), before);
    llvm_check(&before, false);
}

#[test]
fn invalid_loop_or_position_errors_preserve_the_module() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "add");
    let h = block(&m, f, "loop");
    let anchor = position(&m, f, "add");
    let entry = block(&m, f, "entry");
    let phi = instruction(&m, f, "iv");
    let outside = *m
        .block(block(&m, f, "exit"))
        .unwrap()
        .instructions()
        .last()
        .unwrap();
    let other = position(&m, function(&m, "commuted"), "commuted");
    let before = stable(&m);
    assert_eq!(
        llvm_passes::place_lsr_increments(&mut m, entry, anchor),
        Err(IncrementPlacementError::InvalidLoop(entry))
    );
    for invalid in [phi, outside] {
        assert_eq!(
            llvm_passes::place_lsr_increments(&mut m, h, invalid),
            Err(IncrementPlacementError::InvalidPosition(invalid))
        );
    }
    assert_eq!(
        llvm_passes::place_lsr_increments(&mut m, h, other),
        Err(IncrementPlacementError::Ir(
            llparse::llvm_ir::IrError::CrossFunction
        ))
    );
    assert_eq!(stable(&m), before);
}

#[test]
fn moved_updates_execute_like_originals_including_unused_speculated_poison() {
    let names = [
        "add",
        "commuted",
        "subtract",
        "reversed_subtract",
        "variable_step",
        "early_use",
        "same_block",
        "bypass_edge",
        "speculative",
    ];
    for pipeline in [false, true] {
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        for name in names {
            let f = function(&m, name);
            let h = block(&m, f, "loop");
            let anchor = position(&m, f, name);
            if pipeline {
                llvm_passes::x86_strength_reduce(&mut m, f).unwrap();
            } else {
                llvm_passes::place_lsr_increments(&mut m, h, anchor).unwrap();
            }
        }
        let mut text = stable(&m);
        text.push_str(&SOURCE.replace('@', "@original_"));
        text.push_str("\ndefine i32 @main() {\nentry:\n");
        let mut count = 0;
        for name in names {
            for n in 0..8 {
                for enter in [false, true] {
                    for seed in 0..16 {
                        let start = if name == "speculative" && enter {
                            seed * 4 - 32
                        } else {
                            seed * 17 - 128
                        };
                        let step = seed * 13 - 91;
                        let args = format!("i8 {start}, i8 {step}, i8 {n}, i1 {enter}");
                        text.push_str(&format!(" %old{count} = call i8 @original_{name}({args})\n %new{count} = call i8 @{name}({args})\n %ok{count} = icmp eq i8 %old{count}, %new{count}\n %all{count} = and i1 {}, %ok{count}\n",if count==0 {"true".into()}else{format!("%all{}",count-1)}));
                        count += 1;
                    }
                }
            }
        }
        assert_eq!(count, 2304);
        text.push_str(&format!(
            " %status = select i1 %all{}, i32 0, i32 1\n ret i32 %status\n}}\n",
            count - 1
        ));
        llvm_check(&text, true);
    }
}

#[test]
fn retired_counters_do_not_report_unnecessary_motion() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "add");
    let next = instruction(&m, f, "next");
    let report = llvm_passes::x86_strength_reduce(&mut m, f).unwrap();
    assert!(m.instruction(next).is_err());
    assert!(report.loops.iter().all(|loop_| {
        loop_
            .increment_placement
            .as_ref()
            .is_some_and(|p| !p.changed())
    }));
    assert!(report.changed());
    llvm_check(&stable(&m), false);
}

#[test]
fn dead_users_do_not_block_final_increment_placement() {
    let source = SOURCE
        .split("define i8 @commuted")
        .next()
        .unwrap()
        .replace(
            "  %next = add i8 %iv, 1",
            "  call void @observe(i8 %iv)\n  %next = add i8 %iv, 1\n  %dead = add i8 %next, 0",
        )
        .replace("ret i8 %iv", "ret i8 0");
    let mut m =
        llvm_parse::parse_module(&("declare void @observe(i8)\n".to_owned() + &source)).unwrap();
    let f = function(&m, "add");
    let next = instruction(&m, f, "next");
    let old_block = m.instruction(next).unwrap().parent;
    let report = llvm_passes::x86_strength_reduce(&mut m, f).unwrap();
    let latch = block(&m, f, "latch");
    assert_ne!(old_block, latch);
    assert_eq!(m.instruction(next).unwrap().parent, latch);
    assert!(
        report.loops[0]
            .increment_placement
            .as_ref()
            .unwrap()
            .changed()
    );
    llvm_check(&stable(&m), false);
}
