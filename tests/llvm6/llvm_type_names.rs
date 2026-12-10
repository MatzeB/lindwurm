use llparse::llvm_ir::TypeTable;
use llparse::llvm_ir::{
    ComdatSelectionKind, DataLayout, IrError, Module, Type, TypeName, TypeValidationError,
};
use llparse::{llvm_parse, llvm_print};
use llvm_parse::parse_type;

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let output = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
    output
}

#[test]
fn numbered_types_and_quoted_numeric_names_are_separate_namespaces() {
    let source = r#"
target datalayout = "e-p:64:64-i64:64"
%0 = type { i8 }
%"0" = type { i64 }
%Pair = type { %0, %"0" }
@a = global %0 { i8 1 }
@b = global %"0" { i64 2 }
define %0 @f(%0 %x) {
entry:
  %slot = alloca %"0"
  ret %0 %x
}
"#;
    let mut module = llvm_parse::parse(source).unwrap();
    let numbered = module.named_type_id(TypeName::Number(0)).unwrap();
    let named = module.named_type_id("0").unwrap();
    assert_ne!(numbered, named);
    assert_eq!(module.named_type(numbered).unwrap().name.number(), Some(0));
    assert_eq!(
        module.named_type(named).unwrap().name.as_bytes(),
        Some(b"0".as_slice())
    );
    let a = module.named_type_ref(numbered).unwrap();
    let b = module.named_type_ref(named).unwrap();
    let layout = DataLayout::for_module(&module);
    assert_eq!(layout.alloc_size(module.types(), &a).unwrap(), 1);
    assert_eq!(layout.alloc_size(module.types(), &b).unwrap(), 8);
    let output = stable(&module);
    assert!(output.contains("%0 = type { i8 }"));
    assert!(output.contains("%\"0\" = type { i64 }"));
    // Layout also resolves unbound named references with their namespace tags.
    assert_eq!(
        layout
            .alloc_size(TypeTable::fixed(), &Type::Named(TypeName::Number(0)))
            .unwrap(),
        1
    );
    assert_eq!(
        layout
            .alloc_size(TypeTable::fixed(), &Type::Named("0".into()))
            .unwrap(),
        8
    );
    module.rename_named_type(numbered, "Renamed").unwrap();
    assert_eq!(module.named_type_ref(numbered).unwrap(), a);
    assert_eq!(module.named_type_id("0"), Some(named));
    assert!(stable(&module).contains("%Pair = type { %Renamed, %\"0\" }"));
}

