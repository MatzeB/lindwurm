//! Positive and negative cases from Python test/unit/test_regalloc_check.py.
use super::*;
use crate::mir::verify_registers::assigned_register;
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::{INLINEASM, MOV32ri};
use crate::x86::operands::PropValue;
use crate::x86::policy::X86Policy;

struct Case {
    cx: Context,
    f: MIFunction,
    snapshot: ValueFlowSnapshot,
}
fn allocated(path: &str, name: &str) -> Case {
    allocate(path, name, false)
}
fn allocate(path: &str, name: &str, whole: bool) -> Case {
    let input = std::fs::read(format!("python/test/x86/{path}")).unwrap();
    let text = if path.ends_with(".ll") {
        let mut options = crate::driver::Options::default();
        options.functions.push(name.into());
        options.selection.stop_before = Some("x86.regalloc.x86_allocate_registers".into());
        options.selection.policy.merge_equal_arguments = Some(name != "equal");
        crate::driver::compile_llvm(input, &options)
            .unwrap()
            .to_vec()
    } else {
        input
    };
    let mut module = crate::mir_parse::parse_file(text).unwrap();
    let i = module
        .functions
        .iter()
        .position(|f| name.is_empty() || f.name == name)
        .unwrap();
    let mut cx = module.contexts.remove(i);
    let mut f = module.functions.remove(i);
    let s = snapshot_value_flow(&cx, &f);
    let policy = X86Policy::of_function(&f).unwrap();
    crate::x86::regalloc::allocate_with_narrow_reads(
        &mut cx,
        &mut f,
        &policy,
        true,
        &[],
        true,
        &mut crate::passes::run::PassRunContext::default().analyses(),
        if whole {
            |_, _| Default::default()
        } else {
            hooks::narrow_reads
        },
    )
    .unwrap();
    let case = Case { cx, f, snapshot: s };
    assert_eq!(case.errors(), Vec::<String>::new());
    case
}
fn spill() -> Case {
    allocated("regalloc/spill.ll", "main")
}
impl Case {
    fn checker(&self) -> Checker<'_> {
        Checker::new(&self.cx, &self.f, &self.snapshot)
    }
    fn errors(&self) -> Vec<String> {
        self.checker().run()
    }
    fn operations(&self) -> Vec<OperationId> {
        self.f
            .blocks(&self.cx)
            .iter()
            .flat_map(|&b| self.cx.block(b).operations().iter().copied())
            .collect()
    }
    fn exchange(&mut self, equal: bool) {
        let s = &self.snapshot;
        for op in self.operations() {
            let Some(o) = s.operations.get(&op) else {
                continue;
            };
            if !o.swaps.is_empty() {
                continue;
            }
            let reads: Vec<_> = o
                .operands
                .iter()
                .enumerate()
                .filter_map(|(i, v)| v.map(|v| (i, v)))
                .collect();
            let [(a, x), (b, y)] = reads[..] else {
                continue;
            };
            if x == y || (s.leader(x) == s.leader(y)) != equal {
                continue;
            }
            let operands = self.cx.operation(op).operands();
            let (a, b) = (operands[a], operands[b]);
            let (x, y) = (value_of_operand(&self.cx, a), value_of_operand(&self.cx, b));
            assert_ne!(x, y);
            self.cx.set_operand(a, Some(y));
            self.cx.set_operand(b, Some(x));
            return;
        }
        panic!("no such operation")
    }
    fn spill_store(&self, wide: bool) -> OperationId {
        let check = self.checker();
        let loaded: HashSet<_> = check
            .transfers
            .values()
            .filter_map(|t| match t {
                Transfer::SlotLoad { slot, .. } => Some(*slot),
                _ => None,
            })
            .collect();
        self.operations()
            .into_iter()
            .find(|op| {
                let Some(Transfer::SlotStore {
                    slot,
                    operand,
                    bits,
                }) = check.transfers.get(op)
                else {
                    return false;
                };
                loaded.contains(slot)
                    && (!wide
                        || bits.is_none()
                            && value_flow::value_bits(
                                &self.cx,
                                operand_value(&self.cx, *op, *operand),
                            )
                            .is_none())
            })
            .unwrap()
    }
    fn narrowed(&self) -> Checker<'_> {
        let op = self.spill_store(true);
        let mut check = self.checker();
        let Transfer::SlotStore { bits, .. } = check.transfers.get_mut(&op).unwrap() else {
            unreachable!()
        };
        *bits = Some(32);
        check
    }
}
#[test]
fn allocation_preserves_value_flow() {
    spill().spill_store(false);
}
fn missing(mut case: Case, store: OperationId) {
    case.cx.invalidate_operation(store);
    let errors = case.errors();
    assert!(errors[0].contains("holding nothing known"), "{errors:?}");
    assert!(
        errors
            .join("\n")
            .contains("no store to the slot on the path")
    );
}
#[test]
fn missing_spill_store_is_reported() {
    let c = spill();
    let store = c.spill_store(false);
    missing(c, store)
}
#[test]
fn missing_store_of_an_arbitrary_value_is_reported() {
    let c = allocated("regalloc/regalloc_check_arbitrary.mi", "");
    let check = c.checker();
    let store = c
        .operations()
        .into_iter()
        .find(|&op| {
            let Some(Transfer::SlotStore { operand, .. }) = check.transfers.get(&op) else {
                return false;
            };
            crate::mir::state::is_arbitrary_instance(&c.cx, operand_value(&c.cx, op, *operand))
        })
        .unwrap();
    missing(c, store)
}
#[test]
fn a_wrong_constant_in_a_slot_is_reported() {
    let mut c = spill();
    let check = c.checker();
    let op = c
        .operations()
        .into_iter()
        .find(|op| matches!(check.transfers.get(op), Some(Transfer::SlotConstant { .. })))
        .unwrap();
    let fields =
        c.cx.properties_mut::<OperationProperties>(op)
            .unwrap()
            .fields_mut();
    let PropValue::Int(n) = fields
        .iter_mut()
        .find(|p| matches!(p, PropValue::Int(_)))
        .unwrap()
    else {
        unreachable!()
    };
    *n += 1000;
    assert!(c.errors()[0].contains("holding nothing known"))
}
#[test]
fn exchanged_operands_are_reported() {
    let mut c = spill();
    c.exchange(false);
    let errors = c.errors();
    assert_eq!(errors.len(), 2, "{errors:?}");
    assert!(errors.iter().all(|s| s.contains("expected")));
}
#[test]
fn truncated_wide_value_is_reported() {
    let errors = allocate("regalloc/spill.ll", "main", true).narrowed().run();
    assert!(errors.join("\n").contains("(low 32 bits)"), "{errors:?}");
}
#[test]
fn truncation_is_accepted_by_narrow_reads() {
    let c = allocate("regalloc/spill.ll", "main", true);
    let mut check = c.narrowed();
    check.operand_bits = |_, _, _| Some(32);
    check.value_bits = |cx, v| {
        Some(
            if crate::x86::access::owner_block(cx, v)
                .is_some_and(|b| cx.block(b).outgoing().is_empty())
            {
                32
            } else {
                64
            },
        )
    };
    assert_eq!(check.run(), Vec::<String>::new());
    let mut check = c.narrowed();
    check.operand_bits = |_, _, _| Some(32);
    check.value_bits = |_, _| Some(64);
    assert!(check.run().join("\n").contains("(low 32 bits)"));
}
#[test]
fn equal_invariant_operations_stand_in_for_each_other() {
    let mut c = allocated("conditions/indirectbr.ll", "interpret");
    let cx = &mut c.cx;
    let zeros: Vec<_> = c.snapshot.invariant[&MOV32ri.op_id()]
        .iter()
        .filter_map(|r| {
            let v = r.results[0];
            (!cx.value(v).uses().is_empty()).then(|| crate::x86::access::owner_of(cx, v).unwrap())
        })
        .collect();
    let keep = zeros[0];
    let block = c.f.entry(cx).unwrap();
    cx.move_operation(keep, block, cx.block(block).operations().len() - 1);
    let mut merged = 0;
    for &op in &zeros[1..] {
        if properties(cx, op) == properties(cx, keep) {
            cx.replace_uses_with(
                cx.operation(op).results()[0],
                Some(cx.operation(keep).results()[0]),
            );
            cx.invalidate_operation(op);
            merged += 1;
        }
    }
    assert!(merged > 0);
    assert_eq!(c.errors(), Vec::<String>::new());
}
#[test]
fn equal_block_arguments_stand_in_for_each_other() {
    let mut c = allocated("regalloc/equal_arguments.ll", "equal");
    assert_eq!(c.snapshot.leaders.len(), 2);
    for (&a, &b) in &c.snapshot.leaders {
        assert_eq!(
            c.snapshot.argument_blocks[&a],
            c.snapshot.argument_blocks[&b]
        );
    }
    c.exchange(true);
    assert_eq!(c.errors(), Vec::<String>::new());
}
#[test]
fn unequal_block_arguments_do_not() {
    let mut c = allocated("regalloc/equal_arguments.ll", "equal");
    c.exchange(false);
    let errors = c.errors();
    assert_eq!(errors.len(), 2);
    assert!(errors.iter().all(|s| s.contains("expected")));
}
#[test]
fn inline_asm_operand_in_its_clobbers_is_reported() {
    let mut c = allocated("isel/inline_asm_clobbers.ll", "tie_clobber");
    let op = c
        .operations()
        .into_iter()
        .find(|&op| opcode_of(&c.cx, op) == Some(INLINEASM))
        .unwrap();
    let reg =
        c.cx.operation(op)
            .results()
            .iter()
            .find_map(|&v| assigned_register(&c.cx, v))
            .unwrap();
    let prop = c.cx.properties_mut::<OperationProperties>(op).unwrap();
    let PropValue::Clobbers(units) = prop
        .fields_mut()
        .iter_mut()
        .find(|p| matches!(p, PropValue::Clobbers(_)))
        .unwrap()
    else {
        unreachable!()
    };
    units.insert(&reg.units());
    assert!(
        c.errors()
            .iter()
            .any(|s| s.contains("which the operation clobbers"))
    );
}

