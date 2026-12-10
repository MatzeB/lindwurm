//! Source grammar for common global-value properties and native summary edges.
mod nested;
use super::{bare_reference, fields, list, reference, u32_value, unsigned};
use crate::bytes::ByteStrExt;
use crate::llvm_ir::{
    FunctionSummary, FunctionSummaryFlags, GlobalSummary, GlobalSummaryData, GlobalSummaryFlags,
    GlobalValueIdentity, GlobalValueSummary, Module, SummaryCall, SummaryCallFrequency,
    SummaryCallHotness, SummaryCallProfile, SummaryReference, SummaryVTableFunction,
    VariableSummary, Visibility,
};
use crate::llvm_parse::{ParseError, decode_llvm_bytes, error};

fn flag(text: &[u8], line: usize) -> Result<bool, ParseError> {
    Ok(unsigned(text, line)? != 0)
}

fn references(
    graph: &mut Module,
    text: &[u8],
    line: usize,
) -> Result<Vec<SummaryReference>, ParseError> {
    list(text, line)?
        .into_iter()
        .map(|text| reference(graph, text, line))
        .collect()
}

fn global_flags(text: &[u8], line: usize) -> Result<GlobalSummaryFlags, ParseError> {
    let mut result = GlobalSummaryFlags::default();
    for (name, value) in fields(text, line)? {
        match name {
            b"linkage" => {
                result.linkage = value
                    .parse_ascii()
                    .map_err(|_| error(line, "invalid summary linkage"))?
            }
            b"visibility" => {
                result.visibility = match value {
                    b"default" => Visibility::Default,
                    b"hidden" => Visibility::Hidden,
                    b"protected" => Visibility::Protected,
                    _ => return Err(error(line, "invalid summary visibility")),
                }
            }
            b"notEligibleToImport" => result.not_eligible_to_import = flag(value, line)?,
            b"live" => result.live = flag(value, line)?,
            b"dsoLocal" => result.dso_local = flag(value, line)?,
            b"canAutoHide" => result.can_auto_hide = flag(value, line)?,
            _ => return Err(error(line, "unknown global summary flag")),
        }
    }
    Ok(result)
}

fn function_flags(
    result: &mut FunctionSummaryFlags,
    text: &[u8],
    line: usize,
) -> Result<(), ParseError> {
    for (name, value) in fields(text, line)? {
        let target = match name {
            b"readNone" => &mut result.read_none,
            b"readOnly" => &mut result.read_only,
            b"noRecurse" => &mut result.no_recurse,
            b"returnDoesNotAlias" => &mut result.return_does_not_alias,
            b"noInline" => &mut result.no_inline,
            b"alwaysInline" => &mut result.always_inline,
            b"noUnwind" => &mut result.no_unwind,
            b"mayThrow" => &mut result.may_throw,
            b"hasUnknownCall" => &mut result.has_unknown_call,
            b"mustBeUnreachable" => &mut result.must_be_unreachable,
            _ => return Err(error(line, "unknown function summary flag")),
        };
        *target = flag(value, line)?;
    }
    Ok(())
}

fn calls(graph: &mut Module, text: &[u8], line: usize) -> Result<Vec<SummaryCall>, ParseError> {
    list(text, line)?
        .into_iter()
        .map(|text| {
            let fields = fields(text, line)?;
            let [(b"callee", callee), rest @ ..] = fields.as_slice() else {
                return Err(error(line, "expected call summary callee"));
            };
            let callee = reference(graph, callee, line)?;
            let mut hotness = SummaryCallHotness::Unknown;
            let mut frequency = None;
            let mut tail = false;
            for &(name, value) in rest {
                match name {
                    b"hotness" => {
                        hotness = match value {
                            b"unknown" => SummaryCallHotness::Unknown,
                            b"cold" => SummaryCallHotness::Cold,
                            b"none" => SummaryCallHotness::None,
                            b"hot" => SummaryCallHotness::Hot,
                            b"critical" => SummaryCallHotness::Critical,
                            _ => return Err(error(line, "invalid summary call hotness")),
                        }
                    }
                    b"relbf" => frequency = Some(u32_value(value, line)?),
                    b"tail" => tail = flag(value, line)?,
                    _ => return Err(error(line, "unknown summary call property")),
                }
            }
            if hotness != SummaryCallHotness::Unknown && frequency.is_some_and(|value| value != 0) {
                return Err(error(
                    line,
                    "expected only one of known hotness or nonzero relbf",
                ));
            }
            let profile = match (hotness, frequency) {
                (SummaryCallHotness::Unknown, Some(value)) => {
                    // CalleeInfo stores the parsed u32 in a 28-bit field.
                    SummaryCallProfile::RelativeBlockFrequency(
                        SummaryCallFrequency::new(value & SummaryCallFrequency::MAX).unwrap(),
                    )
                }
                _ => SummaryCallProfile::Hotness(hotness),
            };
            Ok(SummaryCall {
                callee,
                profile,
                tail,
            })
        })
        .collect()
}

