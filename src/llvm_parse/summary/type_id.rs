//! Source grammar for native type-test and devirtualization summaries.
use super::{fields, list, named, reference, split_top_level, tuple, u32_value, unsigned};
use crate::llvm_ir::{
    ArgumentResolution, ArgumentResolutionKind, CompatibleVTable, CompatibleVTableSummary,
    DevirtualizationKind, DevirtualizationResolution, Module, TypeIdSummary, TypeTestKind,
    TypeTestResolution,
};
use crate::llvm_parse::{ParseError, decode_llvm_bytes, error};
use std::collections::BTreeMap;

fn bytes(text: &[u8], line: usize) -> Result<Vec<u8>, ParseError> {
    decode_llvm_bytes(text).ok_or_else(|| error(line, "invalid type-ID summary string"))
}

fn type_test(text: &[u8], line: usize) -> Result<TypeTestResolution, ParseError> {
    let fields = fields(text, line)?;
    let [(b"kind", kind), (b"sizeM1BitWidth", width), rest @ ..] = fields.as_slice() else {
        return Err(error(line, "expected type-test kind and sizeM1BitWidth"));
    };
    let kind = match *kind {
        b"unknown" => TypeTestKind::Unknown,
        b"unsat" => TypeTestKind::Unsatisfiable,
        b"byteArray" => TypeTestKind::ByteArray,
        b"inline" => TypeTestKind::Inline,
        b"single" => TypeTestKind::Single,
        b"allOnes" => TypeTestKind::AllOnes,
        _ => return Err(error(line, "invalid type-test resolution kind")),
    };
    let mut result = TypeTestResolution {
        kind,
        size_minus_one_bit_width: u32_value(width, line)?,
        ..Default::default()
    };
    for &(name, value) in rest {
        match name {
            b"alignLog2" => result.alignment_log2 = unsigned(value, line)?,
            b"sizeM1" => result.size_minus_one = unsigned(value, line)?,
            b"bitMask" => {
                result.bit_mask = u8::try_from(u32_value(value, line)?)
                    .map_err(|_| error(line, "type-test bitMask exceeds u8"))?
            }
            b"inlineBits" => result.inline_bits = unsigned(value, line)?,
            _ => return Err(error(line, "unknown type-test resolution field")),
        }
    }
    Ok(result)
}

fn by_argument(text: &[u8], line: usize) -> Result<ArgumentResolution, ParseError> {
    let fields = fields(text, line)?;
    let [(b"kind", kind), rest @ ..] = fields.as_slice() else {
        return Err(error(line, "expected argument resolution kind"));
    };
    let kind = match *kind {
        b"indir" => ArgumentResolutionKind::Indirect,
        b"uniformRetVal" => ArgumentResolutionKind::UniformReturnValue,
        b"uniqueRetVal" => ArgumentResolutionKind::UniqueReturnValue,
        b"virtualConstProp" => ArgumentResolutionKind::VirtualConstantPropagation,
        _ => return Err(error(line, "invalid argument resolution kind")),
    };
    let mut result = ArgumentResolution {
        kind,
        ..Default::default()
    };
    for &(name, value) in rest {
        match name {
            b"info" => result.info = unsigned(value, line)?,
            b"byte" => result.byte = u32_value(value, line)?,
            b"bit" => result.bit = u32_value(value, line)?,
            _ => return Err(error(line, "unknown argument resolution field")),
        }
    }
    Ok(result)
}

