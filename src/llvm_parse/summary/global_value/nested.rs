//! LLVM grammar for type-ID and memory-profile function summary data.
use super::super::{named, tuple, unsigned};
use super::{bare_reference, fields, list, reference, u32_value};
use crate::llvm_ir::{
    FunctionTypeIdInfo, Module, SummaryAllocation, SummaryAllocationKind, SummaryCallsite,
    SummaryConstVirtualCall, SummaryMemoryProfile, SummaryTypeId, SummaryVirtualFunction,
};
use crate::llvm_parse::{ParseError, error};

fn type_id(
    graph: &mut Module,
    text: &[u8],
    explicit_guid: bool,
    line: usize,
) -> Result<SummaryTypeId, ParseError> {
    if text.starts_with(b"^") {
        Ok(SummaryTypeId::Reference(bare_reference(graph, text, line)?))
    } else {
        let text = if explicit_guid {
            named(text, "guid", line)?
        } else {
            text
        };
        Ok(SummaryTypeId::Guid(unsigned(text, line)?))
    }
}

fn virtual_function(
    graph: &mut Module,
    text: &[u8],
    line: usize,
) -> Result<SummaryVirtualFunction, ParseError> {
    let values = super::super::split_top_level(tuple(text, line)?, b',');
    let [id, offset] = values.as_slice() else {
        return Err(error(line, "expected virtual function type and offset"));
    };
    Ok(SummaryVirtualFunction {
        type_id: type_id(graph, id.trim_ascii(), true, line)?,
        offset: unsigned(named(offset, "offset", line)?, line)?,
    })
}

fn virtual_functions(
    graph: &mut Module,
    text: &[u8],
    line: usize,
) -> Result<Vec<SummaryVirtualFunction>, ParseError> {
    fields(text, line)?
        .into_iter()
        .map(|(name, value)| {
            if name != b"vFuncId" {
                return Err(error(line, "expected vFuncId summary field"));
            }
            virtual_function(graph, value, line)
        })
        .collect()
}

fn constant_virtual_calls(
    graph: &mut Module,
    text: &[u8],
    line: usize,
) -> Result<Vec<SummaryConstVirtualCall>, ParseError> {
    list(text, line)?
        .into_iter()
        .map(|text| {
            let fields = fields(text, line)?;
            let [(b"vFuncId", function), rest @ ..] = fields.as_slice() else {
                return Err(error(line, "expected vFuncId in constant virtual call"));
            };
            let function = virtual_function(graph, function, line)?;
            let arguments = match rest {
                [] => Vec::new(),
                [(b"args", values)] => unsigned_list(values, line)?,
                _ => return Err(error(line, "expected constant virtual call arguments")),
            };
            Ok(SummaryConstVirtualCall {
                function,
                arguments,
            })
        })
        .collect()
}

pub(super) fn type_id_info(
    result: &mut FunctionTypeIdInfo,
    graph: &mut Module,
    text: &[u8],
    line: usize,
) -> Result<(), ParseError> {
    for (name, value) in fields(text, line)? {
        match name {
            b"typeTests" => {
                for value in list(value, line)? {
                    result.type_tests.push(type_id(graph, value, false, line)?);
                }
            }
            b"typeTestAssumeVCalls" => result
                .type_test_assume_vcalls
                .extend(virtual_functions(graph, value, line)?),
            b"typeCheckedLoadVCalls" => result
                .type_checked_load_vcalls
                .extend(virtual_functions(graph, value, line)?),
            b"typeTestAssumeConstVCalls" => result
                .type_test_assume_const_vcalls
                .extend(constant_virtual_calls(graph, value, line)?),
            b"typeCheckedLoadConstVCalls" => result
                .type_checked_load_const_vcalls
                .extend(constant_virtual_calls(graph, value, line)?),
            _ => return Err(error(line, "unknown function type-ID summary field")),
        }
    }
    Ok(())
}

fn unsigned_list(text: &[u8], line: usize) -> Result<Vec<u64>, ParseError> {
    list(text, line)?
        .into_iter()
        .map(|text| unsigned(text, line))
        .collect()
}

fn allocation_kind(text: &[u8], line: usize) -> Result<SummaryAllocationKind, ParseError> {
    match text {
        b"none" => Ok(SummaryAllocationKind::None),
        b"notcold" => Ok(SummaryAllocationKind::NotCold),
        b"cold" => Ok(SummaryAllocationKind::Cold),
        b"hot" => Ok(SummaryAllocationKind::Hot),
        _ => Err(error(line, "invalid summary allocation kind")),
    }
}

