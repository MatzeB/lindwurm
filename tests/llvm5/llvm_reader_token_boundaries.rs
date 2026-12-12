use llparse::llvm_ir::{Attribute, AttributeKind, Constant, IrError, Module};
use llparse::{llvm_parse, llvm_print};
const GLOBALS: &str = include_str!("../fixtures/global_declaration_attributes.ll");
const CASTS: &str = include_str!("../fixtures/cast_token_boundaries.ll");
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
#[test]
fn global_declarations_keep_linked_groups_and_string_attributes_without_initializers() {
    let mut module = llvm_parse::parse_module(GLOBALS).unwrap();
    let (a, global) = module.globals().next().unwrap();
    assert!(global.initializer.is_none());
    assert!(global.alignment.is_none());
    assert_eq!(module.globals().nth(2).unwrap().1.alignment, Some(8));
    assert_eq!(
        module.globals().last().unwrap().1.properties().sanitizers,
        [llparse::llvm_ir::GlobalSanitizer::MemoryTag]
    );
    assert_eq!(
        module.global_attributes(a).unwrap(),
        [&Attribute::Integer {
            kind: AttributeKind::Alignment,
            value: 4
        }]
    );
    assert_eq!(module.globals().nth(1).unwrap().1.attributes().len(), 1);
    module
        .define_attribute_group(
            0,
            vec![Attribute::String {
                name: b"added".to_vec(),
                value: None,
            }],
        )
        .unwrap();
    assert_eq!(module.global_attributes(a).unwrap().len(), 2);
    let before = stable(&module);
    assert_eq!(
        module.add_global_attribute(
            a,
            Attribute::Integer {
                kind: AttributeKind::Alignment,
                value: 8
            }
        ),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(
        module.define_attribute_group(0, vec![Attribute::Flag(AttributeKind::NoCapture)]),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(stable(&module), before);
    assert!(before.contains("@pointer = global ptr @\"quoted symbol\" #1"));
    module
        .add_global_attribute(a, Attribute::Flag(AttributeKind::NoUnwind))
        .unwrap();
    assert!(stable(&module).contains("@a = external global i32 #0 nounwind"));
}
#[test]
fn declaration_and_attribute_errors_remain_checked() {
    for source in [
        "@g = global i32 #0\nattributes #0 = { align=4 }\n",
        "@g = external global i32 1 #0\nattributes #0 = { align=4 }\n",
        "@g = external global i32 #bad\n",
        "@g = external global i32 \"unfinished\n",
        "@g = external global i32 #0\nattributes #0 = { align=3 }\n",
    ] {
        assert!(llvm_parse::parse_module(source).is_err(), "{source}");
    }
    let module = llvm_parse::parse_module("@g = external global i32 #99\n").unwrap();
    assert_eq!(
        module.global_attributes(module.globals().next().unwrap().0),
        Ok(vec![])
    );
}
#[test]
fn casts_use_keyword_tokens_outside_nested_expressions_and_quoted_names() {
    let module = llvm_parse::parse_module(CASTS).unwrap();
    let before = stable(&module);
    let globals = module.globals().collect::<Vec<_>>();
    let a = module
        .operand(globals[1].1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    assert!(
        matches!(module.value(a).unwrap().constant(), Some(Constant::Integer(v)) if v.to_string() == "1")
    );
    for (_, global) in globals.iter().skip(2) {
        let value = module
            .operand(global.initializer.unwrap())
            .unwrap()
            .value
            .unwrap();
        assert!(matches!(
            module.value(value).unwrap().constant(),
            Some(Constant::Cast { .. })
        ));
    }
    assert!(before.contains("@b = global ptr inttoptr (i64 8 to ptr)"));
    assert!(before.contains("ptrtoint ptr %to to i64"));
    assert!(llvm_parse::parse_module(CASTS.replace("to\ti32", "to\n i32")).is_ok());
    for source in [
        CASTS.replace("to\ti32", "toi32"),
        CASTS.replace("to\ti64", "into i64"),
        CASTS.replace("to%\"struct to name\"*", "toptr"),
    ] {
        assert!(llvm_parse::parse_module(&source).is_err());
    }
}
