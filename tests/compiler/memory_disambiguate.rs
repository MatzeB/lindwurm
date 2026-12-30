//! The read-preservation query of `isel/memory_disambiguate` on generic MIR, as Python's
//! `test/unit/test_memory_disambiguate.py` (`test_intervening_writes`) checks it, after the
//! generic rewrites (which Rust runs with the x86 lowering).
use llparse::driver::{self, Options, Selection};
use llparse::ir::OperationId;
use llparse::isel::memory_disambiguate::load_unchanged_at;
use llparse::isel::mir_state::sink_load_state;
use llparse::isel::rewrite::RewriteContext;
use llparse::mir::state::{input_state, state_result};
use llparse::mir::{GenericOp, Module};

const SOURCE: &str = include_str!("../fixtures/memory_disambiguate.ll");

fn module() -> Module {
    at_stage(SOURCE, "x86.isel.lower_generic.lower_x86_mir")
}

fn at_stage(source: &str, stage: &str) -> Module {
    let options = Options {
        selection: Selection {
            stop_after: Some(stage.into()),
            ..Selection::default()
        },
        ..Options::default()
    };
    let text = driver::compile_llvm(source, &options)
        .unwrap()
        .into_utf8()
        .unwrap();
    let mut module = llparse::mir_parse::parse_file(&text).unwrap();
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
        contexts,
        functions,
        data,
        ..
    } = module;
    let index = functions
        .iter()
        .position(|f| f.name == name)
        .unwrap_or_else(|| panic!("no function {name}"));
    let (context, function) = (&mut contexts[index], &functions[index]);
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
        ("call_other_object", true),
        ("call_same_object", false),
        ("call_reads_argument", true),
        ("call_errno_wide", true),
        ("call_errno_int", false),
        ("call_hidden", true),
        ("call_escaped_alloca", false),
        ("call_unknown", false),
        ("call_unknown_restrict", true),
        ("call_private_alloca", true),
    ] {
        assert_eq!(unchanged(&mut module, name), expected, "@{name}");
    }
}

/// The first load and the stores of `name`'s entry block.
fn load_and_stores(module: &Module, name: &str) -> (usize, OperationId, Vec<OperationId>) {
    let index = module
        .functions
        .iter()
        .position(|f| f.name == name)
        .unwrap();
    let context = &module.contexts[index];
    let entry = module.functions[index].entry(context).unwrap();
    let operations = context.block(entry).operations().to_vec();
    let load = *operations
        .iter()
        .find(|&&op| context.opcode(op) == GenericOp::Load.id())
        .unwrap();
    let stores = operations
        .into_iter()
        .filter(|&op| context.opcode(op) == GenericOp::Store.id())
        .collect();
    (index, load, stores)
}

fn sink(
    module: &mut Module,
    index: usize,
    load: OperationId,
    store: OperationId,
    selected: &[OperationId],
) -> bool {
    let layout = llparse::isel::rewrite::module_layout(&module.target, module.data.as_ref());
    let target = input_state(&module.contexts[index], store);
    let Module {
        contexts,
        functions,
        data,
        ..
    } = module;
    let context = &mut contexts[index];
    sink_load_state(
        context,
        &functions[index],
        data.as_ref(),
        &layout,
        &Default::default(),
        load,
        target,
        &|operation| selected.contains(&operation),
    )
}

#[test]
fn sinking_makes_contraction_possible_as_python() {
    for (name, expected) in [
        ("rmw_disjoint", true),
        ("rmw_several", true),
        ("obj_globals", true),
        ("rmw_alias", false),
        ("rmw_partial", false),
        ("rmw_unknown", false),
        ("rmw_call", false),
        ("obj_arguments", false),
    ] {
        let mut module = module();
        let (index, load, stores) = load_and_stores(&module, name);
        let store = *stores.last().unwrap();
        let before = input_state(&module.contexts[index], load);
        let moved = sink(&mut module, index, load, store, &[]);
        assert_eq!(moved, expected, "@{name}");
        let context = &module.contexts[index];
        if !moved {
            assert_eq!(input_state(context, load), before, "@{name}");
            continue;
        }
        // The load reads at the last store's input; the stores in between take its old input,
        // and the last store waits for the read.
        assert_ne!(input_state(context, load), before, "@{name}");
        let output = state_result(context, load);
        for &other in &stores[..stores.len() - 1] {
            assert_ne!(input_state(context, other), output, "@{name}");
        }
    }
}