fn by_arguments(
    text: &[u8],
    line: usize,
) -> Result<BTreeMap<Vec<u64>, ArgumentResolution>, ParseError> {
    let fields = fields(text, line)?;
    if fields.len() % 2 != 0 {
        return Err(error(line, "expected paired args and byArg fields"));
    }
    let mut result = BTreeMap::new();
    for pair in fields.chunks_exact(2) {
        let [(b"args", arguments), (b"byArg", resolution)] = pair else {
            return Err(error(line, "expected args followed by byArg"));
        };
        // Empty argument vectors occur in native indexes and the LLVM writer
        // emits args: (). Preserve that semantic case despite its reader's do-loop.
        let arguments = if tuple(arguments, line)?.trim_ascii().is_empty() {
            Vec::new()
        } else {
            list(arguments, line)?
                .into_iter()
                .map(|text| unsigned(text, line))
                .collect::<Result<_, _>>()?
        };
        result.insert(arguments, by_argument(resolution, line)?);
    }
    Ok(result)
}

fn devirtualization(text: &[u8], line: usize) -> Result<DevirtualizationResolution, ParseError> {
    let fields = fields(text, line)?;
    let [(b"kind", kind), rest @ ..] = fields.as_slice() else {
        return Err(error(line, "expected devirtualization resolution kind"));
    };
    let kind = match *kind {
        b"indir" => DevirtualizationKind::Indirect,
        b"singleImpl" => DevirtualizationKind::SingleImplementation,
        b"branchFunnel" => DevirtualizationKind::BranchFunnel,
        _ => return Err(error(line, "invalid devirtualization resolution kind")),
    };
    let mut result = DevirtualizationResolution {
        kind,
        ..Default::default()
    };
    for &(name, value) in rest {
        match name {
            b"singleImplName" => result.single_implementation = bytes(value, line)?,
            b"resByArg" => result.by_arguments.extend(by_arguments(value, line)?),
            _ => return Err(error(line, "unknown devirtualization resolution field")),
        }
    }
    Ok(result)
}

pub(super) fn parse(text: &[u8], line: usize) -> Result<TypeIdSummary, ParseError> {
    let fields = fields(text, line)?;
    let [(b"name", name), (b"summary", summary)] = fields.as_slice() else {
        return Err(error(line, "expected type-ID name and summary"));
    };
    let name = bytes(name, line)?;
    let fields = self::fields(summary, line)?;
    let [(b"typeTestRes", resolution), rest @ ..] = fields.as_slice() else {
        return Err(error(line, "expected typeTestRes summary"));
    };
    let mut result = TypeIdSummary {
        name,
        type_test: type_test(resolution, line)?,
        ..Default::default()
    };
    let records = match rest {
        [] => return Ok(result),
        [(b"wpdResolutions", records)] => list(records, line)?,
        _ => return Err(error(line, "expected wpdResolutions summary")),
    };
    for text in records {
        let fields = self::fields(text, line)?;
        let [(b"offset", offset), (b"wpdRes", resolution)] = fields.as_slice() else {
            return Err(error(line, "expected devirtualization offset and wpdRes"));
        };
        result
            .devirtualizations
            .insert(unsigned(offset, line)?, devirtualization(resolution, line)?);
    }
    Ok(result)
}

pub(super) fn compatible(
    graph: &mut Module,
    text: &[u8],
    line: usize,
) -> Result<CompatibleVTableSummary, ParseError> {
    let fields = fields(text, line)?;
    let [(b"name", name), (b"summary", records)] = fields.as_slice() else {
        return Err(error(line, "expected compatible-vtable name and summary"));
    };
    let mut result = CompatibleVTableSummary {
        name: bytes(name, line)?,
        vtables: Vec::new(),
    };
    // A cleared compatibility list is representable in native indexes and is
    // emitted as () by LLVM's writer. Retain it rather than rejecting the entry.
    if tuple(records, line)?.trim_ascii().is_empty() {
        return Ok(result);
    }
    for record in list(records, line)? {
        let values = split_top_level(tuple(record, line)?, b',');
        let [offset, target] = values.as_slice() else {
            return Err(error(
                line,
                "expected compatible-vtable offset and reference",
            ));
        };
        result.vtables.push(CompatibleVTable {
            address_point_offset: unsigned(named(offset, "offset", line)?, line)?,
            vtable: reference(graph, target.trim_ascii(), line)?,
        });
    }
    Ok(result)
}
