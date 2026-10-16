//! Scalar GEP preparation for the first codegen stage.
use super::replace_all_local_uses;
use crate::llvm_ir::{DataLayout, Function, Type, parse_type};
use crate::llvm_parse::{parse_instruction, sigil_name, split_top_level};
use std::collections::{HashMap, HashSet};

enum Prepared {
    Forms(Vec<String>),
    Alias(String),
}

fn local_or_global(value: &str) -> bool {
    matches!(value.as_bytes().first(), Some(b'%' | b'@'))
        && sigil_name(value, 0).is_some_and(|(_, end)| end == value.len())
}

fn fresh(names: &mut HashSet<String>, serial: &mut usize) -> String {
    loop {
        let candidate = format!("gep.prep.{serial}");
        *serial += 1;
        if names.insert(candidate.clone()) {
            return candidate;
        }
    }
}

fn signed(value: i128, bits: u32) -> Option<i128> {
    if bits == 0 || bits > 64 {
        return None;
    }
    let modulus = 1i128 << bits;
    let low = value.rem_euclid(modulus);
    Some(if low >= modulus / 2 {
        low - modulus
    } else {
        low
    })
}

fn prepared(
    text: &str,
    layout: &DataLayout,
    names: &mut HashSet<String>,
    serial: &mut usize,
) -> Option<Prepared> {
    let (result, mut body) = text.split_once(" = getelementptr ")?;
    let result = result.strip_prefix('%')?;
    if result.is_empty() {
        return None;
    }
    let mut nsw = false;
    let mut nuw = false;
    loop {
        if let Some(tail) = body
            .strip_prefix("inbounds ")
            .or_else(|| body.strip_prefix("nusw "))
        {
            nsw = true;
            body = tail;
        } else if let Some(tail) = body.strip_prefix("nuw ") {
            nuw = true;
            body = tail;
        } else {
            break;
        }
    }
    let fields: Vec<_> = split_top_level(body, ',')
        .into_iter()
        .map(str::trim)
        .collect();
    let [source, base, indices @ ..] = fields.as_slice() else {
        return None;
    };
    if indices.is_empty() {
        return None;
    }
    let (mut current, consumed) = parse_type(source).ok()?;
    if consumed != source.len() {
        return None;
    }
    layout.alloc_size(&current).ok()?;
    let (pointer_type, consumed) = parse_type(base).ok()?;
    let Type::Pointer { address_space } = pointer_type else {
        return None;
    };
    let base_value = base[consumed..].trim();
    if !local_or_global(base_value) {
        return None;
    }
    let index_bits = u32::try_from(layout.index_size_bits(address_space).ok()?).ok()?;
    let mut terms = Vec::new();
    let mut constant = 0i128;
    for (position, field) in indices.iter().enumerate() {
        let (index_type, consumed) = parse_type(field).ok()?;
        let Type::Integer(source_bits) = index_type else {
            return None;
        };
        let index = field[consumed..].trim();
        let stride = if position == 0 {
            layout.alloc_size(&current).ok()?
        } else {
            current = layout.resolve_named(&current).ok()?;
            match current {
                Type::Struct { ref fields, .. } => {
                    if source_bits != 32 {
                        return None;
                    }
                    let field = usize::try_from(signed(index.parse().ok()?, 32)?).ok()?;
                    let offset = layout
                        .struct_layout(&current)
                        .ok()?
                        .field_offsets
                        .get(field)
                        .copied()?;
                    constant = constant.checked_add(i128::from(offset))?;
                    current = fields.get(field)?.clone();
                    continue;
                }
                Type::Array { ref element, .. } => {
                    current = element.as_ref().clone();
                    layout.alloc_size(&current).ok()?
                }
                Type::Vector {
                    ref element,
                    scalable: false,
                    ..
                } => {
                    current = element.as_ref().clone();
                    match &current {
                        Type::Integer(bits) | Type::Byte(bits) if bits % 8 != 0 => return None,
                        Type::Pointer { address_space }
                        | Type::TypedPointer { address_space, .. }
                            if layout.pointer_size_bits(*address_space).ok()? % 8 != 0 =>
                        {
                            return None;
                        }
                        _ => {}
                    }
                    layout.store_size(&current).ok()?
                }
                _ => return None,
            }
        };
        let stride = signed(i128::from(stride), index_bits)?;
        if index.starts_with('%') && local_or_global(index) {
            if stride != 0 {
                terms.push((index.to_string(), source_bits, stride));
            }
        } else {
            let value = signed(index.parse().ok()?, source_bits)?;
            constant = constant.checked_add(value.checked_mul(stride)?)?;
        }
    }
    let constant = signed(constant, index_bits)?;
    if terms.is_empty() && constant == 0 {
        return Some(Prepared::Alias(base_value.to_string()));
    }
    let mut output = Vec::new();
    let pointer_spelling = base[..consumed].trim_end();
    let mut pointer = base_value.to_string();
    for (term_index, (index, source_bits, stride)) in terms.iter().enumerate() {
        let mut value = index.clone();
        if *source_bits != index_bits {
            let name = fresh(names, serial);
            let cast = if *source_bits < index_bits {
                "sext"
            } else {
                "trunc"
            };
            output.push(format!(
                "%{name} = {cast} i{source_bits} {value} to i{index_bits}"
            ));
            value = format!("%{name}");
        }
        if *stride != 1 {
            let name = fresh(names, serial);
            let flags = match (nsw, nuw) {
                (true, true) => " nuw nsw",
                (true, false) => " nsw",
                (false, true) => " nuw",
                (false, false) => "",
            };
            output.push(format!(
                "%{name} = mul{flags} i{index_bits} {value}, {stride}"
            ));
            value = format!("%{name}");
        }
        let generated = fresh(names, serial);
        let last = term_index + 1 == terms.len() && constant == 0;
        let name = if last { result } else { &generated };
        output.push(format!(
            "%{name} = getelementptr i8, {pointer_spelling} {pointer}, i{index_bits} {value}"
        ));
        pointer = format!("%{name}");
    }
    if constant != 0 {
        let _ = fresh(names, serial);
        output.push(format!(
            "%{result} = getelementptr i8, {pointer_spelling} {pointer}, i{index_bits} {constant}"
        ));
    }
    Some(Prepared::Forms(output))
}

