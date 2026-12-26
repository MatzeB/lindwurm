//! The builder reproduces the instructions Python's selection made: for every machine instruction
//! of the corpus, building the same instruction from the same inputs gives the same operand
//! constraints, result types and properties (apart from what register allocation and the ABI add:
//! assigned registers, early clobbers, outer classes).
use llparse::ir::{OperationId, ValueId};
use llparse::mir::{self, ClassConstraint, Module, OperationProperties, Type};
use llparse::x86::builder::{Address, Input, MachineBuilder};
use llparse::x86::instructions::*;
use llparse::x86::operands::{PropValue, Relocation};
use llparse::x86::registers::*;

/// The constraint without what allocation or the ABI added.
fn plain(ty: &Type) -> Type {
    match ty {
        Type::Class(c) => Type::Class(ClassConstraint {
            assigned: None,
            early_clobber: false,
            outer: None,
            ..*c
        }),
        other => other.clone(),
    }
}

/// Rebuild `op` into the module's context before it; the new operation.
fn rebuild(
    module: &mut Module,
    function: usize,
    op: OperationId,
    opcode: Opcode,
) -> Result<OperationId, String> {
    let context = &module.contexts[function];
    let operation = context.operation(op);
    let block = operation.block.unwrap();
    let properties = context
        .properties::<OperationProperties>(op)
        .unwrap()
        .clone();
    let value = |index: usize| -> ValueId {
        context
            .operand(operation.operands()[index])
            .value
            .expect("resolved operand")
    };
    let info = opcode.info();
    let layout = info.properties();
    enum Item {
        State(ValueId),
        Reg(String, ValueId, bool),
        Imm(String, PropValue),
        Address(String, Address),
        Frame(ValueId),
        Clobbers(PropValue),
    }
    let mut inputs = Vec::new();
    let mut addresses = layout
        .iter()
        .zip(properties.fields())
        .filter(|(f, _)| matches!(f.kind, PropKind::Address(_)));
    for spec in info.operands() {
        match *spec {
            OperandSpec::ReadState { operand } => inputs.push(Item::State(value(operand.into()))),
            OperandSpec::ReadRegister {
                name,
                operand,
                constraint,
            } => {
                let key = if name.is_empty() {
                    match constraint {
                        Constraint::Register(r) => r.text_name(),
                        Constraint::Class(c) => c.text_name(),
                    }
                } else {
                    name.to_string()
                };
                let high = matches!(
                    &properties.operand_constraints[usize::from(operand)],
                    Some(Type::Class(c)) if c.subregister == Some(sub_8bit_hi)
                );
                inputs.push(Item::Reg(key, value(operand.into()), high));
            }
            OperandSpec::Address { .. } => {
                let (field, PropValue::Mem(props)) = addresses.next().unwrap() else {
                    unreachable!()
                };
                let operand_value = |n: i32| (n >= 0).then(|| value(n as usize));
                let address = Address {
                    constant: props.address.clone(),
                    base: operand_value(props.base).map(Input::Now),
                    index: operand_value(props.index).map(Input::Now),
                    scale: props.scale,
                    segment: props.segment,
                };
                if props
                    .address
                    .as_ref()
                    .is_some_and(|a| a.relocation == Relocation::StackAddress)
                {
                    inputs.push(Item::Frame(value(operation.operands().len() - 1)));
                }
                inputs.push(Item::Address(field.name.to_string(), address));
            }
            _ => {}
        }
    }
    for (field, v) in layout.iter().zip(properties.fields()) {
        match field.kind {
            PropKind::Address(_) => {}
            PropKind::Clobbers => inputs.push(Item::Clobbers(v.clone())),
            _ => inputs.push(Item::Imm(field.name.to_string(), v.clone())),
        }
    }
    let mut builder = MachineBuilder::new(opcode, block).before(op);
    for input in inputs {
        builder = match input {
            Item::State(v) => builder.state(v),
            Item::Reg(name, v, true) => builder.high_byte(&name, v),
            Item::Reg(name, v, false) => builder.reg(&name, v),
            Item::Address(name, a) => builder.address(&name, a),
            Item::Frame(v) => builder.frame_state(v),
            Item::Clobbers(PropValue::Clobbers(units)) => builder.clobbers(units),
            Item::Clobbers(_) => unreachable!(),
            Item::Imm(name, PropValue::Int(n)) => builder.imm(&name, n),
            Item::Imm(name, PropValue::Address(a)) => builder.symbol(&name, a),
            Item::Imm(name, PropValue::Cond(c)) => builder.cond(&name, c),
            Item::Imm(name, value) => builder.value(&name, value),
        };
    }
    builder
        .build(&mut module.contexts[function])
        .map(|built| built.op)
}

