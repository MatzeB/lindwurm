//! Resolve the first structured LLVM instruction forms into module-owned values.
use super::{ParseError, error, parse, split_top_level};
use crate::llvm_ir::{
    FunctionId, InstructionId, IntegerFlags, Item, Opcode, Type, ValueId, ValueModule, parse_type,
    verify_module,
};
use std::collections::HashMap;

fn bare_name(name: &str) -> bool {
    !name.is_empty()
        && name
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'$' | b'-'))
}

fn body(text: &str, result: bool) -> &str {
    if result {
        text.split_once(" = ").map_or(text, |(_, body)| body)
    } else {
        text
    }
}

fn phi_incomings(rest: &str) -> Option<Vec<(&str, &str)>> {
    let (ty, consumed) = parse_type(rest).ok()?;
    if ty == Type::Void {
        return None;
    }
    let mut incoming = Vec::new();
    for field in split_top_level(rest[consumed..].trim(), ',') {
        let contents = field.trim().strip_prefix('[')?.strip_suffix(']')?;
        let fields = split_top_level(contents, ',');
        let [value, block] = fields.as_slice() else {
            return None;
        };
        incoming.push((value.trim(), block.trim()));
    }
    Some(incoming)
}

fn arithmetic_rest<'a>(opcode: &Opcode, mut rest: &'a str) -> Option<(IntegerFlags, &'a str)> {
    let mut flags = IntegerFlags::default();
    if matches!(opcode, Opcode::Add | Opcode::Sub | Opcode::Mul) {
        loop {
            if let Some(tail) = rest.strip_prefix("nuw ") {
                if flags.nuw {
                    return None;
                }
                flags.nuw = true;
                rest = tail;
            } else if let Some(tail) = rest.strip_prefix("nsw ") {
                if flags.nsw {
                    return None;
                }
                flags.nsw = true;
                rest = tail;
            } else {
                break;
            }
        }
    }
    Some((flags, rest))
}

fn operands(opcode: &Opcode, text: &str, result: bool) -> Option<(Vec<String>, IntegerFlags)> {
    let body = body(text, result);
    let rest = body.strip_prefix(opcode.as_str())?.trim_start();
    let no_flags = IntegerFlags::default();
    match opcode {
        Opcode::Ret if rest == "void" => Some((Vec::new(), no_flags)),
        Opcode::Ret => {
            let (_, consumed) = parse_type(rest).ok()?;
            Some((vec![rest[consumed..].trim().to_string()], no_flags))
        }
        Opcode::Br if rest.starts_with("label ") => Some((
            vec![rest.strip_prefix("label ")?.trim().to_string()],
            no_flags,
        )),
        Opcode::Br if rest.starts_with("i1 ") => {
            let fields = split_top_level(rest, ',');
            let [condition, yes, no] = fields.as_slice() else {
                return None;
            };
            Some((
                vec![
                    condition.trim().strip_prefix("i1 ")?.to_string(),
                    yes.trim().strip_prefix("label ")?.to_string(),
                    no.trim().strip_prefix("label ")?.to_string(),
                ],
                no_flags,
            ))
        }
        Opcode::Phi => Some((
            phi_incomings(rest)?
                .into_iter()
                .flat_map(|(value, block)| [value.to_string(), block.to_string()])
                .collect(),
            no_flags,
        )),
        Opcode::Add | Opcode::Sub | Opcode::Mul | Opcode::And | Opcode::Or | Opcode::Xor => {
            let (flags, rest) = arithmetic_rest(opcode, rest)?;
            let (_, consumed) = parse_type(rest).ok()?;
            let fields = split_top_level(rest[consumed..].trim(), ',');
            let [left, right] = fields.as_slice() else {
                return None;
            };
            Some((
                vec![left.trim().to_string(), right.trim().to_string()],
                flags,
            ))
        }
        _ => None,
    }
}

fn operand_type(
    graph: &ValueModule,
    function: FunctionId,
    instruction: InstructionId,
    index: usize,
) -> Option<Type> {
    let instruction = graph.instruction(instruction).ok()?;
    match instruction.opcode {
        Opcode::Ret => Some(graph.function(function).ok()?.return_type.clone()),
        Opcode::Br => Some(if instruction.operands().len() == 3 && index == 0 {
            Type::Integer(1)
        } else {
            Type::Label
        }),
        Opcode::Phi if index % 2 == 1 => Some(Type::Label),
        Opcode::Phi
        | Opcode::Add
        | Opcode::Sub
        | Opcode::Mul
        | Opcode::And
        | Opcode::Or
        | Opcode::Xor => Some(graph.value(instruction.result?).ok()?.ty.clone()),
        _ => None,
    }
}

