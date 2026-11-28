//! Debug information (Python `test/unit/test_debug_code_invariance.py`,
//! `test_debug_properties.py` and `test_dwarf_reader.py`): it must not change code, the
//! transfer keeps what the records say on the function, and the DWARF writer's output reads
//! back. The tests that assemble use `$LLPARSE_AS` (GNU as or LLVM's `llvm-mc`), or GNU as on
//! PATH, and are skipped without one.
use llparse::debuginfo::die::{Dies, Value};
use llparse::debuginfo::dwarf::{AT, ATE, TAG};
use llparse::debuginfo::emit::{EncodedUnit, write_units};
use llparse::debuginfo::verify::dump_object;
use llparse::driver::{self, Options, Selection};
use llparse::hash::HashMap;
use llparse::x86::debug_info::{X86DebugTarget, code_lines};
use std::path::{Path, PathBuf};

fn python_test(path: &str) -> String {
    let path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("python/test")
        .join(path);
    std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()))
}

fn assemble(selection: Selection, text: &str) -> String {
    driver::compile_llvm(
        text,
        &Options {
            selection,
            ..Options::default()
        },
    )
    .unwrap()
}

#[test]
fn stripping_debug_info_leaves_the_code() {
    for name in ["debuginfo/types.ll", "debuginfo/cxx_dwarf4.ll"] {
        let text = python_test(name);
        let with_debug = assemble(Selection::default(), &text);
        assert!(with_debug.contains(".section\t.debug_info"), "{name}");
        let stripped = assemble(
            Selection {
                strip_debug_info: true,
                ..Selection::default()
            },
            &text,
        );
        assert!(!stripped.contains(".debug_"), "{name}");
        assert_eq!(code_lines(&with_debug), code_lines(&stripped), "{name}");
    }
}

#[test]
fn debug_records_name_variables_and_transfer_to_no_operation() {
    let mir = driver::compile_llvm(
        &python_test("llvm_parse/debug_records.ll"),
        &Options {
            functions: vec!["records".into()],
            selection: Selection {
                stop_after: Some("isel.llvm2mir.llvm2mir".into()),
                ..Selection::default()
            },
        },
    )
    .unwrap();
    assert!(mir.contains("  debug !6 variables [!1]\n"), "{mir}");
    assert!(
        !mir.contains("dbg_record") && !mir.contains("metadata_as_value"),
        "{mir}"
    );
    // The data holds the nodes the entry names, and reads back.
    assert!(mir.contains("\n!6 = distinct !DISubprogram("), "{mir}");
    let again = driver::run_mir(&mir, &Options::default()).unwrap();
    assert!(again.contains("  debug !6 variables [!1]\n"), "{again}");
}

#[test]
fn transferred_debug_entries_read_back() {
    for name in ["debuginfo/types.ll", "debuginfo/cxx_dwarf4.ll"] {
        let mir = assemble(
            Selection {
                stop_after: Some("isel.llvm2mir.llvm2mir".into()),
                ..Selection::default()
            },
            &python_test(name),
        );
        assert!(mir.contains("\n  debug !"), "{name}");
        assert!(mir.contains("!llvm.dbg.cu = !{"), "{name}");
        // The debug entries and the metadata read back (the reprint leaves out intrinsics'
        // declarations, which no function refers to any more).
        let debug = |text: &str| -> Vec<String> {
            text.lines()
                .filter(|line| line.starts_with('!') || line.starts_with("  debug "))
                .map(str::to_string)
                .collect()
        };
        let again = driver::run_mir(&mir, &Options::default()).unwrap();
        assert_eq!(debug(&again), debug(&mir), "{name}");
    }
}

#[test]
fn a_debug_entry_needs_its_node_in_the_data() {
    let text = "target triple = \"x86_64-unknown-linux-gnu\"\ntarget datalayout = \"e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128\"\ndata {\n@g = global i32 0\n}\ng = import generic\n\
                func @f {\n  debug !7\n  ^entry(%0:state):\n    g.return\n    > ^exit %0\n  \
                ^exit(%1:state):\n}\n";
    let error = driver::run_mir(text, &Options::default()).unwrap_err();
    assert!(
        error.to_string().contains("!7 is not in the module's data"),
        "{error}"
    );
}