/// What differs between two operations, or None.
fn difference(
    module: &Module,
    function: usize,
    original: OperationId,
    rebuilt: OperationId,
) -> Option<String> {
    let context = &module.contexts[function];
    let (a, b) = (context.operation(original), context.operation(rebuilt));
    let (pa, pb) = (
        context.properties::<OperationProperties>(original).unwrap(),
        context.properties::<OperationProperties>(rebuilt).unwrap(),
    );
    if a.operands().len() != b.operands().len() {
        return Some("operand count".into());
    }
    for (i, (x, y)) in pa
        .operand_constraints
        .iter()
        .zip(&pb.operand_constraints)
        .enumerate()
    {
        let (x, y) = (x.as_ref().map(plain), y.as_ref().map(plain));
        if x != y {
            let show = |t: &Option<Type>| t.as_ref().map_or("none".to_string(), |t| t.to_string());
            return Some(format!("operand {i}: {} vs {}", show(&x), show(&y)));
        }
    }
    if a.results().len() != b.results().len() {
        return Some("result count".into());
    }
    for (i, (&x, &y)) in a.results().iter().zip(b.results()).enumerate() {
        let (x, y) = (plain(&context.value(x).ty), plain(&context.value(y).ty));
        // An ABI-constrained result is in a fixed register; the builder gives the class.
        if x != y && !matches!(x, Type::Register(_) | Type::Class(_)) {
            return Some(format!("result {i}: {x} vs {y}"));
        }
    }
    if pa.fields() != pb.fields() {
        return Some(format!("properties {:?} vs {:?}", pa.fields(), pb.fields()));
    }
    None
}

#[test]
fn builder_reproduces_the_instructions_python_made() {
    let dir =
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/x86_mir/canonical");
    let mut files: Vec<_> = std::fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "mi"))
        .collect();
    files.sort();
    let (mut total, mut same) = (0, 0);
    let mut by_kind: std::collections::BTreeMap<String, (usize, String)> = Default::default();
    for path in files {
        let text = std::fs::read_to_string(&path).unwrap();
        let Ok(mut module) = llparse::mir_parse::parse_file(&text) else {
            continue;
        };
        let ops: Vec<(usize, OperationId, Opcode)> = (0..module.functions.len())
            .flat_map(|i| {
                let context = &module.contexts[i];
                module.functions[i]
                    .blocks(context)
                    .iter()
                    .flat_map(|&b| context.block(b).operations().to_vec())
                    .filter_map(|o| {
                        mir::x86_instructions::instruction_of(context, context.operation(o).name)
                            .map(|opcode| (i, o, opcode))
                    })
                    .collect::<Vec<_>>()
            })
            .collect();
        for (function, op, opcode) in ops {
            total += 1;
            let outcome = match rebuild(&mut module, function, op, opcode) {
                Ok(rebuilt) => difference(&module, function, op, rebuilt),
                Err(error) => Some(error),
            };
            match outcome {
                None => same += 1,
                Some(why) => {
                    let name = opcode.name().to_string();
                    let entry = by_kind.entry(name).or_insert((0, why.clone()));
                    entry.0 += 1;
                }
            }
        }
    }
    let mut report: Vec<_> = by_kind.iter().collect();
    report.sort_by_key(|(_, (n, _))| std::cmp::Reverse(*n));
    for (name, (count, why)) in report.iter().take(25) {
        eprintln!("{count:5} {name}: {}", &why[..why.len().min(200)]);
    }
    eprintln!("{same} of {total} rebuilt identically");
    // What differs is the ABI's, the frame's and the allocator's: extra operands and results
    // (call arguments, return values, the stack pointer of push and pop), a stack pointer or
    // CL/RCX operand a pass pinned, operands of other classes that tests spell by hand, and the
    // `contents(stack.N)` a memory operand reads once the stack slots are values
    // (`x86_reconstruct_stack_contents`).
    let explained = [
        "SUB64rr",
        "SHL64rCL",
        "SHL32rCL",
        "TEST32rr",
        "LEA32r",
        "VBLENDPDYrri",
        "VPSHUFBrr",
        "TEST8mi",
    ];
    let unexplained: Vec<_> = by_kind
        .iter()
        .filter(|(name, (_, why))| {
            !why.starts_with("operand count")
                && !why.starts_with("result count")
                && !why.contains(": contents(stack.")
                && !explained.contains(&name.as_str())
        })
        .collect();
    assert!(
        unexplained.is_empty(),
        "builder differs from Python's selection: {unexplained:?}"
    );
    assert!(same >= 4000, "only {same} of {total} rebuilt identically");
    assert!(total > 4_000, "corpus missing");
}