#[test]
fn byte_type_names_and_empty_names_bind_rename_and_print_without_utf8_conversion() {
    let source = r#"
%"\FF\22\5C" = type { i32, ptr }
%"\80node" = type { %"\FF\22\5C", ptr }
%"" = type opaque
@g = global %"\FF\22\5C" zeroinitializer
define %"\80node" @f(%"\80node" %x) {
entry:
  ret %"\80node" %x
}
"#;
    let mut module = llvm_parse::parse(source).unwrap();
    let id = module.named_type_id(vec![0xff, b'"', b'\\']).unwrap();
    assert_eq!(module.named_type(id).unwrap().name.as_str(), None);
    assert_eq!(
        module.named_type(id).unwrap().name.as_bytes(),
        Some([0xff, b'"', b'\\'].as_slice())
    );
    let empty = module.named_type_id("").unwrap();
    assert_eq!(
        llvm_print::display_named_type(&module, empty)
            .unwrap()
            .to_string(),
        "%\"\""
    );
    let ty = module.named_type_ref(id).unwrap();
    assert_eq!(
        llvm_print::display_type(&module, &ty).unwrap().to_string(),
        r#"%"\FF\22\5C""#
    );
    stable(&module);
    module.rename_named_type(id, vec![0x81, b'n']).unwrap();
    assert_eq!(module.named_type_ref(id).unwrap(), ty);
    let output = stable(&module);
    assert!(output.contains(r#"%"\81n" = type { i32, ptr }"#));
    assert!(output.contains(r#"%"\80node" = type { %"\81n", ptr }"#));
    assert!(output.contains(r#"@g = global %"\81n" zeroinitializer"#));
}

#[test]
fn explicit_and_implicit_comdats_use_raw_bytes_for_functions_and_globals() {
    let source = r#"
$"\FF" = comdat any
$"\80group" = comdat largest
$"0" = comdat nodeduplicate
$"" = comdat exactmatch
@"\FF" = linkonce_odr global i8 1, comdat
@explicit = global i32 1, comdat($"\80group")
@numeric = global i8 0, comdat($"0")
@empty = global i8 0, comdat($"")
@0 = global i8 0, comdat($"")
define linkonce_odr void @"\80group"() comdat {
entry:
  ret void
}
define void @use_group() comdat($"\FF") {
entry:
  ret void
}
"#;
    let module = llvm_parse::parse(source).unwrap();
    assert_eq!(module.comdat(vec![0xff]).unwrap().name.as_str(), None);
    assert_eq!(
        module
            .comdat(vec![0x80, b'g', b'r', b'o', b'u', b'p'])
            .unwrap()
            .selection_kind,
        Some(ComdatSelectionKind::Largest)
    );
    assert_eq!(
        module.comdat("0").unwrap().selection_kind,
        Some(ComdatSelectionKind::NoDeduplicate)
    );
    let global = module.globals().next().unwrap().1;
    assert_eq!(global.properties().comdat, module.comdat_id(vec![0xff]));
    let function = module.functions().next().unwrap().1;
    assert_eq!(
        function.properties().comdat,
        module.comdat_id(vec![0x80, b'g', b'r', b'o', b'u', b'p'])
    );
    let output = stable(&module);
    assert!(output.contains(r#"@"\FF" = linkonce_odr global i8 1, comdat"#));
    assert!(output.contains(r#"void @"\80group"() comdat {"#));
    assert!(output.contains(r#"@explicit = global i32 1, comdat($"\80group")"#));
    assert!(output.contains(r#"@0 = global i8 0, comdat($"")"#));
}

#[test]
fn type_reader_preserves_name_tags_and_rejects_invalid_llvm_names() {
    assert_eq!(
        parse_type("%0").unwrap().0,
        Type::Named(TypeName::Number(0))
    );
    assert_eq!(parse_type("%\"0\"").unwrap().0, Type::Named("0".into()));
    assert_eq!(
        parse_type("%4294967295").unwrap().0,
        Type::Named(TypeName::Number(u32::MAX))
    );
    assert!(parse_type("%4294967296").is_err());
    assert!(parse_type("%\"a\\00b\"").is_err());
    assert!(parse_type("%  name").is_err());
    assert_eq!(
        Type::Named(vec![0].into()).validate(TypeTable::fixed()),
        Err(TypeValidationError::TypeName)
    );
    for source in [
        "%\"a\\00b\" = type opaque\n",
        "$\"a\\00b\" = comdat any\n",
        "$0 = comdat any\n",
        "$\"0\" = comdat any\n@g = global i8 0, comdat($0)\n",
        "$\"\" = comdat any\n@\"\" = global i8 0, comdat\n",
        "$\"\" = comdat any\ndefine void @\"\"() comdat {\nentry:\n  ret void\n}\n",
    ] {
        assert!(llvm_parse::parse(source).is_err(), "{source}");
    }
    assert_eq!(llvm_parse::parse_comdat_name("0"), None);
    assert_eq!(
        llvm_parse::parse_comdat_name("\"0\"").unwrap().as_bytes(),
        b"0"
    );
}

#[test]
fn native_name_validation_and_duplicate_checks_preserve_module_state() {
    let mut module = Module::new();
    let numbered = module.declare_struct(TypeName::Number(0)).unwrap();
    let named = module.declare_struct("0").unwrap();
    module.declare_struct(TypeName::Number(u32::MAX)).unwrap();
    module
        .add_comdat(vec![0xff], ComdatSelectionKind::Any)
        .unwrap();
    let before = stable(&module);
    assert_eq!(module.declare_struct(vec![0]), Err(IrError::InvalidName));
    assert_eq!(
        module.rename_named_type(numbered, vec![0]),
        Err(IrError::InvalidName)
    );
    assert_eq!(
        module.rename_named_type(numbered, "0"),
        Err(IrError::DuplicateName)
    );
    assert_eq!(
        module.add_comdat(vec![0], ComdatSelectionKind::Any),
        Err(IrError::InvalidName)
    );
    assert_eq!(
        module.add_comdat(vec![0xff], ComdatSelectionKind::Largest),
        Err(IrError::DuplicateName)
    );
    assert_eq!(module.named_type_id("0"), Some(named));
    assert_eq!(module.named_type_id(TypeName::Number(0)), Some(numbered));
    assert_eq!(stable(&module), before);
}

/// Python's parser sees a struct named before its definition as an opaque struct until the
/// definition comes, checks constants and globals against the types as far as the text has
/// defined them, and reports a type never defined, where it was first named, after all else
/// (`parser.py`'s `_undefined_types`). The reader's first error is Python's first.
#[test]
fn type_errors_are_the_first_python_reports() {
    let wrong_count = "Initializer with struct type has wrong # elements";
    let null = "Invalid type for null constant";
    let sized = "Global variable definition must have a sized type";
    let undefined = "Use of undefined type named '%U'";
    for (source, line, message) in [
        (
            "%T = type { i32 }\n@g = global %T { i32 1, i32 2 }\n",
            2,
            wrong_count,
        ),
        ("@g = external global %U\n", 1, undefined),
        (
            "define void @f() {\n  %x = alloca %U\n  ret void\n}\n",
            2,
            undefined,
        ),
        (
            "@g = global ptr null, !md !0\n!0 = !{%U { i32 1 }}\n",
            2,
            wrong_count,
        ),
        (
            "%T = type opaque\n@g = global %T { i32 1 }\n",
            2,
            wrong_count,
        ),
        ("@g = global %U zeroinitializer\n", 1, null),
        (
            "@g = global %T { i32 1 }\n%T = type { i32 }\n",
            1,
            wrong_count,
        ),
        (
            "@g = global %T zeroinitializer\n%T = type { i32 }\n",
            1,
            null,
        ),
        (
            "@g = global ptr null, !md !0\n!0 = !{%T { i32 1 }}\n%T = type { i32 }\n",
            2,
            wrong_count,
        ),
        (
            "%T = type opaque\n@g = external global %T\n@h = global %T zeroinitializer\n",
            3,
            null,
        ),
        (
            "define void @f() {\n  ret void\n}\n%A = type { %U }\n",
            4,
            undefined,
        ),
        (
            "define void @f(ptr byval(%U) %p) {\n  ret void\n}\n",
            1,
            undefined,
        ),
        (
            "@g = global %T undef\n%T = type { i32 }\n",
            1,
            "Invalid type for undef constant",
        ),
        (
            "@g = global [2 x %T] zeroinitializer\n%T = type { i32 }\n",
            1,
            sized,
        ),
        ("@g = global %T {}\n%T = type {}\n", 1, sized),
        (
            "@g = global %T { %U { i32 1 } }\n%T = type { i32 }\n",
            1,
            wrong_count,
        ),
        (
            "define void @f(ptr %p) {\n  store %T { i32 1 }, ptr %p\n  ret void\n}\n%T = type { i32 }\n",
            2,
            wrong_count,
        ),
        (
            "%A = type { i32 }\n%A = type { i32 }\n",
            2,
            "Redefinition of type '%A'",
        ),
    ] {
        let error = llvm_parse::parse(source).unwrap_err();
        assert_eq!(
            (error.line, error.message.as_str()),
            (line, message),
            "{source}"
        );
        assert_eq!(error.to_string(), format!("line {line}: {message}"));
    }
}

/// What Python accepts: a struct named before its definition, where nothing needs its body
/// before the definition.
#[test]
fn types_defined_after_their_mention_are_accepted() {
    for source in [
        "@g = external global %T\n%T = type { i32 }\n@h = global ptr @g\n",
        "%A = type { %B }\n%B = type { i32 }\n@g = global %A zeroinitializer\n",
        "define void @f(ptr %p) {\n  %x = load %T, ptr %p\n  ret void\n}\n%T = type { i32 }\n",
    ] {
        llvm_parse::parse(source).unwrap();
    }
}
