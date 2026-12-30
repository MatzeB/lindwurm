//! Debug information (Python `test/unit/test_debug_code_invariance.py`,
//! `test_debug_properties.py` and `test_dwarf_reader.py`): it must not change code, the
//! transfer keeps what the records say on the function, and the DWARF writer's output reads
//! back. The tests that assemble use `$LLPARSE_AS` (GNU as or LLVM's `llvm-mc`), or GNU as on
//! PATH, and are skipped without one.
use llparse::debuginfo::die::{Dies, Part, Value};
use llparse::debuginfo::dump::UnitContext;
use llparse::debuginfo::dwarf::{AT, ATE, FORM, TAG};
use llparse::debuginfo::emit::{EncodedUnit, SplitUnit, write_split_units, write_units};
use llparse::debuginfo::reader::{AttributeValue, read_object, read_units};
use llparse::debuginfo::verify::{code_lines, dump_object};
use llparse::driver::{self, Options, Selection};
use llparse::hash::HashMap;
use llparse::x86::debug_info::debug_target;
use llparse::x86::policy::ObjectFormat;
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
    .into_utf8()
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
fn split_dwarf_leaves_the_code() {
    for name in ["debuginfo/split_dwarf.ll", "debuginfo/split_dwarf4.ll"] {
        let text = python_test(name);
        let split = assemble(
            Selection {
                split_dwarf_file: Some("out.dwo".into()),
                ..Selection::default()
            },
            &text,
        );
        assert!(split.contains(".section\t.debug_info.dwo"), "{name}");
        let stripped = assemble(
            Selection {
                strip_debug_info: true,
                ..Selection::default()
            },
            &text,
        );
        assert_eq!(code_lines(&split), code_lines(&stripped), "{name}");
    }
}

/// What LLVMs later than the schema's write: the `enumKind` of an enumeration, which Python
/// leaves out of the DWARF, and the bit extraction of a variable in part of a register.
#[test]
fn later_fields_and_operations_are_accepted() {
    let asm = assemble(
        Selection::default(),
        r#"target triple = "x86_64-unknown-linux-gnu"
define i64 @f(i64 %x) !dbg !5 {
  #dbg_value(i64 %x, !8, !DIExpression(DW_OP_LLVM_extract_bits_sext, 0, 8), !10)
  #dbg_value(i64 %x, !8, !DIExpression(DW_OP_LLVM_extract_bits_zext, 8, 8), !10)
  ret i64 %x, !dbg !10
}
!llvm.dbg.cu = !{!0}
!llvm.module.flags = !{!2, !3}
!0 = distinct !DICompileUnit(language: DW_LANG_C11, file: !1, emissionKind: FullDebug, enums: !4)
!1 = !DIFile(filename: "a.c", directory: "/tmp")
!2 = !{i32 7, !"Dwarf Version", i32 5}
!3 = !{i32 2, !"Debug Info Version", i32 3}
!4 = !{!9, !11}
!5 = distinct !DISubprogram(name: "f", scope: !1, file: !1, line: 1, type: !6, spFlags: DISPFlagDefinition, unit: !0)
!6 = !DISubroutineType(types: !7)
!7 = !{!12, !12}
!8 = !DILocalVariable(name: "c", arg: 1, scope: !5, file: !1, line: 1, type: !9)
!9 = !DICompositeType(tag: DW_TAG_enumeration_type, name: "color", file: !1, line: 1, baseType: !12, size: 32, elements: !13, enumKind: DW_APPLE_ENUM_KIND_Closed)
!10 = !DILocation(line: 1, scope: !5)
!11 = !DICompositeType(tag: DW_TAG_enumeration_type, name: "shade", file: !1, line: 2, baseType: !12, size: 32, elements: !13, enumKind: DW_APPLE_ENUM_KIND_Open)
!12 = !DIBasicType(name: "unsigned int", size: 32, encoding: DW_ATE_unsigned)
!13 = !{}
"#,
    );
    for name in ["color", "shade"] {
        assert!(asm.contains(&format!("\t.asciz\t\"{name}\"")), "{asm}");
    }
}