/// Lower the simple scalar one-index GEP forms that can be represented without
/// changing an SSA graph. Return `Err(())` before mutation on an unknown form.
pub(super) fn lower_simple_scalar_geps(
    function: &mut Function,
    layout: &DataLayout,
) -> Result<bool, ()> {
    let mut names: HashSet<String> = function
        .parameters
        .iter()
        .filter_map(|parameter| parameter.name.clone())
        .chain(
            function
                .blocks
                .iter()
                .filter_map(|block| block.label.clone()),
        )
        .chain(
            function
                .instructions()
                .filter_map(|instruction| instruction.result.clone()),
        )
        .collect();
    let mut serial = 0;
    let mut changed = false;
    let mut aliases = HashMap::new();
    let mut new_blocks = Vec::with_capacity(function.blocks.len());
    for block in &function.blocks {
        let mut rewritten = block.clone();
        rewritten.instructions.clear();
        for instruction in &block.instructions {
            if !instruction.text.contains("getelementptr") {
                rewritten.instructions.push(instruction.clone());
                continue;
            }
            if instruction.opcode != "getelementptr" {
                return Err(());
            }
            match prepared(&instruction.text, layout, &mut names, &mut serial).ok_or(())? {
                Prepared::Forms(forms) => {
                    if forms.len() == 1 && forms[0] == instruction.text {
                        rewritten.instructions.push(instruction.clone());
                        continue;
                    }
                    for form in forms {
                        rewritten
                            .instructions
                            .push(parse_instruction(&form, 0).map_err(|_| ())?);
                    }
                }
                Prepared::Alias(base) => {
                    aliases.insert(instruction.result.clone().ok_or(())?, base);
                }
            }
            changed = true;
        }
        new_blocks.push(rewritten);
    }
    let mut rewritten = function.clone();
    rewritten.blocks = new_blocks;
    for (old, base) in &aliases {
        let mut target = base.as_str();
        let mut seen = HashSet::new();
        loop {
            let Some((name, end)) = sigil_name(target, 0) else {
                return Err(());
            };
            if end != target.len() || !local_or_global(target) {
                return Err(());
            }
            if target.starts_with('@') {
                break;
            }
            let Some(next) = aliases.get(&name) else {
                break;
            };
            if !seen.insert(name) {
                return Err(());
            }
            target = next;
        }
        replace_all_local_uses(&mut rewritten, old, target).map_err(|_| ())?;
    }
    *function = rewritten;
    Ok(changed)
}