pub(super) fn allocations(text: &[u8], line: usize) -> Result<Vec<SummaryAllocation>, ParseError> {
    list(text, line)?
        .into_iter()
        .map(|text| {
            let fields = fields(text, line)?;
            let [(b"versions", versions), (b"memProf", contexts)] = fields.as_slice() else {
                return Err(error(line, "expected allocation versions and memProf"));
            };
            let versions = list(versions, line)?
                .into_iter()
                .map(|text| allocation_kind(text, line))
                .collect::<Result<_, _>>()?;
            let contexts = list(contexts, line)?
                .into_iter()
                .map(|text| {
                    let fields = super::fields(text, line)?;
                    let [(b"type", kind), (b"stackIds", ids)] = fields.as_slice() else {
                        return Err(error(line, "expected profile allocation type and stackIds"));
                    };
                    Ok(SummaryMemoryProfile {
                        kind: allocation_kind(kind, line)?,
                        stack_ids: unsigned_list(ids, line)?,
                    })
                })
                .collect::<Result<_, ParseError>>()?;
            Ok(SummaryAllocation { versions, contexts })
        })
        .collect()
}

pub(super) fn callsites(
    graph: &mut Module,
    text: &[u8],
    line: usize,
) -> Result<Vec<SummaryCallsite>, ParseError> {
    list(text, line)?
        .into_iter()
        .map(|text| {
            let fields = fields(text, line)?;
            let [(b"callee", callee), (b"clones", clones), (b"stackIds", ids)] = fields.as_slice()
            else {
                return Err(error(line, "expected callsite callee, clones and stackIds"));
            };
            let callee = if *callee == b"null" {
                None
            } else {
                Some(reference(graph, callee, line)?)
            };
            let clones = list(clones, line)?
                .into_iter()
                .map(|text| u32_value(text, line))
                .collect::<Result<_, _>>()?;
            Ok(SummaryCallsite {
                callee,
                clones,
                stack_ids: unsigned_list(ids, line)?,
            })
        })
        .collect()
}

fn offset_range(
    text: &[u8],
    line: usize,
) -> Result<crate::llvm_ir::SummaryOffsetRange, ParseError> {
    use crate::llvm_ir::SummaryOffsetRange;
    use num_traits::ToPrimitive;
    let contents = text
        .strip_prefix(b"[")
        .and_then(|text| text.strip_suffix(b"]"))
        .ok_or_else(|| error(line, "expected parameter offset range [lower, upper]"))?;
    let bounds = super::super::split_top_level(contents, b',');
    let [lower, upper] = bounds.as_slice() else {
        return Err(error(line, "expected two parameter offset bounds"));
    };
    let signed = |text: &[u8]| {
        crate::llvm_parse::parse_integer_literal(text.trim_ascii())
            .and_then(|integer| integer.normalized_to_bits(64))
            .and_then(|integer| integer.as_bigint().to_i64())
            .ok_or_else(|| error(line, "invalid parameter offset integer"))
    };
    let lower = signed(lower)?;
    let upper = signed(upper)?;
    // LLVM's writer spells a full range using signed min/max. Accept that
    // intended meaning, correcting the pinned reader's equal-endpoint bug.
    if lower == i64::MIN && upper == i64::MAX {
        return Ok(SummaryOffsetRange::FULL);
    }
    let upper_exclusive = upper.wrapping_add(1);
    if lower == upper_exclusive {
        // Preserve the pinned reader's other empty/full sentinel spellings.
        return Ok(if lower == -1 {
            SummaryOffsetRange::FULL
        } else {
            SummaryOffsetRange::EMPTY
        });
    }
    Ok(SummaryOffsetRange::from_half_open(lower, upper_exclusive).unwrap())
}

pub(super) fn parameters(
    graph: &mut Module,
    text: &[u8],
    line: usize,
) -> Result<Vec<crate::llvm_ir::SummaryParameterAccess>, ParseError> {
    use crate::llvm_ir::{SummaryParameterAccess, SummaryParameterCall};
    list(text, line)?
        .into_iter()
        .map(|text| {
            let record = fields(text, line)?;
            let [(b"param", parameter), (b"offset", offsets), rest @ ..] = record.as_slice() else {
                return Err(error(line, "expected parameter number and offset range"));
            };
            let parameter = unsigned(parameter, line)?;
            let offsets = offset_range(offsets, line)?;
            let calls = match rest {
                [] => Vec::new(),
                [(b"calls", calls)] => list(calls, line)?
                    .into_iter()
                    .map(|text| {
                        let record = fields(text, line)?;
                        let [
                            (b"callee", callee),
                            (b"param", parameter),
                            (b"offset", offsets),
                        ] = record.as_slice()
                        else {
                            return Err(error(
                                line,
                                "expected parameter call callee, parameter and offset range",
                            ));
                        };
                        Ok(SummaryParameterCall {
                            callee: reference(graph, callee, line)?,
                            parameter: unsigned(parameter, line)?,
                            offsets: offset_range(offsets, line)?,
                        })
                    })
                    .collect::<Result<Vec<_>, ParseError>>()?,
                _ => return Err(error(line, "expected parameter access calls")),
            };
            Ok(SummaryParameterAccess {
                parameter,
                offsets,
                calls,
            })
        })
        .collect()
}
