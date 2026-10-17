//! Source grammar for common global-value properties and native summary edges.
use super::{parse_summary_value, tuple, unsigned};
use crate::llvm_ir::{
    FunctionSummary, FunctionSummaryExtension, FunctionSummaryFlags, GlobalSummary,
    GlobalSummaryData, GlobalSummaryFlags, GlobalValueIdentity, GlobalValueSummary, Module,
    SummaryAccess, SummaryCall, SummaryCallFrequency, SummaryCallHotness, SummaryCallProfile,
    SummaryReference, SummaryVTableFunction, SummaryValue, VariableSummary, Visibility,
};
use crate::llvm_parse::{ParseError, decode_llvm_bytes, error};

fn fields(text: &str, line: usize) -> Result<Vec<(&str, &str)>, ParseError> {
    super::split_top_level(tuple(text, line)?, ',')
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
    Ok(super::split_top_level(contents, ',')
        .into_iter()
        .map(str::trim)
        .collect())
}

fn flag(text: &str, line: usize) -> Result<bool, ParseError> {
    Ok(unsigned(text, line)? != 0)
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

fn references(
    graph: &mut Module,
    text: &str,
    line: usize,
) -> Result<Vec<SummaryReference>, ParseError> {
    list(text, line)?
        .into_iter()
        .map(|text| reference(graph, text, line))
        .collect()
}

fn global_flags(text: &str, line: usize) -> Result<GlobalSummaryFlags, ParseError> {
    let mut result = GlobalSummaryFlags::default();
    for (name, value) in fields(text, line)? {
        match name {
            "linkage" => {
                result.linkage = value
                    .parse()
                    .map_err(|_| error(line, "invalid summary linkage"))?
            }
            "visibility" => {
                result.visibility = match value {
                    "default" => Visibility::Default,
                    "hidden" => Visibility::Hidden,
                    "protected" => Visibility::Protected,
                    _ => return Err(error(line, "invalid summary visibility")),
                }
            }
            "notEligibleToImport" => result.not_eligible_to_import = flag(value, line)?,
            "live" => result.live = flag(value, line)?,
            "dsoLocal" => result.dso_local = flag(value, line)?,
            "canAutoHide" => result.can_auto_hide = flag(value, line)?,
            _ => return Err(error(line, "unknown global summary flag")),
        }
    }
    Ok(result)
}

fn function_flags(
    result: &mut FunctionSummaryFlags,
    text: &str,
    line: usize,
) -> Result<(), ParseError> {
    for (name, value) in fields(text, line)? {
        let target = match name {
            "readNone" => &mut result.read_none,
            "readOnly" => &mut result.read_only,
            "noRecurse" => &mut result.no_recurse,
            "returnDoesNotAlias" => &mut result.return_does_not_alias,
            "noInline" => &mut result.no_inline,
            "alwaysInline" => &mut result.always_inline,
            "noUnwind" => &mut result.no_unwind,
            "mayThrow" => &mut result.may_throw,
            "hasUnknownCall" => &mut result.has_unknown_call,
            "mustBeUnreachable" => &mut result.must_be_unreachable,
            _ => return Err(error(line, "unknown function summary flag")),
        };
        *target = flag(value, line)?;
    }
    Ok(())
}

fn calls(graph: &mut Module, text: &str, line: usize) -> Result<Vec<SummaryCall>, ParseError> {
    list(text, line)?
        .into_iter()
        .map(|text| {
            let fields = fields(text, line)?;
            let [("callee", callee), rest @ ..] = fields.as_slice() else {
                return Err(error(line, "expected call summary callee"));
            };
            let callee = reference(graph, callee, line)?;
            let mut hotness = SummaryCallHotness::Unknown;
            let mut frequency = None;
            let mut tail = false;
            for &(name, value) in rest {
                match name {
                    "hotness" => {
                        hotness = match value {
                            "unknown" => SummaryCallHotness::Unknown,
                            "cold" => SummaryCallHotness::Cold,
                            "none" => SummaryCallHotness::None,
                            "hot" => SummaryCallHotness::Hot,
                            "critical" => SummaryCallHotness::Critical,
                            _ => return Err(error(line, "invalid summary call hotness")),
                        }
                    }
                    "relbf" => frequency = Some(u32_value(value, line)?),
                    "tail" => tail = flag(value, line)?,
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
    fields: &[(&str, &str)],
    line: usize,
) -> Result<FunctionSummary, ParseError> {
    let [("insts", count), rest @ ..] = fields else {
        return Err(error(line, "expected function summary instruction count"));
    };
    let mut result = FunctionSummary {
        instruction_count: u32_value(count, line)?,
        ..FunctionSummary::default()
    };
    for &(name, value) in rest {
        match name {
            "funcFlags" => function_flags(&mut result.flags, value, line)?,
            "calls" => result.calls.extend(calls(graph, value, line)?),
            "refs" => result.references.extend(references(graph, value, line)?),
            "typeIdInfo" | "params" | "allocs" | "callsites" => {
                let SummaryValue::Tuple(fields) = parse_summary_value(graph, value, line)? else {
                    return Err(error(line, "expected nested function summary tuple"));
                };
                result.extensions.push(match name {
                    "typeIdInfo" => FunctionSummaryExtension::TypeIdInfo(fields),
                    "params" => FunctionSummaryExtension::Parameters(fields),
                    "allocs" => FunctionSummaryExtension::Allocations(fields),
                    "callsites" => FunctionSummaryExtension::Callsites(fields),
                    _ => unreachable!(),
                });
            }
            _ => return Err(error(line, "unknown function summary field")),
        }
    }
    Ok(result)
}

fn variable(
    graph: &mut Module,
    fields: &[(&str, &str)],
    line: usize,
) -> Result<VariableSummary, ParseError> {
    let [("varFlags", flags), rest @ ..] = fields else {
        return Err(error(line, "expected variable summary flags"));
    };
    let mut result = VariableSummary::default();
    for (name, value) in self::fields(flags, line)? {
        let target = match name {
            "readonly" => &mut result.flags.read_only,
            "writeonly" => &mut result.flags.write_only,
            "constant" => &mut result.flags.constant,
            "vcall_visibility" => &mut result.flags.vcall_visibility,
            _ => return Err(error(line, "unknown variable summary flag")),
        };
        *target = flag(value, line)?;
    }
    for &(name, value) in rest {
        match name {
            "refs" => result.references.extend(references(graph, value, line)?),
            "vTableFuncs" => {
                for text in list(value, line)? {
                    let fields = self::fields(text, line)?;
                    let [("virtFunc", function), ("offset", offset)] = fields.as_slice() else {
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
    text: &str,
    line: usize,
) -> Result<GlobalValueSummary, ParseError> {
    let fields = fields(text, line)?;
    let [identity, rest @ ..] = fields.as_slice() else {
        return Err(error(line, "expected summary name or guid"));
    };
    let identity = match *identity {
        ("name", value) => GlobalValueIdentity::Name(
            decode_llvm_bytes(value).ok_or_else(|| error(line, "invalid summary name"))?,
        ),
        ("guid", value) => GlobalValueIdentity::Guid(unsigned(value, line)?),
        _ => return Err(error(line, "expected summary name or guid")),
    };
    let mut result = GlobalValueSummary {
        identity,
        summaries: Vec::new(),
    };
    if rest.is_empty() {
        return Ok(result);
    }
    let [("summaries", summaries)] = rest else {
        return Err(error(line, "expected global-value summaries"));
    };
    for summary in self::fields(summaries, line)? {
        let fields = self::fields(summary.1, line)?;
        let [("module", module), ("flags", flags), rest @ ..] = fields.as_slice() else {
            return Err(error(line, "expected summary module and global flags"));
        };
        let module = bare_reference(graph, module, line)?;
        let flags = global_flags(flags, line)?;
        let data = match summary.0 {
            "function" => GlobalSummaryData::Function(function(graph, rest, line)?),
            "variable" => GlobalSummaryData::Variable(variable(graph, rest, line)?),
            "alias" => {
                let [("aliasee", aliasee)] = rest else {
                    return Err(error(line, "expected alias summary aliasee"));
                };
                GlobalSummaryData::Alias {
                    aliasee: reference(graph, aliasee, line)?,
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
