use llparse::llvm_ir::{BlockId, IrError, Module, Opcode};
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/landingpad_split.ll");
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
    let output = child.wait_with_output().unwrap();
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
}
#[test]
fn clones_unwind_dispatch_and_preserves_existing_phi_and_exception_identities() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    llvm_check(&stable(&m));
    let handler = block(&m, "handler");
    let function = m.block(handler).unwrap().parent;
    let order = m.function(function).unwrap().blocks().to_vec();
    let original = m.block(handler).unwrap().instructions().to_vec();
    let phi = original[0];
    let pad = original[1];
    let slots = m.instruction(phi).unwrap().operands().to_vec();
    let pad_result = m.instruction(pad).unwrap().result.unwrap();
    let uses = m.uses(pad_result).unwrap().to_vec();
    let pad_data = m.instruction(pad).unwrap().data().clone();
    let pad_metadata = m.instruction(pad).unwrap().metadata().to_vec();
    let sources = [block(&m, "a"), block(&m, "b")];
    let source_slots: Vec<_> = sources
        .iter()
        .map(|&b| {
            m.instruction(*m.block(b).unwrap().instructions().last().unwrap())
                .unwrap()
                .operands()
                .to_vec()
        })
        .collect();
    let splits = m.split_landingpad_predecessors(handler).unwrap();
    assert_eq!(splits.len(), 2);
    assert_eq!(m.block(handler).unwrap().instructions(), original);
    assert_eq!(m.instruction(phi).unwrap().operands(), slots);
    assert_eq!(m.instruction(pad).unwrap().opcode, Opcode::Phi);
    assert_eq!(m.instruction(pad).unwrap().result, Some(pad_result));
    assert_eq!(m.name_str(pad_result).unwrap(), Some("pad"));
    assert_eq!(m.uses(pad_result).unwrap(), uses);
    for (index, split) in splits.iter().enumerate() {
        assert_eq!(split.source, sources[index]);
        assert_eq!(m.successors(split.source).unwrap()[1], split.block);
        assert_eq!(m.successors(split.block).unwrap(), [handler]);
        let clone = m.instruction(split.landing_pad).unwrap();
        assert_eq!(clone.opcode, Opcode::LandingPad);
        assert_eq!(clone.data(), pad_data);
        assert_eq!(clone.metadata(), pad_metadata);
        assert_eq!(
            m.instruction(
                *m.block(split.source)
                    .unwrap()
                    .instructions()
                    .last()
                    .unwrap()
            )
            .unwrap()
            .operands(),
            source_slots[index]
        );
        assert_eq!(
            m.phi_incoming_edge(slots[2 * index]).unwrap().source,
            split.block
        );
    }
    let new_blocks: Vec<_> = splits.iter().map(|s| s.block).collect();
    assert_eq!(
        m.function(function)
            .unwrap()
            .blocks()
            .iter()
            .copied()
            .filter(|b| !new_blocks.contains(b))
            .collect::<Vec<_>>(),
        order
    );
    llvm_check(&stable(&m));
    let before = format!("{m:?}");
    assert_eq!(
        m.split_landingpad_predecessors(handler),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(format!("{m:?}"), before);
}

#[test]
fn rejects_non_landingpad_blocks_without_changes() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let entry = block(&m, "entry");
    let before = format!("{m:?}");
    assert_eq!(
        m.split_landingpad_predecessors(entry),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(format!("{m:?}"), before);
}