/// Parse the supported structured subset directly into a use-def graph.
/// Unsupported syntax is an error; the broader source-retaining parser remains
/// available while opcode-specific lowering is extended.
pub fn parse_value_module(input: &str) -> Result<ValueModule, ParseError> {
    let syntax = parse(input)?;
    verify_module(&syntax).map_err(|err| error(1, err.to_string()))?;
    let mut graph = ValueModule::new();
    for item in &syntax.items {
        let Item::Function(function) = item else {
            return Err(error(1, "module item is not supported by the value parser"));
        };
        if function.declaration || function.variadic {
            return Err(error(
                1,
                "function declaration is not supported by the value parser",
            ));
        }
        if !bare_name(&function.name) {
            return Err(error(
                1,
                "quoted function name is not supported by the value parser",
            ));
        }
        let function_id =
            graph.add_function_with_type(&function.name, function.return_type.clone());
        let mut named: HashMap<String, ValueId> = HashMap::new();
        for parameter in &function.parameters {
            let Some(name) = &parameter.name else {
                return Err(error(
                    1,
                    "unnamed parameter is not supported by the value parser",
                ));
            };
            if !bare_name(name) {
                return Err(error(
                    1,
                    "quoted parameter name is not supported by the value parser",
                ));
            }
            let value = graph
                .add_argument(function_id, parameter.ty.clone(), Some(name.clone()))
                .map_err(|err| error(1, format!("{err:?}")))?;
            named.insert(name.clone(), value);
        }
        let mut pending = Vec::new();
        for block in &function.blocks {
            let Some(label) = &block.label else {
                return Err(error(
                    1,
                    "unnamed block is not supported by the value parser",
                ));
            };
            if !bare_name(label) {
                return Err(error(
                    1,
                    "quoted block name is not supported by the value parser",
                ));
            }
            let block_id = graph
                .append_block(function_id, Some(label.clone()))
                .map_err(|err| error(1, format!("{err:?}")))?;
            named.insert(label.clone(), graph.block(block_id).unwrap().value);
            for instruction in &block.instructions {
                let Some((operands, flags)) = operands(
                    &instruction.opcode,
                    &instruction.text,
                    instruction.result.is_some(),
                ) else {
                    return Err(error(
                        1,
                        format!(
                            "unsupported value opcode or form: {}",
                            instruction.opcode.as_str()
                        ),
                    ));
                };
                let result = match (&instruction.result, &instruction.result_type) {
                    (Some(name), Some(ty)) if bare_name(name) => {
                        Some((ty.clone(), Some(name.clone())))
                    }
                    (None, None) => None,
                    _ => return Err(error(1, "instruction result type is unavailable")),
                };
                let id = graph
                    .append_instruction(
                        block_id,
                        instruction.opcode.clone(),
                        result,
                        operands.len(),
                    )
                    .map_err(|err| error(1, format!("{err:?}")))?;
                graph
                    .set_integer_flags(id, flags)
                    .map_err(|err| error(1, format!("{err:?}")))?;
                if let Some(name) = &instruction.result {
                    named.insert(name.clone(), graph.instruction(id).unwrap().result.unwrap());
                }
                pending.push((id, operands));
            }
        }
        for (id, operands) in pending {
            let slots = graph.instruction(id).unwrap().operands().to_vec();
            for (index, (slot, spelling)) in slots.into_iter().zip(operands).enumerate() {
                let expected = operand_type(&graph, function_id, id, index)
                    .ok_or_else(|| error(1, "operand type is unavailable"))?;
                let value = if let Some(name) = spelling.strip_prefix('%') {
                    *named
                        .get(name)
                        .ok_or_else(|| error(1, format!("unknown value %{name}")))?
                } else if expected == Type::Label {
                    return Err(error(1, "block operand must name a block"));
                } else {
                    graph
                        .add_literal_constant(expected.clone(), &spelling)
                        .map_err(|err| error(1, format!("{err:?}: {spelling}")))?
                };
                if graph.value(value).unwrap().ty != expected {
                    return Err(error(1, format!("operand {spelling} has the wrong type")));
                }
                graph
                    .set_operand(slot, value)
                    .map_err(|err| error(1, format!("{err:?}")))?;
            }
        }
    }
    graph.verify().map_err(|err| error(1, format!("{err:?}")))?;
    Ok(graph)
}
