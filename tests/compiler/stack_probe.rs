//! Python's `test/x86/emit/cg.stack_probe.t`, but for its last part, which runs the probes on a
//! protected stack and needs Linux.

use std::path::Path;
use std::process::Command;

fn compile(arguments: &[&str], input: &Path) -> String {
    let output = Command::new(env!("CARGO_BIN_EXE_cg_test"))
        .args(arguments)
        .arg(input)
        .output()
        .unwrap();
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
    String::from_utf8(output.stdout).unwrap()
}

/// The text of `function` in `assembly`, from its label to its size.
fn function_text<'a>(assembly: &'a str, function: &str) -> &'a str {
    let start = assembly.find(&format!("\n{function}:")).unwrap();
    let text = &assembly[start..];
    &text[..text.find("\n.size").unwrap()]
}

#[test]
fn probes_touch_each_step() {
    let input = Path::new(env!("CARGO_MANIFEST_DIR")).join("python/test/x86/emit/stack_probe.ll");
    let probed = compile(&["--check-regalloc"], &input);
    assert_eq!(probed, compile(&["--reparse-after=all"], &input));
    // The CFA follows R11 through the loop, and RSP after it.
    let large = function_text(&probed, "large");
    for cfa in ["%r11, 36872", "%rsp, 36912"] {
        assert!(large.contains(&format!(".cfi_def_cfa {cfa}\n")), "{large}");
    }
    let custom = function_text(&probed, "custom_step");
    let steps = custom
        .lines()
        .filter(|line| line.contains("subq") && line.contains("$1024, %rsp"));
    assert_eq!(steps.count(), 2, "{custom}");

    // A frame below one step, and one that asks for no probes, are as without the attribute.
    let text = std::fs::read_to_string(&input).unwrap();
    let directory = std::env::temp_dir().join(format!("stack_probe_{}", std::process::id()));
    std::fs::create_dir_all(&directory).unwrap();
    let plain = directory.join("plain.ll");
    std::fs::write(&plain, text.replace(" \"probe-stack\"=\"inline-asm\"", "")).unwrap();
    let plain = compile(&[], &plain);
    for function in ["small", "disabled"] {
        assert_eq!(
            function_text(&probed, function),
            function_text(&plain, function)
        );
    }
    assert_ne!(
        function_text(&probed, "fixed"),
        function_text(&plain, "fixed")
    );
    let _ = std::fs::remove_dir_all(&directory);
}