#[test]
fn retied_fma_cannot_exchange_a_factor_and_the_addend() {
    let mut c = allocated("regalloc/regalloc_check_fma.mi", "vfmadd_sd_retie_213");
    let op = c
        .operations()
        .into_iter()
        .find(|&o| opcode_of(&c.cx, o) == Some(crate::x86::instructions::VFMADD231SDm))
        .unwrap();
    let operands = c.cx.operation(op).operands();
    let (a, b) = (operands[1], operands[2]);
    let (x, y) = (value_of_operand(&c.cx, a), value_of_operand(&c.cx, b));
    c.cx.set_operand(a, Some(y));
    c.cx.set_operand(b, Some(x));
    let errors = c.errors();
    assert!(
        errors
            .iter()
            .any(|s| s.contains("x.VFMADD231SDm replacing VFMADD213SDr operand")),
        "{errors:?}"
    );
}

fn folded_call() -> (Case, OperationId) {
    let case = allocated("regalloc/call_target_reload.mi", "variadic");
    let call = case
        .operations()
        .into_iter()
        .find(|&op| opcode_of(&case.cx, op) == Some(crate::x86::instructions::CALL64m))
        .expect("target folded into call");
    (case, call)
}

#[test]
fn folded_call_must_read_the_original_arguments() {
    let (mut case, call) = folded_call();
    // Feed the AL count to the first argument instead of the value in RDI.
    let argument = case.cx.operation(call).operands()[1];
    let count = operand_value(&case.cx, call, 3);
    case.cx.set_operand(argument, Some(count));
    let errors = case.errors();
    assert!(
        errors
            .iter()
            .any(|e| e.contains("CALL64r operand 2: expected")),
        "{errors:?}"
    );
}

