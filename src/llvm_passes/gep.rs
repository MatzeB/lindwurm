//! Scalar GEP preparation for the first codegen stage.
use crate::llvm_ir::{DataLayout, Function, Type, parse_type};
use crate::llvm_parse::{parse_instruction, sigil_name, split_top_level};
use std::collections::HashSet;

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
) -> Option<Vec<String>> {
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
    let [source, base, index] = fields.as_slice() else {
        return None;
    };
    let (source_type, consumed) = parse_type(source).ok()?;
    if consumed != source.len() {
        return None;
    }
    let stride = i64::try_from(layout.alloc_size(&source_type).ok()?).ok()?;
    if stride == 0 {
        return None;
    }
    let (pointer_type, consumed) = parse_type(base).ok()?;
    let Type::Pointer { address_space } = pointer_type else {
        return None;
    };
    let base_value = base[consumed..].trim();
    if !local_or_global(base_value) {
        return None;
    }
    let index_bits = u32::try_from(layout.index_size_bits(address_space).ok()?).ok()?;
    let (index_type, consumed) = parse_type(index).ok()?;
    let Type::Integer(source_bits) = index_type else {
        return None;
    };
    let index = index[consumed..].trim();
    let mut output = Vec::new();
    let offset = if index.starts_with('%') && local_or_global(index) {
        let mut value = index.to_string();
        if source_bits != index_bits {
            let name = fresh(names, serial);
            let cast = if source_bits < index_bits {
                "sext"
            } else {
                "trunc"
            };
            output.push(format!(
                "%{name} = {cast} i{source_bits} {value} to i{index_bits}"
            ));
            value = format!("%{name}");
        }
        if stride != 1 {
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
        value
    } else {
        let value = signed(index.parse::<i128>().ok()?, source_bits)?;
        signed(value.checked_mul(stride as i128)?, index_bits)?.to_string()
    };
    output.push(format!(
        "%{result} = getelementptr i8, {} {base_value}, i{index_bits} {offset}",
        &base[..consumed]
    ));
    Some(output)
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
            let forms = prepared(&instruction.text, layout, &mut names, &mut serial).ok_or(())?;
            if forms.len() == 1 && forms[0] == instruction.text {
                rewritten.instructions.push(instruction.clone());
                continue;
            }
            for form in forms {
                rewritten
                    .instructions
                    .push(parse_instruction(&form, 0).map_err(|_| ())?);
            }
            changed = true;
        }
        new_blocks.push(rewritten);
    }
    function.blocks = new_blocks;
    Ok(changed)
}
