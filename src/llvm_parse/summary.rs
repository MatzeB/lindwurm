//! Source grammar for ThinLTO summary definitions.
mod global_value;
use super::lexical::split_top_level;
use super::{ParseError, decode_llvm_bytes, error, parse_decimal_integer};
use crate::llvm_ir::{
    Module, SummaryAccess, SummaryDefinition, SummaryField, SummaryKind, SummaryValue,
};

fn unsigned(text: &str, line: usize) -> Result<u64, ParseError> {
    if text.starts_with("u0x") {
        use num_traits::ToPrimitive;
        return super::parse_integer_literal(text)
            .map(|value| value.as_bigint().to_u64().unwrap_or(u64::MAX))
            .ok_or_else(|| error(line, "invalid unsigned summary integer"));
    }
    if text.is_empty() || !text.bytes().all(|byte| byte.is_ascii_digit()) {
        return Err(error(line, "expected unsigned summary integer"));
    }
    // LLVM's parseUInt64 uses APInt::getLimitedValue: oversized unsigned
    // source integers saturate rather than wrap. Hash words are separately
    // checked as u32 below, matching parseUInt32's stricter contract.
    Ok(text.parse().unwrap_or(u64::MAX))
}

fn tuple(text: &str, line: usize) -> Result<&str, ParseError> {
    text.strip_prefix('(')
        .and_then(|text| text.strip_suffix(')'))
        .ok_or_else(|| error(line, "expected summary tuple"))
}

fn named<'a>(text: &'a str, name: &str, line: usize) -> Result<&'a str, ParseError> {
    let (field, value) = text
        .trim()
        .split_once(':')
        .ok_or_else(|| error(line, format!("expected summary field {name}")))?;
    if field.trim() != name {
        return Err(error(line, format!("expected summary field {name}")));
    }
    Ok(value.trim())
}

pub(super) fn parse_summary_definition(
    graph: &mut Module,
    kind: SummaryKind,
    text: &str,
    line: usize,
) -> Result<SummaryDefinition, ParseError> {
    let text = text.trim();
    Ok(match kind {
        SummaryKind::Flags => SummaryDefinition::Flags(unsigned(text, line)?),
        SummaryKind::BlockCount => SummaryDefinition::BlockCount(unsigned(text, line)?),
        SummaryKind::Module => {
            let fields = split_top_level(tuple(text, line)?, ',');
            let [path, hash] = fields.as_slice() else {
                return Err(error(line, "expected module path and five-word hash"));
            };
            let path = decode_llvm_bytes(named(path, "path", line)?)
                .ok_or_else(|| error(line, "invalid module summary path"))?;
            let hash = split_top_level(tuple(named(hash, "hash", line)?, line)?, ',');
            if hash.len() != 5 {
                return Err(error(line, "module summary hash requires five u32 words"));
            }
            let mut words = [0; 5];
            for (word, text) in words.iter_mut().zip(hash) {
                *word = u32::try_from(unsigned(text.trim(), line)?)
                    .map_err(|_| error(line, "module summary hash word exceeds u32"))?;
            }
            SummaryDefinition::Module { path, hash: words }
        }
        SummaryKind::GlobalValue => {
            SummaryDefinition::GlobalValue(global_value::parse(graph, text, line)?)
        }
        SummaryKind::TypeId | SummaryKind::CompatibleVTable => {
            let SummaryValue::Tuple(fields) = parse_summary_value(graph, text, line)? else {
                return Err(error(line, "expected summary tuple"));
            };
            match kind {
                SummaryKind::TypeId => SummaryDefinition::TypeId(fields),
                SummaryKind::CompatibleVTable => SummaryDefinition::CompatibleVTable(fields),
                _ => unreachable!(),
            }
        }
    })
}

fn parse_summary_value(
    graph: &mut Module,
    text: &str,
    line: usize,
) -> Result<SummaryValue, ParseError> {
    let text = text.trim();
    if let Some(contents) = text
        .strip_prefix('(')
        .and_then(|text| text.strip_suffix(')'))
    {
        let mut fields = Vec::new();
        if !contents.trim().is_empty() {
            for field in split_top_level(contents, ',') {
                let parts = split_top_level(field.trim(), ':');
                let (name, value) = match parts.as_slice() {
                    [value] => (None, *value),
                    [name, value] if !name.trim().is_empty() => {
                        (Some(name.trim().to_string()), *value)
                    }
                    _ => return Err(error(line, "invalid summary field")),
                };
                fields.push(SummaryField {
                    name,
                    value: parse_summary_value(graph, value, line)?,
                });
            }
        }
        return Ok(SummaryValue::Tuple(fields));
    }
    if text.starts_with('"') {
        return Ok(SummaryValue::String(
            decode_llvm_bytes(text).ok_or_else(|| error(line, "invalid summary string"))?,
        ));
    }
    let (access, reference) = match text.split_once(char::is_whitespace) {
        Some(("readonly", reference)) => (SummaryAccess::ReadOnly, reference.trim_start()),
        Some(("writeonly", reference)) => (SummaryAccess::WriteOnly, reference.trim_start()),
        _ => (SummaryAccess::ReadWrite, text),
    };
    if let Some(number) = reference.strip_prefix('^') {
        let number = number
            .parse::<u64>()
            .map_err(|_| error(line, "invalid summary reference"))?;
        return Ok(SummaryValue::Reference {
            target: graph.summary_reference(number),
            access,
        });
    }
    if text == "null" {
        return Ok(SummaryValue::Null);
    }
    if let Some(value) = parse_decimal_integer(text) {
        return Ok(SummaryValue::Integer(value));
    }
    if !text.is_empty()
        && text
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'-'))
    {
        return Ok(SummaryValue::Keyword(text.to_string()));
    }
    Err(error(line, "invalid summary value"))
}