#[test]
fn folded_call_must_read_the_target_slot() {
    let (mut case, call) = folded_call();
    let fields = case
        .cx
        .properties_mut::<OperationProperties>(call)
        .unwrap()
        .fields_mut();
    let PropValue::Mem(address) = fields
        .iter_mut()
        .find(|p| matches!(p, PropValue::Mem(_)))
        .unwrap()
    else {
        unreachable!()
    };
    let other = (0..case.f.stack_objects.len())
        .map(|i| hooks::slot_address(&case.f, SlotId(i)))
        .find(|slot| Some(slot) != address.address.as_ref())
        .expect("a second spill slot for the argument");
    address.address = Some(other);
    let errors = case.errors();
    assert!(
        errors
            .iter()
            .any(|e| e.contains("CALL64r operand 1: expected") && e.contains("read from a slot")),
        "{errors:?}"
    );
}

fn asm_input(template: &str, bits: u32) -> (Context, MIFunction, OperationId) {
    let text = format!(
        r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
data {{
declare void @f(i64)
}}
g = import generic
x = import x86
func @f scheduled {{
    ^entry(%s:state, %x:x.rdi):
      %f:state = g.frame_setup %s:state
      %out:state = x.INLINEASM ["{template}", ("o1:{bits}:m"), 0x0] %s:state, %x:x.gr64
      x.RET64
      > ^exit %out
    ^exit(%s2:state):
    frame {{ slot: size=4, align=4, does_not_escape=true, model=direct }}
}}"#
    );
    let mut module = crate::mir_parse::parse_file(text).unwrap();
    let cx = module.contexts.remove(0);
    let f = module.functions.remove(0);
    let asm = cx.block(f.blocks(&cx)[0]).operations()[1];
    (cx, f, asm)
}