#[test]
fn mixed_md5_table_has_no_checksums() {
    let asm = assemble(Selection::default(), &python_test("debuginfo/mixed_md5.ll"));
    let files: Vec<&str> = asm
        .lines()
        .map(str::trim_start)
        .filter(|line| {
            line.strip_prefix(".file\t")
                .is_some_and(|rest| rest.starts_with(|c: char| c.is_ascii_digit()))
        })
        .collect();
    assert_eq!(
        files,
        [
            ".file\t0 \"/src\" \"main.c\"",
            ".file\t1 \"/src\" \"header.h\""
        ]
    );
}

#[test]
fn debug_records_name_variables_and_transfer_to_no_operation() {
    let mir = driver::compile_llvm(
        python_test("llvm_parse/debug_records.ll"),
        &Options {
            functions: vec!["records".into()],
            selection: Selection {
                stop_after: Some("isel.llvm2mir.llvm2mir".into()),
                ..Selection::default()
            },
        },
    )
    .unwrap()
    .into_utf8()
    .unwrap();
    assert!(mir.contains("  debug !6 variables [!1]\n"), "{mir}");
    assert!(
        !mir.contains("dbg_record") && !mir.contains("metadata_as_value"),
        "{mir}"
    );
    // The data holds the nodes the entry names, and reads back.
    assert!(mir.contains("\n!6 = distinct !DISubprogram("), "{mir}");
    let again = driver::run_mir(&mir, &Options::default())
        .unwrap()
        .into_utf8()
        .unwrap();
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
        let again = driver::run_mir(&mir, &Options::default())
            .unwrap()
            .into_utf8()
            .unwrap();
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
    let mut out = llparse::bytes::ByteString::from(prologue);
    let names = HashMap::default();
    write_units(
        &mut out,
        &mut [unit],
        version,
        &debug_target(&names, ObjectFormat::Elf).unwrap(),
    );
    out.to_str().expect("ASCII assembly").to_string()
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
    let object = assemble_object(assembly, name)?;
    Some(dump_object(&object).into_utf8().unwrap())
}