#[test]
fn leb128() {
    use llparse::debuginfo::leb128::{sleb128, uleb128};
    assert_eq!(uleb128(0), [0x00]);
    assert_eq!(uleb128(127), [0x7f]);
    assert_eq!(uleb128(300), [0xac, 0x02]);
    assert_eq!(sleb128(-1), [0x7f]);
    assert_eq!(sleb128(63), [0x3f]);
    assert_eq!(sleb128(64), [0xc0, 0x00]);
    assert_eq!(sleb128(-129), [0xff, 0x7e]);
}

/// A unit made by hand: a base type, a pointer to it, and a function with a parameter.
fn hand_unit() -> EncodedUnit {
    let mut dies = Dies::default();
    let unit = dies.new_die(TAG.get("compile_unit"), None);
    dies.add(unit, AT.get("name"), Value::String(b"hand.c".to_vec()));
    dies.add(unit, AT.get("low_pc"), Value::Address("f".into()));
    let length = || Value::Length {
        end: ".Lfunc_end0".into(),
        begin: "f".into(),
    };
    dies.add(unit, AT.get("high_pc"), length());
    let integer = dies.child(unit, TAG.get("base_type"));
    dies.add(integer, AT.get("name"), Value::String(b"int".to_vec()));
    let signed = i128::from(ATE.get("signed"));
    dies.add(
        integer,
        AT.get("encoding"),
        Value::constant_form(signed, "data1"),
    );
    dies.add(integer, AT.get("byte_size"), Value::constant(4));
    let pointer = dies.child(unit, TAG.get("pointer_type"));
    dies.add(pointer, AT.get("type"), Value::Reference(integer));
    let function = dies.child(unit, TAG.get("subprogram"));
    dies.add(function, AT.get("low_pc"), Value::Address("f".into()));
    dies.add(function, AT.get("high_pc"), length());
    dies.add(function, AT.get("name"), Value::String(b"f".to_vec()));
    dies.add(function, AT.get("type"), Value::Reference(pointer));
    dies.add(function, AT.get("external"), Value::Flag);
    let parameter = dies.child(function, TAG.get("formal_parameter"));
    dies.add(parameter, AT.get("name"), Value::String(b"n".to_vec()));
    dies.add(
        parameter,
        AT.get("const_value"),
        Value::constant_form(-5, "sdata"),
    );
    dies.add(parameter, AT.get("type"), Value::Reference(integer));
    EncodedUnit {
        dies,
        root: unit,
        ranges: None,
    }
}

fn hand_assembly(version: i128, unit: EncodedUnit, prologue: &str) -> String {
    let mut out = prologue.to_string();
    let names = HashMap::default();
    write_units(
        &mut out,
        &mut [unit],
        version,
        &X86DebugTarget { symbols: &names },
    );
    out
}

const FUNCTION: &str =
    ".text\n.globl\tf\n.type\tf,@function\nf:\n\tretq\n.Lfunc_end0:\n.size\tf, .Lfunc_end0-f\n";

/// The assembler `--dwarf-dump` runs, if there is one here.
fn assembler() -> Option<(PathBuf, bool)> {
    if let Some(path) = std::env::var_os("LLPARSE_AS") {
        let path = PathBuf::from(path);
        let mc = path
            .file_name()
            .is_some_and(|n| n.to_string_lossy().contains("llvm-mc"));
        return Some((path, mc));
    }
    let version = std::process::Command::new("as")
        .arg("--version")
        .output()
        .ok()?;
    String::from_utf8_lossy(&version.stdout)
        .contains("GNU assembler")
        .then(|| (PathBuf::from("as"), false))
}

