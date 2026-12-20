//! The questions the verifier asks before it checks (`mir/verify_quick.rs`): on damaged MIR it
//! gives the errors of the checks alone, in their order (Python's `test/unit/test_verify_quick.py`).
use llparse::driver::{self, Options, Selection};
use llparse::ir::{BlockId, OperandId, OperationId, ValueId};
use llparse::mir::{Context, MIFunction, OperationProperties, Type};
use llparse::x86::operands::PropValue;
use llparse::x86::registers::{R_EFLAGS, Register, RegisterUnits};

const PROGRAM: &str = r#"target triple = "x86_64-unknown-linux-gnu"
declare i64 @callee(i64)
define i64 @calls(ptr %p, i64 %n, i64 %a) {
entry:
  %first = call i64 @callee(i64 %a)
  %some = icmp sgt i64 %n, 0
  br i1 %some, label %loop, label %exit
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %latch ]
  %sum = phi i64 [ %first, %entry ], [ %merged, %latch ]
  %address = getelementptr i64, ptr %p, i64 %i
  %value = load i64, ptr %address
  %odd = and i64 %value, 1
  %is.odd = icmp eq i64 %odd, 0
  br i1 %is.odd, label %latch, label %call
call:
  %called = call i64 @callee(i64 %value)
  %product = mul i64 %called, %a
  br label %latch
latch:
  %merged.term = phi i64 [ %value, %loop ], [ %product, %call ]
  %merged = add i64 %sum, %merged.term
  %next = add i64 %i, 1
  %more = icmp slt i64 %next, %n
  br i1 %more, label %loop, label %exit
exit:
  %result = phi i64 [ %first, %entry ], [ %merged, %latch ]
  ret i64 %result
}
"#;

struct Random(u64);

impl Random {
    fn below(&mut self, limit: usize) -> usize {
        self.0 = self
            .0
            .wrapping_mul(6364136223846793005)
            .wrapping_add(1442695040888963407);
        (self.0 >> 33) as usize % limit
    }
    fn of<T: Copy>(&mut self, items: &[T]) -> T {
        items[self.below(items.len())]
    }
}

/// What the damage chooses from.
struct Parts {
    blocks: Vec<BlockId>,
    values: Vec<ValueId>,
    operands: Vec<OperandId>,
    clobbers: Vec<OperationId>,
}

fn parts(c: &Context, function: &MIFunction) -> Parts {
    let blocks = function.blocks(c).to_vec();
    let mut parts = Parts {
        blocks: Vec::new(),
        values: Vec::new(),
        operands: Vec::new(),
        clobbers: Vec::new(),
    };
    for &block in &blocks {
        parts.values.extend(c.block(block).arguments());
        for &operation in c.block(block).operations() {
            parts.values.extend(c.operation(operation).results());
            parts.operands.extend(c.operation(operation).operands());
            let properties = c.operation(operation).properties::<OperationProperties>();
            if properties.is_some_and(|properties| {
                let mut fields = properties.fields().iter();
                fields.any(|field| matches!(field, PropValue::Clobbers(_)))
            }) {
                parts.clobbers.push(operation);
            }
        }
        for &edge in c.block(block).outgoing() {
            parts.operands.extend(c.edge(edge).operands());
        }
    }
    parts.blocks = blocks;
    parts
}

fn register(c: &Context, value: ValueId) -> Option<Register> {
    match &c.value(value).ty {
        Type::Register(fixed) => Some(fixed.register),
        Type::Class(class) => class.assigned,
        _ => None,
    }
}

type Undo = Box<dyn FnOnce(&mut Context)>;

