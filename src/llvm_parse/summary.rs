//! Source grammar for ThinLTO summary definitions.
mod global_value;
mod type_id;
use super::lexical::split_top_level;
use super::{ParseError, decode_llvm_bytes, error};
use crate::llvm_ir::{Module, SummaryAccess, SummaryDefinition, SummaryKind, SummaryReference};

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
        SummaryKind::TypeId => SummaryDefinition::TypeId(type_id::parse(text, line)?),
        SummaryKind::CompatibleVTable => {
            SummaryDefinition::CompatibleVTable(type_id::compatible(graph, text, line)?)
        }
    })
}

fn fields(text: &str, line: usize) -> Result<Vec<(&str, &str)>, ParseError> {
    split_top_level(tuple(text, line)?, ',')
        .into_iter()
        .map(|field| {
            let (name, value) = field
                .trim()
                .split_once(':')
                .ok_or_else(|| error(line, "expected named summary field"))?;
            Ok((name.trim(), value.trim()))
        })
        .collect()
}

fn list(text: &str, line: usize) -> Result<Vec<&str>, ParseError> {
    let contents = tuple(text, line)?;
    if contents.trim().is_empty() {
        return Err(error(line, "expected nonempty summary list"));
    }
    Ok(split_top_level(contents, ',')
        .into_iter()
        .map(str::trim)
        .collect())
}

fn u32_value(text: &str, line: usize) -> Result<u32, ParseError> {
    u32::try_from(unsigned(text, line)?).map_err(|_| error(line, "summary integer exceeds u32"))
}

fn reference(graph: &mut Module, text: &str, line: usize) -> Result<SummaryReference, ParseError> {
    let (access, reference) = match text.split_once(char::is_whitespace) {
        Some(("readonly", reference)) => (SummaryAccess::ReadOnly, reference.trim_start()),
        Some(("writeonly", reference)) => (SummaryAccess::WriteOnly, reference.trim_start()),
        _ => (SummaryAccess::ReadWrite, text),
    };
    Ok(SummaryReference {
        target: bare_reference(graph, reference, line)?,
        access,
    })
}

fn bare_reference(
    graph: &mut Module,
    text: &str,
    line: usize,
) -> Result<crate::llvm_ir::SummaryId, ParseError> {
    let number = text
        .strip_prefix('^')
        .filter(|text| !text.is_empty() && text.bytes().all(|b| b.is_ascii_digit()))
        .ok_or_else(|| error(line, "expected summary reference"))?
        .parse()
        .map_err(|_| error(line, "invalid summary reference number"))?;
    Ok(graph.summary_reference(number))
}
