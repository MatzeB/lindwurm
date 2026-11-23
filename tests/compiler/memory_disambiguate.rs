//! The read-preservation query of `isel/memory_disambiguate` on generic MIR, as Python's
//! `test/unit/test_memory_disambiguate.py` (`test_intervening_writes`) checks it, after the
//! generic rewrites (which Rust runs with the x86 lowering).
use llparse::driver::{self, Options, Selection};
use llparse::isel::memory_disambiguate::load_unchanged_at;
use llparse::isel::rewrite::RewriteContext;
use llparse::mir::state::input_state;
use llparse::mir::{self, GenericOp, Module};

const SOURCE: &str = include_str!("../fixtures/memory_disambiguate.ll");

fn module() -> Module {
    let options = Options {
        selection: Selection {
            stop_after: Some("x86.isel.lower_generic.lower_x86_mir".into()),
            ..Selection::default()
        },
        ..Options::default()
    };
    let text = driver::compile_llvm(SOURCE, &options).unwrap();
    let mut module = mir::parse_file(&text).unwrap();
    let source: String = module.data_blocks.iter().map(|b| b.text.as_str()).collect();
    module.data = Some(
        llparse::llvm_parse::parse_module_unverified_with_options(
            &source,
            llparse::llvm_parse::ParseOptions {
                python_declarations: true,
                ..Default::default()
            },
        )
        .unwrap(),
    );
    module
}

/// Whether the first load of `name` keeps its contents up to the state its last store reads.
fn unchanged(module: &mut Module, name: &str) -> bool {
    let Module {
        context,
        functions,
        data,
        ..
    } = module;
    let function = functions
        .iter()
        .find(|f| f.name == name)
        .unwrap_or_else(|| panic!("no function {name}"));
    let cx = RewriteContext::new(context, function, data, ());
    let entry = function.entry(cx.context).unwrap();
    let operations = cx.context.block(entry).operations().to_vec();
    let opcode = |op| cx.context.opcode(op);
    let load = *operations
        .iter()
        .find(|&&op| opcode(op) == GenericOp::Load.id())
        .unwrap();
    let store = *operations
        .iter()
        .rfind(|&&op| opcode(op) == GenericOp::Store.id())
        .unwrap();
    load_unchanged_at(&cx, load, input_state(cx.context, store))
}

#[test]
fn intervening_writes_as_python() {
    let mut module = module();
    for (name, expected) in [
        ("rmw_disjoint", true),
        ("rmw_alias", false),
        ("rmw_partial", false),
        ("rmw_unknown", false),
        ("rmw_volatile", false),
        ("rmw_atomic", false),
        ("rmw_call", false),
        ("rmw_several", true),
        ("obj_globals", true),
        ("obj_global_alias", false),
        ("obj_alloca_argument", true),
        ("obj_noalias_argument", true),
        ("obj_arguments", false),
        ("obj_global_argument", false),
        ("obj_fresh_argument", true),
    ] {
        assert_eq!(unchanged(&mut module, name), expected, "@{name}");
    }
}
