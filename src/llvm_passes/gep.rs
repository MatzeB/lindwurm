//! Scalar GEP preparation for the first codegen stage.
use crate::llvm_ir::parse_type;
use crate::llvm_ir::{DataLayout, Function};
use crate::llvm_parse::{parse_instruction, sigil_name};
use std::collections::HashSet;

fn local_or_global(value: &str) -> bool {
    matches!(value.as_bytes().first(), Some(b'%' | b'@'))
        && sigil_name(value, 0).is_some_and(|(_, end)| end == value.len())
}

fn prepared(
    text: &str,
    layout: &DataLayout,
    names: &mut HashSet<String>,
    serial: &mut usize,
) -> Option<Vec<String>> {
    let (result, body) = text.split_once(" = getelementptr ")?;
    let result = result.strip_prefix('%')?;
    if result.is_empty()
        || body.starts_with("inbounds ")
        || body.starts_with("nusw ")
        || body.starts_with("nuw ")
    {
        return None;
    }
    let fields: Vec<_> = body.split(',').map(str::trim).collect();
    let [source, base, index] = fields.as_slice() else {
        return None;
    };
    let (source_type, consumed) = parse_type(source).ok()?;
    if consumed != source.len() || layout.index_size_bits(0).ok()? != 64 {
        return None;
    }
    let stride = i64::try_from(layout.alloc_size(&source_type).ok()?).ok()?;
    if stride == 0 {
        return None;
    }
    let base = base.strip_prefix("ptr ")?;
    if !local_or_global(base) {
        return None;
    }
    let index = index.strip_prefix("i64 ")?;
    let mut output = Vec::new();
    let offset = if local_or_global(index) && index.starts_with('%') {
        if stride == 1 {
            index.to_string()
        } else {
            let name = loop {
                let candidate = format!("gep.prep.{serial}");
                *serial += 1;
                if names.insert(candidate.clone()) {
                    break candidate;
                }
            };
            output.push(format!("%{name} = mul i64 {index}, {stride}"));
            format!("%{name}")
        }
    } else {
        let value = index.parse::<i64>().ok()?;
        value.checked_mul(stride)?.to_string()
    };
    output.push(format!(
        "%{result} = getelementptr i8, ptr {base}, i64 {offset}"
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