#[test]
fn actual_cpp_exceptions_follow_the_same_predecessor_and_catch_value() {
    let (Some(opt), Some(cxx)) = (std::env::var_os("LLVM_OPT"), std::env::var_os("LLVM_CXX"))
    else {
        return;
    };
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let handler = block(&m, "handler");
    m.split_landingpad_predecessors(handler).unwrap();
    let mut text = stable(&m);
    text.push_str(&SOURCE[SOURCE.find("define i32 @f").unwrap()..].replace("@f(", "@original_f("));
    text.push_str("\ndefine i32 @main() {\nentry:\n");
    let mut count = 0;
    for x in [i32::MIN, -17, -1, 0, 1, 17, i32::MAX] {
        for c in [false, true] {
            let argument = if c { x } else { x.wrapping_neg() };
            let expected = if argument < 0 {
                argument.wrapping_add(if c { 11 } else { 22 })
            } else {
                argument
            };
            text.push_str(&format!(" %a{count}=call i32 @f(i1 {c},i32 {x})\n %b{count}=call i32 @original_f(i1 {c},i32 {x})\n %eq{count}=icmp eq i32 %a{count},%b{count}\n %value{count}=icmp eq i32 %a{count},{expected}\n %ok{count}=and i1 %eq{count},%value{count}\n %all{count}=and i1 {},%ok{count}\n", if count == 0 {"true".into()} else {format!("%all{}",count-1)}));
            count += 1;
        }
    }
    text.push_str(&format!(
        " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
        count - 1
    ));
    llvm_check(&text);
    let dir =
        std::env::temp_dir().join(format!("llparse-landingpad-execute-{}", std::process::id()));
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
fn single_predecessor_keeps_catch_filter_clauses_and_valid_attachment_facts() {
    let source = format!(
        "{}\n!0 = !{{!\"pad marker\"}}\n!1 = !{{i32 7}}\n",
        include_str!("../fixtures/value_graph_landingpad.ll").replace(
            "filter [1 x ptr] [ptr @typeinfo]",
            "filter [1 x ptr] [ptr @typeinfo], !annotation !0, !custom !1"
        )
    );
    let mut m = llvm_parse::parse_module(&source).unwrap();
    llvm_check(&stable(&m));
    let handler = block(&m, "exception");
    let pad = m.block(handler).unwrap().instructions()[0];
    let data = m.instruction(pad).unwrap().data().clone();
    let operands: Vec<_> = m
        .instruction(pad)
        .unwrap()
        .operands()
        .iter()
        .map(|&slot| m.operand(slot).unwrap().value)
        .collect();
    let metadata = m.instruction(pad).unwrap().metadata().to_vec();
    let splits = m.split_landingpad_predecessors(handler).unwrap();
    assert_eq!(splits.len(), 1);
    let clone = m.instruction(splits[0].landing_pad).unwrap();
    assert_eq!(clone.data(), data);
    assert_eq!(clone.metadata(), metadata);
    assert_eq!(
        clone
            .operands()
            .iter()
            .map(|&slot| m.operand(slot).unwrap().value)
            .collect::<Vec<_>>(),
        operands
    );
    assert_eq!(m.instruction(pad).unwrap().metadata().len(), 1);
    assert_eq!(
        m.metadata_kinds
            .name(m.instruction(pad).unwrap().metadata()[0].kind),
        b"annotation"
    );
    assert_eq!(
        m.instruction(pad).unwrap().phi_incomings().unwrap().len(),
        1
    );
    llvm_check(&stable(&m));
}

#[test]
fn rejects_empty_landingpads_and_windows_funclets_without_changes() {
    for source in [
        r#"
declare i32 @__gxx_personality_v0(...)
define void @f() personality ptr @__gxx_personality_v0 {
entry:
  ret void
handler:
  %pad = landingpad {ptr, i32} cleanup
  resume {ptr, i32} %pad
}
"#,
        r#"
declare i32 @__CxxFrameHandler3(...)
declare void @callee()
define void @f() personality ptr @__CxxFrameHandler3 {
entry:
  invoke void @callee() to label %normal unwind label %handler
normal:
  ret void
handler:
  %pad = cleanuppad within none []
  cleanupret from %pad unwind to caller
}
"#,
    ] {
        let mut m = llvm_parse::parse_module(source).unwrap();
        llvm_check(&stable(&m));
        let handler = block(&m, "handler");
        let before = format!("{m:?}");
        assert_eq!(
            m.split_landingpad_predecessors(handler),
            Err(IrError::InvalidEdgeSplit)
        );
        assert_eq!(format!("{m:?}"), before);
    }
}