fn function(
    graph: &mut Module,
    fields: &[(&[u8], &[u8])],
    line: usize,
) -> Result<FunctionSummary, ParseError> {
    let [(b"insts", count), rest @ ..] = fields else {
        return Err(error(line, "expected function summary instruction count"));
    };
    let mut result = FunctionSummary {
        instruction_count: u32_value(count, line)?,
        ..FunctionSummary::default()
    };
    for &(name, value) in rest {
        match name {
            b"funcFlags" => function_flags(&mut result.flags, value, line)?,
            b"calls" => result.calls.extend(calls(graph, value, line)?),
            b"refs" => result.references.extend(references(graph, value, line)?),
            b"typeIdInfo" => nested::type_id_info(
                result.type_id_info.get_or_insert_with(Default::default),
                graph,
                value,
                line,
            )?,
            b"allocs" => result.allocations.extend(nested::allocations(value, line)?),
            b"callsites" => result
                .callsites
                .extend(nested::callsites(graph, value, line)?),
            b"params" => result
                .parameters
                .extend(nested::parameters(graph, value, line)?),
            _ => return Err(error(line, "unknown function summary field")),
        }
    }
    Ok(result)
}

fn variable(
    graph: &mut Module,
    fields: &[(&[u8], &[u8])],
    line: usize,
) -> Result<VariableSummary, ParseError> {
    let [(b"varFlags", flags), rest @ ..] = fields else {
        return Err(error(line, "expected variable summary flags"));
    };
    let mut result = VariableSummary::default();
    for (name, value) in self::fields(flags, line)? {
        let target = match name {
            b"readonly" => &mut result.flags.read_only,
            b"writeonly" => &mut result.flags.write_only,
            b"constant" => &mut result.flags.constant,
            b"vcall_visibility" => &mut result.flags.vcall_visibility,
            _ => return Err(error(line, "unknown variable summary flag")),
        };
        *target = flag(value, line)?;
    }
    for &(name, value) in rest {
        match name {
            b"refs" => result.references.extend(references(graph, value, line)?),
            b"vTableFuncs" => {
                for text in list(value, line)? {
                    let fields = self::fields(text, line)?;
                    let [(b"virtFunc", function), (b"offset", offset)] = fields.as_slice() else {
                        return Err(error(line, "expected vtable function and offset"));
                    };
                    result.vtable_functions.push(SummaryVTableFunction {
                        function: reference(graph, function, line)?,
                        offset: unsigned(offset, line)?,
                    });
                }
            }
            _ => return Err(error(line, "unknown variable summary field")),
        }
    }
    Ok(result)
}

pub(super) fn parse(
    graph: &mut Module,
    text: &[u8],
    line: usize,
) -> Result<GlobalValueSummary, ParseError> {
    let fields = fields(text, line)?;
    let [identity, rest @ ..] = fields.as_slice() else {
        return Err(error(line, "expected summary name or guid"));
    };
    let identity = match *identity {
        (b"name", value) => GlobalValueIdentity::Name(
            decode_llvm_bytes(value).ok_or_else(|| error(line, "invalid summary name"))?,
        ),
        (b"guid", value) => GlobalValueIdentity::Guid(unsigned(value, line)?),
        _ => return Err(error(line, "expected summary name or guid")),
    };
    let mut result = GlobalValueSummary {
        identity,
        summaries: Vec::new(),
    };
    if rest.is_empty() {
        return Ok(result);
    }
    let [(b"summaries", summaries)] = rest else {
        return Err(error(line, "expected global-value summaries"));
    };
    for summary in self::fields(summaries, line)? {
        let fields = self::fields(summary.1, line)?;
        let [(b"module", module), (b"flags", flags), rest @ ..] = fields.as_slice() else {
            return Err(error(line, "expected summary module and global flags"));
        };
        let module = bare_reference(graph, module, line)?;
        let flags = global_flags(flags, line)?;
        let data = match summary.0 {
            b"function" => GlobalSummaryData::Function(function(graph, rest, line)?),
            b"variable" => GlobalSummaryData::Variable(variable(graph, rest, line)?),
            b"alias" => {
                let [(b"aliasee", aliasee)] = rest else {
                    return Err(error(line, "expected alias summary aliasee"));
                };
                GlobalSummaryData::Alias {
                    aliasee: if *aliasee == b"null" {
                        None
                    } else {
                        Some(reference(graph, aliasee, line)?)
                    },
                }
            }
            _ => return Err(error(line, "unknown global summary kind")),
        };
        result.summaries.push(GlobalSummary {
            module,
            flags,
            data,
        });
    }
    Ok(result)
}
