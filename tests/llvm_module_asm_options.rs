use llparse::llvm_parse::parse_module;
use llparse::llvm_print::print_module;

#[test]
fn module_asm_options_round_trip_on_one_line_and_two() {
    let module = parse_module(
        "module asm \".globl a\"\nmodule asm(target_features: \"+avx,+avx2\", target_cpu: \"znver4\")\n    \".globl b\"\n",
    )
    .unwrap();
    assert_eq!(module.module_asm().len(), 2);
    assert!(module.module_asm_options()[0].is_empty());
    assert_eq!(module.module_asm_options()[1].len(), 2);
    let text = print_module(&module).unwrap();
    assert!(text.contains("module asm \".globl a\"\n"));
    assert!(text.contains(
        "module asm(target_features: \"+avx,+avx2\", target_cpu: \"znver4\") \".globl b\"\n"
    ));
    assert_eq!(print_module(&parse_module(&text).unwrap()).unwrap(), text);
}