/// Damage the function in one place, if the choice finds something to change.
fn damage(c: &mut Context, parts: &Parts, random: &mut Random) -> Option<Undo> {
    let value = random.of(&parts.values);
    let old = c.value(value).ty.clone();
    match random.below(7) {
        // A value moves to the register of another one.
        0 | 1 => {
            let new = register(c, random.of(&parts.values))?;
            let mut ty = old.clone();
            match &mut ty {
                Type::Register(fixed) => fixed.register = new,
                Type::Class(class) => class.assigned = Some(new),
                _ => return None,
            }
            c.set_value_type(value, ty);
            Some(Box::new(move |c| c.set_value_type(value, old)))
        }
        2 => {
            let mut ty = old.clone();
            match &mut ty {
                Type::Register(fixed) => fixed.early_clobber = true,
                Type::Class(class) => class.early_clobber = true,
                _ => return None,
            }
            c.set_value_type(value, ty);
            Some(Box::new(move |c| c.set_value_type(value, old)))
        }
        // An operand reads another value.
        3 => {
            let operand = random.of(&parts.operands);
            let read = c.operand(operand).value;
            c.set_operand(operand, Some(value));
            Some(Box::new(move |c| c.set_operand(operand, read)))
        }
        // A call clobbers the register of a value.
        4 => {
            let operation = random.of(&parts.clobbers);
            let units = register(c, value)?.units();
            let properties = c.properties_mut::<OperationProperties>(operation)?;
            let before = properties.clone();
            for field in properties.fields_mut() {
                if let PropValue::Clobbers(clobbers) = field {
                    clobbers.insert(&units);
                }
            }
            Some(Box::new(move |c| {
                *c.properties_mut::<OperationProperties>(operation).unwrap() = before;
            }))
        }
        // An instruction stands in the place of another one, too.
        5 => {
            let block = random.of(&parts.blocks);
            let before = c.block(block).operations().to_vec();
            if before.is_empty() {
                return None;
            }
            let mut order = before.clone();
            order[random.below(before.len())] = random.of(&before);
            c.reorder_operations(block, order);
            Some(Box::new(move |c| c.reorder_operations(block, before)))
        }
        // Two instructions change places.
        _ => {
            let block = random.of(&parts.blocks);
            let before = c.block(block).operations().to_vec();
            if before.len() < 2 {
                return None;
            }
            let mut order = before.clone();
            order.swap(random.below(before.len()), random.below(before.len()));
            c.reorder_operations(block, order);
            Some(Box::new(move |c| c.reorder_operations(block, before)))
        }
    }
}

#[test]
fn damaged_mir_gives_the_errors_of_the_checks_alone() {
    let mut random = Random(1);
    let mut messages = String::new();
    let (mut right, mut wrong) = (0, 0);
    for stage in [
        "x86.isel.x86_select_instructions",
        "x86.passes.x86_schedule",
        "x86.regalloc.x86_allocate_registers",
        "x86.prologue_epilogue.x86_prologue_epilogue",
        "x86.entry_alignment.x86_align_hot_entry",
    ] {
        let options = Options {
            selection: Selection {
                stop_after: Some(stage.into()),
                ..Selection::default()
            },
            ..Options::default()
        };
        let text = driver::compile_llvm(PROGRAM, &options).unwrap();
        let mut module = llparse::mir_parse::parse_file(text.into_utf8().unwrap()).unwrap();
        let function = &module.functions[0];
        let c = &mut module.contexts[0];
        let errors = |c: &Context, ask_first: bool| {
            function.verify_asking(
                c,
                None,
                &[R_EFLAGS],
                &RegisterUnits::EMPTY,
                false,
                ask_first,
            )
        };
        let parts = parts(c, function);
        assert_eq!(errors(c, true), []);
        assert_eq!(errors(c, false), []);
        for _ in 0..2000 {
            let Some(undo) = damage(c, &parts, &mut random) else {
                continue;
            };
            let found = errors(c, true);
            assert_eq!(found, errors(c, false), "after {stage}");
            if found.is_empty() {
                right += 1;
            } else {
                wrong += 1;
            }
            for error in found {
                messages += &error.message;
                messages.push('\n');
            }
            undo(c);
        }
        assert_eq!(errors(c, true), []);
    }
    assert!(right > 500 && wrong > 2000, "{right} right, {wrong} wrong");
    for expected in [
        "Register overlap at block exit",
        "Register overlap at outputs",
        "Register overlap at inputs",
        "Register overlap at block entry",
        "Clobber overwrites live value",
        "Early-clobber result",
        "is listed 2 times",
    ] {
        assert!(messages.contains(expected), "no damage gave {expected:?}");
    }
}

