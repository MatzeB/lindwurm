use crate::llvm_ir::{
    FunctionSummaryExtension, FunctionSummaryFlags, GlobalSummaryData, GlobalSummaryFlags,
    GlobalValueIdentity, GlobalValueSummary, IrError, Module, SummaryCallHotness,
    SummaryCallProfile, SummaryReference, Visibility,
};
use crate::llvm_print::format_llvm_bytes;
use std::fmt::Write;

fn reference(module: &Module, value: SummaryReference) -> Result<String, IrError> {
    let number = module.summary_entry(value.target)?.number;
    Ok(match value.access.qualifier() {
        Some(qualifier) => format!("{qualifier} ^{number}"),
        None => format!("^{number}"),
    })
}

fn references(module: &Module, values: &[SummaryReference]) -> Result<String, IrError> {
    let values = values
        .iter()
        .map(|&value| reference(module, value))
        .collect::<Result<Vec<_>, _>>()?;
    Ok(format!("({})", values.join(", ")))
}

fn flags(value: GlobalSummaryFlags) -> String {
    let mut fields = vec![format!("linkage: {}", value.linkage.as_str())];
    match value.visibility {
        Visibility::Default => {}
        Visibility::Hidden => fields.push("visibility: hidden".into()),
        Visibility::Protected => fields.push("visibility: protected".into()),
    }
    for (name, set) in [
        ("notEligibleToImport", value.not_eligible_to_import),
        ("live", value.live),
        ("dsoLocal", value.dso_local),
        ("canAutoHide", value.can_auto_hide),
    ] {
        if set {
            fields.push(format!("{name}: 1"));
        }
    }
    format!("({})", fields.join(", "))
}

fn function_flags(value: FunctionSummaryFlags) -> Option<String> {
    let fields: Vec<_> = [
        ("readNone", value.read_none),
        ("readOnly", value.read_only),
        ("noRecurse", value.no_recurse),
        ("returnDoesNotAlias", value.return_does_not_alias),
        ("noInline", value.no_inline),
        ("alwaysInline", value.always_inline),
        ("noUnwind", value.no_unwind),
        ("mayThrow", value.may_throw),
        ("hasUnknownCall", value.has_unknown_call),
        ("mustBeUnreachable", value.must_be_unreachable),
    ]
    .into_iter()
    .filter(|(_, set)| *set)
    .map(|(name, _)| format!("{name}: 1"))
    .collect();
    (!fields.is_empty()).then(|| format!("({})", fields.join(", ")))
}

pub(super) fn print(module: &Module, value: &GlobalValueSummary) -> Result<String, IrError> {
    let mut output = match &value.identity {
        GlobalValueIdentity::Name(name) => format!("(name: {}", format_llvm_bytes(name)),
        GlobalValueIdentity::Guid(guid) => format!("(guid: {guid}"),
    };
    if !value.summaries.is_empty() {
        output.push_str(", summaries: (");
        for (index, summary) in value.summaries.iter().enumerate() {
            if index != 0 {
                output.push_str(", ");
            }
            let kind = match summary.data {
                GlobalSummaryData::Function(_) => "function",
                GlobalSummaryData::Variable(_) => "variable",
                GlobalSummaryData::Alias { .. } => "alias",
            };
            write!(
                output,
                "{kind}: (module: ^{}, flags: {}",
                module.summary_entry(summary.module)?.number,
                flags(summary.flags)
            )
            .unwrap();
            match &summary.data {
                GlobalSummaryData::Function(function) => {
                    write!(output, ", insts: {}", function.instruction_count).unwrap();
                    if let Some(flags) = function_flags(function.flags) {
                        write!(output, ", funcFlags: {flags}").unwrap();
                    }
                    if !function.calls.is_empty() {
                        output.push_str(", calls: (");
                        for (index, call) in function.calls.iter().enumerate() {
                            if index != 0 {
                                output.push_str(", ");
                            }
                            write!(output, "(callee: {}", reference(module, call.callee)?).unwrap();
                            match call.profile {
                                SummaryCallProfile::Hotness(SummaryCallHotness::Unknown) => {}
                                SummaryCallProfile::Hotness(hotness) => {
                                    let name = match hotness {
                                        SummaryCallHotness::Unknown => unreachable!(),
                                        SummaryCallHotness::Cold => "cold",
                                        SummaryCallHotness::None => "none",
                                        SummaryCallHotness::Hot => "hot",
                                        SummaryCallHotness::Critical => "critical",
                                    };
                                    write!(output, ", hotness: {name}").unwrap();
                                }
                                SummaryCallProfile::RelativeBlockFrequency(value) => {
                                    write!(output, ", relbf: {}", value.scaled_value()).unwrap();
                                }
                            }
                            if call.tail {
                                output.push_str(", tail: 1");
                            }
                            output.push(')');
                        }
                        output.push(')');
                    }
                    for extension in &function.extensions {
                        let (name, fields) = match extension {
                            FunctionSummaryExtension::TypeIdInfo(fields) => ("typeIdInfo", fields),
                            FunctionSummaryExtension::Parameters(fields) => ("params", fields),
                            FunctionSummaryExtension::Allocations(fields) => ("allocs", fields),
                            FunctionSummaryExtension::Callsites(fields) => ("callsites", fields),
                        };
                        write!(
                            output,
                            ", {name}: {}",
                            super::print_summary_fields(module, fields)?
                        )
                        .unwrap();
                    }
                    if !function.references.is_empty() {
                        write!(
                            output,
                            ", refs: {}",
                            references(module, &function.references)?
                        )
                        .unwrap();
                    }
                }
                GlobalSummaryData::Variable(variable) => {
                    write!(
                        output,
                        ", varFlags: (readonly: {}",
                        u8::from(variable.flags.read_only)
                    )
                    .unwrap();
                    for (name, set) in [
                        ("writeonly", variable.flags.write_only),
                        ("constant", variable.flags.constant),
                        ("vcall_visibility", variable.flags.vcall_visibility),
                    ] {
                        if set {
                            write!(output, ", {name}: 1").unwrap();
                        }
                    }
                    output.push(')');
                    if !variable.vtable_functions.is_empty() {
                        output.push_str(", vTableFuncs: (");
                        for (index, function) in variable.vtable_functions.iter().enumerate() {
                            if index != 0 {
                                output.push_str(", ");
                            }
                            write!(
                                output,
                                "(virtFunc: {}, offset: {})",
                                reference(module, function.function)?,
                                function.offset
                            )
                            .unwrap();
                        }
                        output.push(')');
                    }
                    if !variable.references.is_empty() {
                        write!(
                            output,
                            ", refs: {}",
                            references(module, &variable.references)?
                        )
                        .unwrap();
                    }
                }
                GlobalSummaryData::Alias { aliasee } => {
                    write!(output, ", aliasee: {}", reference(module, *aliasee)?).unwrap();
                }
            }
            output.push(')');
        }
        output.push(')');
    }
    output.push(')');
    Ok(output)
}