#[test]
fn asm_reload_requires_a_wide_enough_slot_and_a_frame() {
    let (mut cx, mut f, asm) = asm_input("$0", 64);
    assert!(hooks::folds_reload(&cx, &f, asm, 1));
    assert!(
        hooks::fold_reload(
            &mut cx,
            &f,
            asm,
            1,
            SlotId(0),
            &HashSet::default(),
            &HashSet::default()
        )
        .is_none()
    );
    f.attributes = Some("naked".into());
    f.stack_objects[0].size_bytes = 8;
    assert!(!hooks::folds_reload(&cx, &f, asm, 1));
    assert!(
        hooks::fold_reload(
            &mut cx,
            &f,
            asm,
            1,
            SlotId(0),
            &HashSet::default(),
            &HashSet::default()
        )
        .is_none()
    );
}

#[test]
fn asm_reload_requires_plain_references_of_the_right_width() {
    for (template, bits) in [("${0:h}", 64), ("${0:b}", 64), ("$0", 32)] {
        let (cx, f, _) = asm_input(template, bits);
        let errors = f.verify(&cx);
        assert!(
            errors
                .iter()
                .any(|e| e.message.contains("operand 0 cannot fold a reload")),
            "{errors:?}"
        );
    }
}

fn folded_asm() -> (Case, OperationId) {
    let case = allocated("regalloc/asm_reload.mi", "probe");
    let op=case.operations().into_iter().find(|&op|
        matches!(crate::x86::extension_analysis::property(&case.cx,op,"asm"),Some(PropValue::Asm(asm)) if asm.entries.iter().any(|e| e.address.is_some() && e.index==2))
    ).expect("slot folded into inline asm");
    (case, op)
}

#[test]
fn folded_asm_must_read_the_original_register_input() {
    let (mut case, op) = folded_asm();
    let input = case.cx.operation(op).operands()[1];
    let other = case.cx.block(case.f.blocks(&case.cx)[0]).arguments()[1];
    case.cx.set_operand(input, Some(other));
    let errors = case.errors();
    assert!(
        errors
            .iter()
            .any(|e| e.contains("INLINEASM operand 1: expected")),
        "{errors:?}"
    );
}

