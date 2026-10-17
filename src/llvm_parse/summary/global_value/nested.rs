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
    text: &str,
    explicit_guid: bool,
    line: usize,
) -> Result<SummaryTypeId, ParseError> {
    if text.starts_with('^') {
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
    text: &str,
    line: usize,
) -> Result<SummaryVirtualFunction, ParseError> {
    let values = super::super::split_top_level(tuple(text, line)?, ',');
    let [id, offset] = values.as_slice() else {
        return Err(error(line, "expected virtual function type and offset"));
    };
    Ok(SummaryVirtualFunction {
        type_id: type_id(graph, id.trim(), true, line)?,
        offset: unsigned(named(offset, "offset", line)?, line)?,
    })
}

fn virtual_functions(
    graph: &mut Module,
    text: &str,
    line: usize,
) -> Result<Vec<SummaryVirtualFunction>, ParseError> {
    fields(text, line)?
        .into_iter()
        .map(|(name, value)| {
            if name != "vFuncId" {
                return Err(error(line, "expected vFuncId summary field"));
            }
            virtual_function(graph, value, line)
        })
        .collect()
}

fn constant_virtual_calls(
    graph: &mut Module,
    text: &str,
    line: usize,
) -> Result<Vec<SummaryConstVirtualCall>, ParseError> {
    list(text, line)?
        .into_iter()
        .map(|text| {
            let fields = fields(text, line)?;
            let [("vFuncId", function), rest @ ..] = fields.as_slice() else {
                return Err(error(line, "expected vFuncId in constant virtual call"));
            };
            let function = virtual_function(graph, function, line)?;
            let arguments = match rest {
                [] => Vec::new(),
                [("args", values)] => unsigned_list(values, line)?,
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
    text: &str,
    line: usize,
) -> Result<(), ParseError> {
    for (name, value) in fields(text, line)? {
        match name {
            "typeTests" => {
                for value in list(value, line)? {
                    result.type_tests.push(type_id(graph, value, false, line)?);
                }
            }
            "typeTestAssumeVCalls" => result
                .type_test_assume_vcalls
                .extend(virtual_functions(graph, value, line)?),
            "typeCheckedLoadVCalls" => result
                .type_checked_load_vcalls
                .extend(virtual_functions(graph, value, line)?),
            "typeTestAssumeConstVCalls" => result
                .type_test_assume_const_vcalls
                .extend(constant_virtual_calls(graph, value, line)?),
            "typeCheckedLoadConstVCalls" => result
                .type_checked_load_const_vcalls
                .extend(constant_virtual_calls(graph, value, line)?),
            _ => return Err(error(line, "unknown function type-ID summary field")),
        }
    }
    Ok(())
}

fn unsigned_list(text: &str, line: usize) -> Result<Vec<u64>, ParseError> {
    list(text, line)?
        .into_iter()
        .map(|text| unsigned(text, line))
        .collect()
}

fn allocation_kind(text: &str, line: usize) -> Result<SummaryAllocationKind, ParseError> {
    match text {
        "none" => Ok(SummaryAllocationKind::None),
        "notcold" => Ok(SummaryAllocationKind::NotCold),
        "cold" => Ok(SummaryAllocationKind::Cold),
        "hot" => Ok(SummaryAllocationKind::Hot),
        _ => Err(error(line, "invalid summary allocation kind")),
    }
}

pub(super) fn allocations(text: &str, line: usize) -> Result<Vec<SummaryAllocation>, ParseError> {
    list(text, line)?
        .into_iter()
        .map(|text| {
            let fields = fields(text, line)?;
            let [("versions", versions), ("memProf", contexts)] = fields.as_slice() else {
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
                    let [("type", kind), ("stackIds", ids)] = fields.as_slice() else {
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
    text: &str,
    line: usize,
) -> Result<Vec<SummaryCallsite>, ParseError> {
    list(text, line)?
        .into_iter()
        .map(|text| {
            let fields = fields(text, line)?;
            let [("callee", callee), ("clones", clones), ("stackIds", ids)] = fields.as_slice()
            else {
                return Err(error(line, "expected callsite callee, clones and stackIds"));
            };
            let callee = if *callee == "null" {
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