#[test]
fn sinking_keeps_selected_writers_of_the_bytes() {
    let mut module = module();
    let (index, load, stores) = load_and_stores(&module, "rmw_disjoint");
    let (first, last) = (stores[0], stores[1]);
    // The last store writes the load's bytes; once selected, its state cannot be rewired to wait
    // for the moved read.
    assert!(!sink(&mut module, index, load, last, &[last]));
    // The store in between is a user of the load's output: selected, it already reads that
    // state.
    assert!(!sink(&mut module, index, load, last, &[first]));
}

#[test]
fn objects_through_block_arguments() {
    use llparse::isel::memory_disambiguate::accesses_disjoint;
    use llparse::isel::rewrite::matchers;
    use llparse::mir::LlvmType;

    // Transfer directly as in Python. Strength reduction in the full driver
    // would turn the pointer arguments of two_allocations into integer indices.
    let llvm = llparse::llvm_parse::parse_module_unverified_with_options(
        include_str!("../../python/test/x86/memory/block_objects.ll"),
        llparse::llvm_parse::ParseOptions {
            python_declarations: true,
            ..Default::default()
        },
    )
    .unwrap();
    let mut module = Module::new(llparse::mir::MIRTarget {
        triple: "x86_64-unknown-linux-gnu".into(),
        data_layout: "e".into(),
    });
    let printer = llparse::llvm_print::ValuePrinter::new(&llvm).unwrap();
    for (id, f) in llvm.functions() {
        if !f.blocks().is_empty() {
            llparse::isel::llvm2mir::llvm2mir(
                &llvm,
                &printer,
                id,
                &mut module,
                &Default::default(),
            )
            .unwrap();
        }
    }
    module.data = Some(llvm);
    for (name, expected) in [
        ("two_allocations", true),
        ("earlier_round", false),
        ("same_allocation", false),
        ("noalias_plain", true),
        ("noalias_based", false),
        ("two_seeds", false),
        ("loaded_seed", false),
        ("alloca_lifetimes", true),
        ("select_one_object", true),
        ("select_two_objects", false),
        ("after_landing_pads", true),
    ] {
        let index = module
            .functions
            .iter()
            .position(|f| f.name == name)
            .unwrap();
        let function = &module.functions[index];
        let cx = RewriteContext::new(&mut module.contexts[index], function, &mut module.data, ());
        let c = &*cx.context;
        let mut ops = function
            .blocks(c)
            .iter()
            .flat_map(|&b| c.block(b).operations().iter().copied());
        let load = ops
            .clone()
            .find(|&op| {
                c.opcode(op) == GenericOp::Load.id()
                    && cx.value_type(cx.result(op)) == LlvmType::Integer(32)
            })
            .unwrap();
        let store = ops
            .find(|&op| c.opcode(op) == GenericOp::Store.id())
            .unwrap();
        let input = |op, n: usize| matchers::operand_value(c, c.operation(op).operands()[n]);
        assert_eq!(
            accesses_disjoint(&cx, input(load, 0), 4, input(store, 1), 4, None),
            expected,
            "{name}"
        );
        if name == "two_allocations" {
            // An abnormal entry can receive a different pointer from the runtime.
            let (read, write) = (input(load, 0), input(store, 1));
            let block = c.operation(load).block.unwrap();
            cx.context.block_properties_mut(block).abnormal_entry = true;
            assert!(!accesses_disjoint(&cx, read, 4, write, 4, None));
        }
    }
}
