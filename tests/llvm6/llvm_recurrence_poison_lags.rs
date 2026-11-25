use llparse::llvm_analysis::recurrence::LoopRecurrences;
use llparse::llvm_ir::{BlockId, FunctionId, Module, ValueId};
use llparse::{llvm_parse, llvm_print, llvm_transform};
const SOURCE: &str = include_str!("../fixtures/recurrence_poison_lag.ll");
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
fn value(m: &Module, f: FunctionId, name: &str) -> ValueId {
    m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| m.block(b).unwrap().instructions())
        .filter_map(|&i| m.instruction(i).unwrap().result)
        .find(|&v| m.name(v).unwrap() == Some(name))
        .unwrap()
}
#[test]
#[ignore = "Python's `_shifted` makes the lag a strict recurrence (TODO_PYTHON.md, shifted phis and poison)"]
fn poison_recovering_lags_stay_opaque_in_both_query_orders() {
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    for (name, header, late, current) in [
        ("poison_lag", "loop", "t", "q"),
        ("nested_poison_lag", "inner", "late", "current"),
    ] {
        let f = function(&m, name);
        let h = block(&m, f, header);
        for reverse in [false, true] {
            let mut analysis =
                LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
            if reverse {
                assert!(
                    analysis
                        .describe(h, value(&m, f, current))
                        .unwrap()
                        .is_some()
                );
            }
            assert!(
                analysis.describe(h, value(&m, f, late)).unwrap().is_none(),
                "{name}"
            );
            assert!(
                analysis
                    .describe_any(h, value(&m, f, late))
                    .unwrap()
                    .is_some()
            );
            assert!(
                analysis
                    .describe(h, value(&m, f, current))
                    .unwrap()
                    .is_some()
            );
        }
    }
}
#[test]
fn noundef_or_frozen_strides_keep_the_shifted_affine_description() {
    let source = SOURCE
        .split("define i64 @nested_poison_lag")
        .next()
        .unwrap();
    for source in [
        source.replace("i64 %x)", "i64 noundef %x)"),
        source
            .replace(
                "entry:\n  br label %loop",
                "entry:\n  %safe = freeze i64 %x\n  br label %loop",
            )
            .replace("i64 [%x,", "i64 [%safe,")
            .replace(", %x\n", ", %safe\n"),
    ] {
        let m = llvm_parse::parse_module(&source).unwrap();
        let f = function(&m, "poison_lag");
        let h = block(&m, f, "loop");
        let mut analysis =
            LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
        assert!(analysis.describe(h, value(&m, f, "t")).unwrap().is_some());
    }
}
#[test]
fn the_primary_pass_preserves_defined_recovered_values_with_a_poison_argument() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    for name in ["poison_lag", "nested_poison_lag"] {
        let f = function(&m, name);
        llvm_transform::x86_strength_reduce(&mut m, f).unwrap();
    }
    let mut text = llvm_print::print_module(&m).unwrap();
    text.push_str("\ndefine i32 @main(){\n %a = call i64 @poison_lag(i64 poison)\n %b = call i64 @nested_poison_lag(i64 poison, i1 false)\n %ok.a = icmp eq i64 %a, 0\n %ok.b = icmp eq i64 %b, 0\n %ok = and i1 %ok.a, %ok.b\n %status = select i1 %ok, i32 0, i32 1\n ret i32 %status\n}\n");
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    let path = std::env::temp_dir().join(format!("llparse-poison-lags-{}.ll", std::process::id()));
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
    std::fs::remove_file(path).unwrap();
}
