//! Source grammar for native type-test and devirtualization summaries.
use super::{fields, list, named, reference, split_top_level, tuple, u32_value, unsigned};
use crate::llvm_ir::{
    ArgumentResolution, ArgumentResolutionKind, CompatibleVTable, CompatibleVTableSummary,
    DevirtualizationKind, DevirtualizationResolution, Module, TypeIdSummary, TypeTestKind,
    TypeTestResolution,
};
use crate::llvm_parse::{ParseError, decode_llvm_bytes, error};
use std::collections::BTreeMap;

fn bytes(text: &str, line: usize) -> Result<Vec<u8>, ParseError> {
    decode_llvm_bytes(text).ok_or_else(|| error(line, "invalid type-ID summary string"))
}

fn type_test(text: &str, line: usize) -> Result<TypeTestResolution, ParseError> {
    let fields = fields(text, line)?;
    let [("kind", kind), ("sizeM1BitWidth", width), rest @ ..] = fields.as_slice() else {
        return Err(error(line, "expected type-test kind and sizeM1BitWidth"));
    };
    let kind = match *kind {
        "unknown" => TypeTestKind::Unknown,
        "unsat" => TypeTestKind::Unsatisfiable,
        "byteArray" => TypeTestKind::ByteArray,
        "inline" => TypeTestKind::Inline,
        "single" => TypeTestKind::Single,
        "allOnes" => TypeTestKind::AllOnes,
        _ => return Err(error(line, "invalid type-test resolution kind")),
    };
    let mut result = TypeTestResolution {
        kind,
        size_minus_one_bit_width: u32_value(width, line)?,
        ..Default::default()
    };
    for &(name, value) in rest {
        match name {
            "alignLog2" => result.alignment_log2 = unsigned(value, line)?,
            "sizeM1" => result.size_minus_one = unsigned(value, line)?,
            "bitMask" => {
                result.bit_mask = u8::try_from(u32_value(value, line)?)
                    .map_err(|_| error(line, "type-test bitMask exceeds u8"))?
            }
            "inlineBits" => result.inline_bits = unsigned(value, line)?,
            _ => return Err(error(line, "unknown type-test resolution field")),
        }
    }
    Ok(result)
}

fn by_argument(text: &str, line: usize) -> Result<ArgumentResolution, ParseError> {
    let fields = fields(text, line)?;
    let [("kind", kind), rest @ ..] = fields.as_slice() else {
        return Err(error(line, "expected argument resolution kind"));
    };
    let kind = match *kind {
        "indir" => ArgumentResolutionKind::Indirect,
        "uniformRetVal" => ArgumentResolutionKind::UniformReturnValue,
        "uniqueRetVal" => ArgumentResolutionKind::UniqueReturnValue,
        "virtualConstProp" => ArgumentResolutionKind::VirtualConstantPropagation,
        _ => return Err(error(line, "invalid argument resolution kind")),
    };
    let mut result = ArgumentResolution {
        kind,
        ..Default::default()
    };
    for &(name, value) in rest {
        match name {
            "info" => result.info = unsigned(value, line)?,
            "byte" => result.byte = u32_value(value, line)?,
            "bit" => result.bit = u32_value(value, line)?,
            _ => return Err(error(line, "unknown argument resolution field")),
        }
    }
    Ok(result)
}

fn by_arguments(
    text: &str,
    line: usize,
) -> Result<BTreeMap<Vec<u64>, ArgumentResolution>, ParseError> {
    let fields = fields(text, line)?;
    if fields.len() % 2 != 0 {
        return Err(error(line, "expected paired args and byArg fields"));
    }
    let mut result = BTreeMap::new();
    for pair in fields.chunks_exact(2) {
        let [("args", arguments), ("byArg", resolution)] = pair else {
            return Err(error(line, "expected args followed by byArg"));
        };
        // Empty argument vectors occur in native indexes and the LLVM writer
        // emits args: (). Preserve that semantic case despite its reader's do-loop.
        let arguments = if tuple(arguments, line)?.trim().is_empty() {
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

fn devirtualization(text: &str, line: usize) -> Result<DevirtualizationResolution, ParseError> {
    let fields = fields(text, line)?;
    let [("kind", kind), rest @ ..] = fields.as_slice() else {
        return Err(error(line, "expected devirtualization resolution kind"));
    };
    let kind = match *kind {
        "indir" => DevirtualizationKind::Indirect,
        "singleImpl" => DevirtualizationKind::SingleImplementation,
        "branchFunnel" => DevirtualizationKind::BranchFunnel,
        _ => return Err(error(line, "invalid devirtualization resolution kind")),
    };
    let mut result = DevirtualizationResolution {
        kind,
        ..Default::default()
    };
    for &(name, value) in rest {
        match name {
            "singleImplName" => result.single_implementation = bytes(value, line)?,
            "resByArg" => result.by_arguments.extend(by_arguments(value, line)?),
            _ => return Err(error(line, "unknown devirtualization resolution field")),
        }
    }
    Ok(result)
}

pub(super) fn parse(text: &str, line: usize) -> Result<TypeIdSummary, ParseError> {
    let fields = fields(text, line)?;
    let [("name", name), ("summary", summary)] = fields.as_slice() else {
        return Err(error(line, "expected type-ID name and summary"));
    };
    let name = bytes(name, line)?;
    let fields = self::fields(summary, line)?;
    let [("typeTestRes", resolution), rest @ ..] = fields.as_slice() else {
        return Err(error(line, "expected typeTestRes summary"));
    };
    let mut result = TypeIdSummary {
        name,
        type_test: type_test(resolution, line)?,
        ..Default::default()
    };
    let records = match rest {
        [] => return Ok(result),
        [("wpdResolutions", records)] => list(records, line)?,
        _ => return Err(error(line, "expected wpdResolutions summary")),
    };
    for text in records {
        let fields = self::fields(text, line)?;
        let [("offset", offset), ("wpdRes", resolution)] = fields.as_slice() else {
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
    text: &str,
    line: usize,
) -> Result<CompatibleVTableSummary, ParseError> {
    let fields = fields(text, line)?;
    let [("name", name), ("summary", records)] = fields.as_slice() else {
        return Err(error(line, "expected compatible-vtable name and summary"));
    };
    let mut result = CompatibleVTableSummary {
        name: bytes(name, line)?,
        vtables: Vec::new(),
    };
    // A cleared compatibility list is representable in native indexes and is
    // emitted as () by LLVM's writer. Retain it rather than rejecting the entry.
    if tuple(records, line)?.trim().is_empty() {
        return Ok(result);
    }
    for record in list(records, line)? {
        let values = split_top_level(tuple(record, line)?, ',');
        let [offset, target] = values.as_slice() else {
            return Err(error(
                line,
                "expected compatible-vtable offset and reference",
            ));
        };
        result.vtables.push(CompatibleVTable {
            address_point_offset: unsigned(named(offset, "offset", line)?, line)?,
            vtable: reference(graph, target.trim(), line)?,
        });
    }
    Ok(result)
}