fn dump(assembly: &str, name: &str) -> Option<String> {
    let Some((assembler, mc)) = assembler() else {
        eprintln!("skipped: needs $LLPARSE_AS or GNU as");
        return None;
    };
    let directory =
        std::env::temp_dir().join(format!("llparse-dwarf-test-{}-{name}", std::process::id()));
    std::fs::create_dir_all(&directory).unwrap();
    let (source, object) = (directory.join("hand.s"), directory.join("hand.o"));
    std::fs::write(&source, assembly).unwrap();
    let mut command = std::process::Command::new(assembler);
    if mc {
        command.args(["-triple=x86_64-unknown-linux-gnu", "-filetype=obj"]);
    } else {
        command.args(["--64", "--nocompress-debug-sections"]);
    }
    let status = command
        .arg("-o")
        .arg(&object)
        .arg(&source)
        .status()
        .unwrap();
    assert!(status.success());
    let dump = dump_object(&std::fs::read(&object).unwrap());
    std::fs::remove_dir_all(&directory).unwrap();
    Some(dump)
}

#[test]
fn written_unit_reads_back() {
    for version in [4, 5] {
        let Some(dump) = dump(
            &hand_assembly(version, hand_unit(), FUNCTION),
            &format!("v{version}"),
        ) else {
            return;
        };
        assert_eq!(
            dump,
            format!(
                "unit DWARF {version}, 8-byte addresses
DW_TAG_compile_unit
  DW_AT_name \"hand.c\"
  DW_AT_low_pc f
  DW_AT_high_pc end of f
  DW_TAG_base_type
    DW_AT_name \"int\"
    DW_AT_encoding DW_ATE_signed
    DW_AT_byte_size 4
  DW_TAG_pointer_type
    DW_AT_type -> DW_TAG_base_type \"int\"
  DW_TAG_subprogram
    DW_AT_low_pc f
    DW_AT_high_pc end of f
    DW_AT_name \"f\"
    DW_AT_type -> DW_TAG_pointer_type -> DW_TAG_base_type \"int\"
    DW_AT_external true
    DW_TAG_formal_parameter
      DW_AT_name \"n\"
      DW_AT_const_value -5
      DW_AT_type -> DW_TAG_base_type \"int\"
"
            )
        );
    }
}

#[test]
fn abbreviations_are_shared() {
    let assembly = hand_assembly(5, hand_unit(), FUNCTION);
    let codes: Vec<&str> = assembly
        .lines()
        .filter(|line| line.ends_with("\t# Abbreviation Code"))
        .map(|line| {
            line.trim_start_matches("\t.uleb128\t")
                .split('\t')
                .next()
                .unwrap()
        })
        .collect();
    // The unit, the base type, the pointer, the subprogram, the parameter.
    assert_eq!(codes, ["1", "2", "3", "4", "5"]);
}

#[test]
fn verifier_finds_a_dangling_reference() {
    let assembly = hand_assembly(5, hand_unit(), FUNCTION);
    let line = assembly
        .lines()
        .find(|line| line.starts_with("\t.long\t0x") && line.ends_with("\t# DW_AT_type"))
        .unwrap();
    let broken = assembly.replacen(line, "\t.long\t0x3\t# DW_AT_type", 1);
    let Some(dump) = dump(&broken, "dangling") else {
        return;
    };
    assert!(dump.contains("refers to 0x3, which is no DIE"), "{dump}");
    assert!(dump.contains("-> <invalid reference>"), "{dump}");
}

#[test]
fn verifier_finds_a_file_without_a_line_table() {
    let mut unit = hand_unit();
    let integer = unit.dies.dies[unit.root].children[0];
    unit.dies
        .add(integer, AT.get("decl_file"), Value::constant(1));
    let assembly = hand_assembly(5, unit, ".text\nf:\n\tretq\n.Lfunc_end0:\n");
    let Some(dump) = dump(&assembly, "file") else {
        return;
    };
    assert!(
        dump.contains("DW_AT_decl_file: the unit has no line table"),
        "{dump}"
    );
}
