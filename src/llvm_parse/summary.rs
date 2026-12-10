//! Source grammar for ThinLTO summary definitions.
mod global_value;
mod type_id;
use super::lexical::split_top_level;
use super::{ParseError, decode_llvm_bytes, error};
use crate::bytes::ByteStrExt;
use crate::llvm_ir::{Module, SummaryAccess, SummaryDefinition, SummaryKind, SummaryReference};

fn unsigned(text: &[u8], line: usize) -> Result<u64, ParseError> {
    if text.starts_with(b"u0x") {
        use num_traits::ToPrimitive;
        return super::parse_integer_literal(text)
            .map(|value| value.as_bigint().to_u64().unwrap_or(u64::MAX))
            .ok_or_else(|| error(line, "invalid unsigned summary integer"));
    }
    if text.is_empty() || !text.iter().all(|byte| byte.is_ascii_digit()) {
        return Err(error(line, "expected unsigned summary integer"));
    }
    // LLVM's parseUInt64 uses APInt::getLimitedValue: oversized unsigned
    // source integers saturate rather than wrap. Hash words are separately
    // checked as u32 below, matching parseUInt32's stricter contract.
    Ok(text.parse_ascii().unwrap_or(u64::MAX))
}

fn tuple(text: &[u8], line: usize) -> Result<&[u8], ParseError> {
    text.strip_prefix(b"(")
        .and_then(|text| text.strip_suffix(b")"))
        .ok_or_else(|| error(line, "expected summary tuple"))
}

fn named<'a>(text: &'a [u8], name: &str, line: usize) -> Result<&'a [u8], ParseError> {
    let (field, value) = text
        .trim_ascii()
        .split_once_at(b':')
        .ok_or_else(|| error(line, format!("expected summary field {name}")))?;
    if field.trim_ascii() != name.as_bytes() {
        return Err(error(line, format!("expected summary field {name}")));
    }
    Ok(value.trim_ascii())
}

pub(super) fn parse_summary_definition(
    graph: &mut Module,
    kind: SummaryKind,
    text: &[u8],
    line: usize,
) -> Result<SummaryDefinition, ParseError> {
    let text = text.trim_ascii();
    Ok(match kind {
        SummaryKind::Flags => SummaryDefinition::Flags(unsigned(text, line)?),
        SummaryKind::BlockCount => SummaryDefinition::BlockCount(unsigned(text, line)?),
        SummaryKind::Module => {
            let fields = split_top_level(tuple(text, line)?, b',');
            let [path, hash] = fields.as_slice() else {
                return Err(error(line, "expected module path and five-word hash"));
            };
            let path = decode_llvm_bytes(named(path, "path", line)?)
                .ok_or_else(|| error(line, "invalid module summary path"))?;
            let hash = split_top_level(tuple(named(hash, "hash", line)?, line)?, b',');
            if hash.len() != 5 {
                return Err(error(line, "module summary hash requires five u32 words"));
            }
            let mut words = [0; 5];
            for (word, text) in words.iter_mut().zip(hash) {
                *word = u32::try_from(unsigned(text.trim_ascii(), line)?)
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

/// A summary field: its name and its value.
type Field<'a> = (&'a [u8], &'a [u8]);

fn fields(text: &[u8], line: usize) -> Result<Vec<Field<'_>>, ParseError> {
    split_top_level(tuple(text, line)?, b',')
        .into_iter()
        .map(|field| {
            let (name, value) = field
                .trim_ascii()
                .split_once_at(b':')
                .ok_or_else(|| error(line, "expected named summary field"))?;
            Ok((name.trim_ascii(), value.trim_ascii()))
        })
        .collect()
}

fn list(text: &[u8], line: usize) -> Result<Vec<&[u8]>, ParseError> {
    let contents = tuple(text, line)?;
    if contents.trim_ascii().is_empty() {
        return Err(error(line, "expected nonempty summary list"));
    }
    Ok(split_top_level(contents, b',')
        .into_iter()
        .map(<[u8]>::trim_ascii)
        .collect())
}

fn u32_value(text: &[u8], line: usize) -> Result<u32, ParseError> {
    u32::try_from(unsigned(text, line)?).map_err(|_| error(line, "summary integer exceeds u32"))
}

fn reference(graph: &mut Module, text: &[u8], line: usize) -> Result<SummaryReference, ParseError> {
    let (access, reference) = match text.split_once_whitespace() {
        Some((b"readonly", reference)) => (SummaryAccess::ReadOnly, reference.trim_ascii_start()),
        Some((b"writeonly", reference)) => (SummaryAccess::WriteOnly, reference.trim_ascii_start()),
        _ => (SummaryAccess::ReadWrite, text),
    };
    Ok(SummaryReference {
        target: bare_reference(graph, reference, line)?,
        access,
    })
}

fn bare_reference(
    graph: &mut Module,
    text: &[u8],
    line: usize,
) -> Result<crate::llvm_ir::SummaryId, ParseError> {
    let number = text
        .strip_prefix(b"^")
        .filter(|text| !text.is_empty() && text.iter().all(|b| b.is_ascii_digit()))
        .ok_or_else(|| error(line, "expected summary reference"))?
        .parse_ascii()
        .map_err(|_| error(line, "invalid summary reference number"))?;
    Ok(graph.summary_reference(number))
}