/// The object the assembler makes of `assembly`, None without an assembler.
fn assemble_object(assembly: &str, name: &str) -> Option<Vec<u8>> {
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
    let object = std::fs::read(&object).unwrap();
    std::fs::remove_dir_all(&directory).unwrap();
    Some(object)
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

/// `hand_unit()` as split DWARF: the skeleton has the code range and the .dwo name, the full
/// unit the rest, and a global's location.
fn split_assembly(version: i128) -> String {
    let EncodedUnit {
        mut dies,
        root: unit,
        ..
    } = hand_unit();
    dies.dies[unit].attributes = vec![(AT.get("name"), Value::String(b"hand.c".to_vec()))];
    let dwo_name = AT.get(if version >= 5 {
        "dwo_name"
    } else {
        "GNU_dwo_name"
    });
    dies.add(unit, dwo_name, Value::String(b"hand.dwo".to_vec()));
    let variable = dies.child(unit, TAG.get("variable"));
    dies.add(variable, AT.get("name"), Value::String(b"g".to_vec()));
    dies.add(
        variable,
        AT.get("location"),
        Value::Expression(vec![Part::AddressOperation("g".into())]),
    );
    let skeleton = dies.new_die(
        TAG.get(if version >= 5 {
            "skeleton_unit"
        } else {
            "compile_unit"
        }),
        None,
    );
    dies.add(skeleton, dwo_name, Value::String(b"hand.dwo".to_vec()));
    dies.add(skeleton, AT.get("low_pc"), Value::Address("f".into()));
    dies.add(
        skeleton,
        AT.get("high_pc"),
        Value::Length {
            end: ".Lfunc_end0".into(),
            begin: "f".into(),
        },
    );
    let mut out = llparse::bytes::ByteString::from(format!("{FUNCTION}.data\ng:\n\t.long\t0\n"));
    let names = HashMap::default();
    write_split_units(
        &mut out,
        &mut [SplitUnit {
            dies,
            skeleton,
            unit,
            ranges: None,
        }],
        version,
        &debug_target(&names, ObjectFormat::Elf).unwrap(),
    );
    out.to_str().expect("ASCII assembly").to_string()
}

#[test]
fn split_unit_reads_back() {
    for version in [4, 5] {
        let gnu = if version < 5 { "GNU_" } else { "" };
        let skeleton = if version >= 5 {
            "skeleton_unit"
        } else {
            "compile_unit"
        };
        let str_offsets_base = if version >= 5 {
            "\n  DW_AT_str_offsets_base <base>"
        } else {
            ""
        };
        let dwo_id = if version < 5 {
            "\n  DW_AT_GNU_dwo_id <dwo id>"
        } else {
            ""
        };
        let operation = if version >= 5 {
            "DW_OP_addrx"
        } else {
            "DW_OP_GNU_addr_index"
        };
        let Some(dump) = dump(&split_assembly(version), &format!("split{version}")) else {
            return;
        };
        let start = format!(
            "skeleton unit DWARF {version}, 8-byte addresses
DW_TAG_{skeleton}{str_offsets_base}
  DW_AT_{gnu}dwo_name \"hand.dwo\"{dwo_id}
  DW_AT_low_pc f
  DW_AT_high_pc end of f
  DW_AT_{gnu}addr_base <base>
split unit DWARF {version}, 8-byte addresses
DW_TAG_compile_unit
  DW_AT_name \"hand.c\"
  DW_AT_{gnu}dwo_name \"hand.dwo\"{dwo_id}
  DW_TAG_base_type
"
        );
        assert!(dump.starts_with(&start), "{dump}");
        assert!(
            dump.contains("  DW_TAG_subprogram\n    DW_AT_low_pc f\n    DW_AT_high_pc end of f\n"),
            "{dump}"
        );
        assert!(
            dump.contains(&format!("DW_AT_location ({operation} g)")),
            "{dump}"
        );
        assert!(!dump.contains("error"), "{dump}");
    }
}

/// Each version 5 skeleton has its own string offsets in the object, relocated against
/// `.debug_str`, after its line table's offset (Python
/// `test_split_skeletons_have_separate_string_offsets`).
#[test]
fn split_skeletons_have_separate_string_offsets() {
    let mut out = llparse::bytes::ByteString::from(
        ".section .debug_line,\"\",@progbits\n.Lline_table:\n".to_string(),
    );
    let names: [&[u8]; 2] = [b"one.dwo", b"two.dwo"];
    let mut units = Vec::new();
    for name in names {
        let mut dies = Dies::default();
        let skeleton = dies.new_die(TAG.get("skeleton_unit"), None);
        dies.add(
            skeleton,
            AT.get("stmt_list"),
            Value::SectionOffset(".Lline_table".into()),
        );
        dies.add(
            skeleton,
            AT.get("comp_dir"),
            Value::String(b"/src".to_vec()),
        );
        dies.add(skeleton, AT.get("dwo_name"), Value::String(name.to_vec()));
        let unit = dies.new_die(TAG.get("compile_unit"), None);
        dies.add(unit, AT.get("dwo_name"), Value::String(name.to_vec()));
        units.push(SplitUnit {
            dies,
            skeleton,
            unit,
            ranges: None,
        });
    }
    let symbols = HashMap::default();
    write_split_units(
        &mut out,
        &mut units,
        5,
        &debug_target(&symbols, ObjectFormat::Elf).unwrap(),
    );
    let Some(object) = assemble_object(out.to_str().unwrap(), "skeleton_strings") else {
        return;
    };
    let obj = read_object(&object).unwrap();
    let read = read_units(&obj).unwrap();
    let relocated = |name: &str| {
        obj.relocated
            .iter()
            .any(|s| s.as_bytes() == name.as_bytes())
    };
    assert!(relocated(".debug_str_offsets"));
    assert!(!relocated(".debug_str_offsets.dwo"));
    for ((unit, name), base) in read.iter().zip(names).zip([8, 24]) {
        let attributes: Vec<(u32, u32, i128)> = unit.dies[0]
            .attributes
            .iter()
            .map(|attribute| {
                let value = match &attribute.value {
                    AttributeValue::Integer(number) => *number,
                    AttributeValue::Target(target) => target.offset,
                    AttributeValue::Bytes(_) => panic!("bytes"),
                };
                (attribute.name, attribute.form, value)
            })
            .collect();
        assert_eq!(
            attributes,
            [
                (AT.get("stmt_list"), FORM.get("sec_offset"), 0),
                (AT.get("str_offsets_base"), FORM.get("sec_offset"), base),
                (AT.get("comp_dir"), FORM.get("strx1"), 0),
                (AT.get("dwo_name"), FORM.get("strx1"), 1),
                (AT.get("addr_base"), FORM.get("sec_offset"), 8),
            ]
        );
        let context = UnitContext {
            obj: &obj,
            unit,
            skeleton: None,
            files: None,
        };
        let string = |index| context.string(FORM.get("strx1"), &AttributeValue::Integer(index));
        assert_eq!(string(0), b"/src");
        assert_eq!(string(1), name);
    }
}

#[test]
fn verifier_finds_a_split_unit_without_skeleton() {
    let assembly = split_assembly(5);
    // Another DWO ID in the full unit's header than in the skeleton's.
    let first = assembly.find("# DWO ID").unwrap();
    let second = first + 1 + assembly[first + 1..].find("# DWO ID").unwrap();
    let line_start = assembly[..second].rfind('\n').unwrap() + 1;
    let broken = format!(
        "{}\t.quad\t1\t{}",
        &assembly[..line_start],
        &assembly[second..]
    );
    let Some(dump) = dump(&broken, "noskeleton") else {
        return;
    };
    assert!(dump.contains("split unit, no skeleton DWARF 5"), "{dump}");
    assert!(dump.contains("no skeleton unit has its DWO ID"), "{dump}");
}

#[test]
fn verifier_finds_relocations_in_dwo_sections() {
    let assembly = split_assembly(5).replace(
        ".long\t0\t# Offset Into Abbrev. Section\n\t.quad",
        ".long\t.Lsection_debug_abbrev_dwo\t# Offset Into Abbrev. Section\n\t.quad",
    );
    assert!(assembly.contains(".Lsection_debug_abbrev_dwo\t#"));
    let Some(dump) = dump(&assembly, "relocated") else {
        return;
    };
    assert!(
        dump.contains("error: .debug_info.dwo has relocations"),
        "{dump}"
    );
}

/// The dump of a fixture's DWARF, its lines without indentation; None without an assembler.
fn fixture_dump(name: &str, split: bool) -> Option<String> {
    let path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("tests/fixtures")
        .join(format!("{name}.ll"));
    let selection = Selection {
        split_dwarf_file: split.then(|| "out.dwo".into()),
        ..Selection::default()
    };
    let assembly = assemble(selection, &std::fs::read_to_string(path).unwrap());
    let dump = dump(&assembly, &format!("{name}-{split}"))?;
    let lines: Vec<&str> = dump.lines().map(str::trim).collect();
    Some(lines.join("\n") + "\n")
}

/// Template parameters and their values, as llc writes them (clang's output for enumerations of
/// several underlying types, 128-bit integers, floating point, addresses, null pointers and
/// nested packs).
#[test]
fn template_parameters_have_their_values() {
    for split in [false, true] {
        let Some(dump) = fixture_dump("debug_template_values", split) else {
            return;
        };
        for (ty, value) in [
            ("DW_TAG_enumeration_type \"U8\"", "200"),
            ("DW_TAG_enumeration_type \"I8\"", "-56"),
            ("DW_TAG_enumeration_type \"U64\"", "18446744073709551615"),
            ("DW_TAG_enumeration_type \"UT\"", "255"),
            (
                "DW_TAG_base_type \"__int128\"",
                "<00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 80>",
            ),
            (
                "DW_TAG_base_type \"unsigned __int128\"",
                "<ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff>",
            ),
            ("DW_TAG_base_type \"long\"", "-9223372036854775808"),
            ("DW_TAG_base_type \"bool\"", "1"),
            ("DW_TAG_base_type \"double\"", "13832806255468478464"),
            (
                "DW_TAG_base_type \"long double\"",
                "<00 00 00 00 00 00 00 80 ff bf>",
            ),
        ] {
            let found = dump.split("DW_TAG_template_value_parameter\n").any(|die| {
                die.starts_with(&format!("DW_AT_type -> {ty}\n"))
                    && die.contains(&format!("\nDW_AT_const_value {value}\n"))
            });
            assert!(found, "{ty} {value} (split: {split})\n{dump}");
        }
        for tag in [
            "DW_TAG_GNU_template_parameter_pack\nDW_AT_name \"A\"\n\
             DW_TAG_template_type_parameter\nDW_AT_type -> DW_TAG_base_type \"int\"\n",
            "DW_TAG_GNU_template_template_param\nDW_AT_GNU_template_name \"Pk\"\n",
        ] {
            assert!(dump.contains(tag), "{tag} (split: {split})\n{dump}");
        }
    }
}

/// Virtual bases, anonymous members, typedefs and constants of classes, and a function's template
/// parameters after its formal ones, as llc writes them.
#[test]
fn class_members_are_complete() {
    for split in [false, true] {
        let Some(dump) = fixture_dump("debug_class_members", split) else {
            return;
        };
        for part in [
            "DW_TAG_inheritance\nDW_AT_type -> DW_TAG_structure_type \"VB\"\n\
             DW_AT_data_member_location (DW_OP_dup, DW_OP_deref, DW_OP_constu 24, DW_OP_minus, \
             DW_OP_deref, DW_OP_plus)\nDW_AT_virtuality DW_VIRTUALITY_virtual\n",
            "DW_TAG_union_type\nDW_AT_export_symbols true\n",
            "DW_AT_name \"pub_t\"\nDW_AT_accessibility DW_ACCESS_public\n",
            "DW_AT_name \"prot_t\"\nDW_AT_accessibility DW_ACCESS_protected\n",
        ] {
            assert!(dump.contains(part), "{part} (split: {split})\n{dump}");
        }
        for (name, value) in [
            ("i", "4"),
            ("uc", "200"),
            ("sc", "-56"),
            ("b", "1"),
            ("d", "13832806255468478464"),
            ("e", "200"),
            ("ul", "18446744073709551615"),
        ] {
            let found = dump.split("\nDW_TAG_").any(|die| {
                die.contains(&format!("\nDW_AT_name \"{name}\"\n"))
                    && die.contains(&format!("\nDW_AT_const_value {value}"))
            });
            assert!(found, "{name} {value} (split: {split})\n{dump}");
        }
        let function = dump
            .split("DW_TAG_subprogram\n")
            .find(|die| die.contains("DW_AT_name \"tf<int, 3, long, char>\""))
            .expect("the function template's instance");
        let last_formal = function.rfind("DW_TAG_formal_parameter\n").unwrap();
        let first_template = function.find("DW_TAG_template_type_parameter\n").unwrap();
        assert!(last_formal < first_template, "{function}");
    }
}

#[test]
fn debug_sections_and_function_labels_depend_on_the_format() {
    use llparse::debuginfo::target::DebugTarget;
    let names = HashMap::default();
    assert!(debug_target(&names, ObjectFormat::MachO).is_none());
    assert!(debug_target(&names, ObjectFormat::Coff).is_none());
    let elf = debug_target(&names, ObjectFormat::Elf).unwrap();
    let (directive, op) = elf.thread_local_location(b"tls").unwrap();
    assert_eq!(directive.as_bytes(), b".quad\ttls@DTPOFF");
    assert_eq!(op, 0xe0);
    assert_eq!(
        code_lines("Lfunc_begin0:\nf:\nLfunc_end0:\n.section\t__DWARF,__debug_info\n.data\n"),
        ["f:"]
    );
    assert_eq!(
        code_lines(".Lfunc_begin0:\nf:\n.Lfunc_end0:\n.section\t.debug_info\n.data\n"),
        ["f:", ".Lfunc_end0:"]
    );
}