#[test]
fn folded_asm_must_read_the_original_slot() {
    let (mut case, op) = folded_asm();
    let fields = case
        .cx
        .properties_mut::<OperationProperties>(op)
        .unwrap()
        .fields_mut();
    let address = fields
        .iter_mut()
        .find_map(|v| match v {
            PropValue::Asm(asm) => asm.entries[2].address.as_mut(),
            _ => None,
        })
        .unwrap();
    let other = (0..case.f.stack_objects.len())
        .map(|i| hooks::slot_address(&case.f, SlotId(i)))
        .find(|slot| Some(slot) != address.address.as_ref())
        .unwrap();
    std::sync::Arc::make_mut(address).address = Some(other);
    let errors = case.errors();
    assert!(
        errors
            .iter()
            .any(|e| e.contains("INLINEASM operand 2: expected") && e.contains("read from a slot")),
        "{errors:?}"
    );
}

#[test]
fn reparse_before_edge_moves_preserves_the_value_check() {
    let source = "declare void @work()
    define i64 @choose(i64 %a, i64 %b, i1 %c) {
      br i1 %c, label %call, label %out
    call:
      call void @work()
      %sum = add i64 %a, %b
      br label %out
    out:
      %r = phi i64 [ %sum, %call ], [ %b, %0 ]
      ret i64 %r
    }";
    let mut options = crate::driver::Options::default();
    options.selection.policy.check_regalloc = true;
    options.selection.reparse_after = Some(vec!["all".into()]);
    crate::driver::compile_llvm(source, &options).unwrap();
}

#[test]
fn wrong_edge_copy_after_reparse() {
    let source = "define i64 @pick(i64 %a, i64 %b, i1 %cond) {
      br i1 %cond, label %left, label %right
    left:
      ret i64 %a
    right:
      ret i64 %b
    }";
    let mut options = crate::driver::Options::default();
    options.selection.stop_before = Some("hoist_edge_moves".into());
    let text = crate::driver::compile_llvm(source, &options).unwrap();
    let mut m = crate::mir_parse::parse_file(text).unwrap();
    let f = &m.functions[0];
    let cx = &mut m.contexts[0];
    let before = snapshot_value_flow(cx, f);
    crate::scheduler::edge_moves::hoist_edge_moves(
        cx,
        f,
        None,
        &[],
        &mut crate::passes::run::PassRunContext::default().analyses(),
    )
    .unwrap();
    assert!(check_value_flow(cx, f, &before).is_empty());
    let args = cx.block(f.entry(cx).unwrap()).arguments();
    let (first, second) = (args[1], args[2]);
    let read = f
        .blocks(cx)
        .iter()
        .flat_map(|&b| cx.block(b).operations())
        .flat_map(|&op| cx.operation(op).operands())
        .find(|&&o| value_of_operand(cx, o) == second)
        .copied()
        .unwrap();
    cx.set_operand(read, Some(first));
    let errors = check_value_flow(cx, f, &before);
    assert!(errors.iter().any(|s| s.contains("expected")), "{errors:?}");
}

#[test]
fn wrong_hoisted_argument() {
    let mut m = crate::mir_parse::parse_file(include_str!(
        "../../../python/test/x86/regalloc/hoisted_argument.mi"
    ))
    .unwrap();
    let f = &m.functions[0];
    let cx = &mut m.contexts[0];
    let before = snapshot_value_flow(cx, f);
    crate::scheduler::edge_moves::hoist_edge_moves(
        cx,
        f,
        None,
        &[],
        &mut crate::passes::run::PassRunContext::default().analyses(),
    )
    .unwrap();
    assert!(check_value_flow(cx, f, &before).is_empty());
    let entry = cx.block(f.entry(cx).unwrap());
    let read = cx.operation(entry.operations()[0]).operands()[0];
    assert_eq!(value_of_operand(cx, read), entry.arguments()[1]);
    cx.set_operand(read, Some(entry.arguments()[3]));
    let errors = check_value_flow(cx, f, &before);
    assert!(errors[0].contains("expected %a, got %b"), "{errors:?}");
}
