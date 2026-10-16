//! Resolve the first structured LLVM instruction forms into module-owned values.
use super::{ParseError, error, parse, split_top_level};
use crate::llvm_ir::{Item, Opcode, Type, ValueId, ValueModule, parse_type, verify_module};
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

fn operands(opcode: &Opcode, text: &str, result: bool) -> Option<Vec<String>> {
    let body = body(text, result);
    let rest = body.strip_prefix(opcode.as_str())?.trim_start();
    match opcode {
        Opcode::Ret if rest == "void" => Some(Vec::new()),
        Opcode::Ret => {
            let (_, consumed) = parse_type(rest).ok()?;
            Some(vec![rest[consumed..].trim().to_string()])
        }
        Opcode::Br if rest.starts_with("label ") => {
            Some(vec![rest.strip_prefix("label ")?.trim().to_string()])
        }
        Opcode::Br if rest.starts_with("i1 ") => {
            let fields = split_top_level(rest, ',');
            let [condition, yes, no] = fields.as_slice() else {
                return None;
            };
            Some(vec![
                condition.trim().strip_prefix("i1 ")?.to_string(),
                yes.trim().strip_prefix("label ")?.to_string(),
                no.trim().strip_prefix("label ")?.to_string(),
            ])
        }
        Opcode::Phi => Some(
            phi_incomings(rest)?
                .into_iter()
                .flat_map(|(value, block)| [value.to_string(), block.to_string()])
                .collect(),
        ),
        Opcode::Add | Opcode::Sub | Opcode::Mul | Opcode::And | Opcode::Or | Opcode::Xor => {
            let (_, consumed) = parse_type(rest).ok()?;
            let fields = split_top_level(rest[consumed..].trim(), ',');
            let [left, right] = fields.as_slice() else {
                return None;
            };
            Some(vec![left.trim().to_string(), right.trim().to_string()])
        }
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
                let Some(operands) = operands(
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
                if let Some(name) = &instruction.result {
                    named.insert(name.clone(), graph.instruction(id).unwrap().result.unwrap());
                }
                pending.push((id, operands));
            }
        }
        for (id, operands) in pending {
            let slots = graph.instruction(id).unwrap().operands().to_vec();
            for (slot, spelling) in slots.into_iter().zip(operands) {
                let name = spelling.strip_prefix('%').ok_or_else(|| {
                    error(
                        1,
                        format!("non-local operand {spelling:?} is not yet supported"),
                    )
                })?;
                let value = *named
                    .get(name)
                    .ok_or_else(|| error(1, format!("unknown value %{name}")))?;
                graph
                    .set_operand(slot, value)
                    .map_err(|err| error(1, format!("{err:?}")))?;
            }
        }
    }
    graph.verify().map_err(|err| error(1, format!("{err:?}")))?;
    Ok(graph)
}