#[test]
fn invoke_result_needs_the_normal_edge() {
    let input = include_str!("../../python/test/simplify/simplify.invoke_undef_phi.ll");
    for stage in ["isel.llvm2mir.llvm2mir", "x86.isel.x86_select_instructions"] {
        let options = Options {
            selection: Selection {
                stop_after: Some(stage.into()),
                ..Selection::default()
            },
            ..Options::default()
        };
        let text = driver::compile_llvm(input, &options).unwrap();
        let mut module = llparse::mir_parse::parse_file(text.into_utf8().unwrap()).unwrap();
        let function = &module.functions[0];
        let c = &mut module.contexts[0];
        let entry = c.block(function.entry(c).unwrap());
        let invoke = *entry.operations().last().unwrap();
        let result = *c
            .operation(invoke)
            .results()
            .iter()
            .find(|&&v| c.value(v).ty != Type::State)
            .unwrap();
        let unwind = entry.outgoing()[1];
        let exit = c.block(function.exit(c).unwrap()).incoming()[0];
        let errors = |c: &Context, ask| {
            function.verify_asking(c, None, &[], &RegisterUnits::EMPTY, false, ask)
        };
        assert_eq!(errors(c, true), []);
        // Read the result directly on the unwind edge, then at the join
        // where the normal destination also has an incoming path from the pad.
        for edge in [unwind, exit] {
            let operand = c.edge(edge).operands()[1];
            let saved = c.operand(operand).value;
            c.set_operand(operand, Some(result));
            let found = errors(c, true);
            assert_eq!(found, errors(c, false));
            assert!(
                found
                    .iter()
                    .any(|e| e.message == "An invoke's results exist only on its normal edge"),
                "{stage}: {found:?}"
            );
            c.set_operand(operand, saved);
        }
    }
}

const CYCLES: &str = include_str!("../../python/test/mir/verify_cycles.mi");

#[test]
fn unscheduled_cycles_report_the_operations_and_their_results() {
    let check = |text: &str| driver::compile("cycles.mi", text, &Options::default());
    check(CYCLES).unwrap();
    for (before, after, expected) in [
        (
            "g.add %a, %b",
            "g.add %a, %next",
            "g.add: Dependency cycle: g.add (%sum) reads g.add (%next) reads g.add (%sum)",
        ),
        (
            "g.state_join %s1:state, %s2:state",
            "g.state_join %s1:state, %s3:state",
            "g.state_join: Dependency cycle: g.state_join (%joined) reads g.store (%s3) reads g.state_join (%joined)",
        ),
        (
            "g.load [align=4] %q, %s",
            "g.load [align=4] %q, %s3",
            "g.load: Dependency cycle: g.load (%b, %s2) reads g.store (%s3) reads g.add (%next) reads g.add (%sum) reads g.load (%b, %s2)",
        ),
    ] {
        let text = CYCLES.replace(before, after);
        let module = llparse::mir_parse::parse_file(&text).unwrap();
        let errors = |ask| {
            module.functions[0].verify_asking(
                &module.contexts[0],
                None,
                &[],
                &RegisterUnits::EMPTY,
                false,
                ask,
            )
        };
        assert_eq!(errors(true), errors(false));
        let error = check(&text).unwrap_err();
        assert_eq!(
            error.to_string(),
            format!("Function check failed:\n  after parsing: Block ^loop: Operation {expected}")
        );
    }
}

#[test]
fn unscheduled_dependencies_can_be_deeper_than_the_call_stack() {
    use std::fmt::Write;
    let mut chain = String::new();
    for i in (1..=16_384).rev() {
        writeln!(chain, "%t{i}:llvm<i32> = g.add %t{}, %a", i - 1).unwrap();
    }
    chain.push_str("%t0:llvm<i32> = g.add %a, %b");
    let text = CYCLES
        .replace("%sum:llvm<i32> = g.add %a, %b", &chain)
        .replace(
            "%next:llvm<i32> = g.add %i, %sum",
            "%next:llvm<i32> = g.add %i, %t16384",
        );
    let module = llparse::mir_parse::parse_file(text).unwrap();
    assert!(module.verify().is_empty());
}

#[test]
fn parsed_mir_reports_each_error_of_the_first_bad_function() {
    let text = CYCLES.replace("g.add %a, %b", "g.add %a, %p");
    let error = |input: &str| {
        driver::compile("bad.mi", input, &Options::default())
            .unwrap_err()
            .to_string()
    };
    let line = "\n  after parsing: Block ^loop: Operation g.add: Operands and result need one type, got i32, ptr -> i32";
    assert_eq!(error(&text), format!("Function check failed:{line}"));
    let mut two = text.replace("g.add %i, %sum", "g.add %i, %q");
    let second = two[two.find("func @cycles").unwrap()..].replace("@cycles", "@another");
    two.push_str(&second);
    assert_eq!(error(&two), format!("Function check failed:{line}{line}"));
}
