use crate::llvm_ir::{
    FunctionSummary, FunctionTypeIdInfo, IrError, Module, SummaryAllocationKind,
    SummaryConstVirtualCall, SummaryOffsetRange, SummaryTypeId, SummaryVirtualFunction,
};
use std::fmt::Write;

fn numbers<T: std::fmt::Display>(values: &[T]) -> String {
    values
        .iter()
        .map(ToString::to_string)
        .collect::<Vec<_>>()
        .join(", ")
}

fn type_id(module: &Module, value: SummaryTypeId, explicit_guid: bool) -> Result<String, IrError> {
    Ok(match value {
        SummaryTypeId::Reference(id) => format!("^{}", module.summary_entry(id)?.number),
        SummaryTypeId::Guid(guid) if explicit_guid => format!("guid: {guid}"),
        SummaryTypeId::Guid(guid) => guid.to_string(),
    })
}

fn virtual_function(module: &Module, value: SummaryVirtualFunction) -> Result<String, IrError> {
    Ok(format!(
        "vFuncId: ({}, offset: {})",
        type_id(module, value.type_id, true)?,
        value.offset
    ))
}

fn virtual_functions(
    module: &Module,
    values: &[SummaryVirtualFunction],
) -> Result<String, IrError> {
    Ok(values
        .iter()
        .map(|&value| virtual_function(module, value))
        .collect::<Result<Vec<_>, _>>()?
        .join(", "))
}

fn constant_calls(module: &Module, values: &[SummaryConstVirtualCall]) -> Result<String, IrError> {
    values
        .iter()
        .map(|value| {
            let function = virtual_function(module, value.function)?;
            Ok(if value.arguments.is_empty() {
                format!("({function})")
            } else {
                format!("({function}, args: ({}))", numbers(&value.arguments))
            })
        })
        .collect::<Result<Vec<_>, _>>()
        .map(|values| values.join(", "))
}

fn type_info(module: &Module, value: &FunctionTypeIdInfo) -> Result<String, IrError> {
    let mut fields = Vec::new();
    if !value.type_tests.is_empty() {
        let tests = value
            .type_tests
            .iter()
            .map(|&value| type_id(module, value, false))
            .collect::<Result<Vec<_>, _>>()?;
        fields.push(format!("typeTests: ({})", tests.join(", ")));
    }
    for (name, calls) in [
        ("typeTestAssumeVCalls", &value.type_test_assume_vcalls),
        ("typeCheckedLoadVCalls", &value.type_checked_load_vcalls),
    ] {
        if !calls.is_empty() {
            fields.push(format!("{name}: ({})", virtual_functions(module, calls)?));
        }
    }
    for (name, calls) in [
        (
            "typeTestAssumeConstVCalls",
            &value.type_test_assume_const_vcalls,
        ),
        (
            "typeCheckedLoadConstVCalls",
            &value.type_checked_load_const_vcalls,
        ),
    ] {
        if !calls.is_empty() {
            fields.push(format!("{name}: ({})", constant_calls(module, calls)?));
        }
    }
    Ok(format!("({})", fields.join(", ")))
}

fn allocation_kind(value: SummaryAllocationKind) -> &'static str {
    match value {
        SummaryAllocationKind::None => "none",
        SummaryAllocationKind::NotCold => "notcold",
        SummaryAllocationKind::Cold => "cold",
        SummaryAllocationKind::Hot => "hot",
    }
}

pub(super) fn print(
    module: &Module,
    function: &FunctionSummary,
    output: &mut String,
) -> Result<(), IrError> {
    if let Some(info) = &function.type_id_info
        && !info.is_empty()
    {
        write!(output, ", typeIdInfo: {}", type_info(module, info)?).unwrap();
    }
    if !function.allocations.is_empty() {
        output.push_str(", allocs: (");
        for (index, allocation) in function.allocations.iter().enumerate() {
            if index != 0 {
                output.push_str(", ");
            }
            let versions = allocation
                .versions
                .iter()
                .map(|&value| allocation_kind(value))
                .collect::<Vec<_>>()
                .join(", ");
            write!(output, "(versions: ({versions}), memProf: (").unwrap();
            for (index, context) in allocation.contexts.iter().enumerate() {
                if index != 0 {
                    output.push_str(", ");
                }
                write!(
                    output,
                    "(type: {}, stackIds: ({}))",
                    allocation_kind(context.kind),
                    numbers(&context.stack_ids)
                )
                .unwrap();
            }
            output.push_str("))");
        }
        output.push(')');
    }
    if !function.callsites.is_empty() {
        output.push_str(", callsites: (");
        for (index, callsite) in function.callsites.iter().enumerate() {
            if index != 0 {
                output.push_str(", ");
            }
            let callee = match callsite.callee {
                Some(reference) => super::reference(module, reference)?,
                None => "null".into(),
            };
            write!(
                output,
                "(callee: {callee}, clones: ({}), stackIds: ({}))",
                numbers(&callsite.clones),
                numbers(&callsite.stack_ids)
            )
            .unwrap();
        }
        output.push(')');
    }
    if !function.parameters.is_empty() {
        output.push_str(", params: (");
        for (index, parameter) in function.parameters.iter().enumerate() {
            if index != 0 {
                output.push_str(", ");
            }
            write!(
                output,
                "(param: {}, offset: {}",
                parameter.parameter,
                offset_range(parameter.offsets)
            )
            .unwrap();
            if !parameter.calls.is_empty() {
                output.push_str(", calls: (");
                for (index, call) in parameter.calls.iter().enumerate() {
                    if index != 0 {
                        output.push_str(", ");
                    }
                    write!(
                        output,
                        "(callee: {}, param: {}, offset: {})",
                        super::reference(module, call.callee)?,
                        call.parameter,
                        offset_range(call.offsets)
                    )
                    .unwrap();
                }
                output.push(')');
            }
            output.push(')');
        }
        output.push(')');
    }
    Ok(())
}

// Serialize the actual modular endpoints. LLVM's signed hull would discard
// holes in wrapping ranges. These empty/full spellings also survive its pinned
// reader, unlike the signed-min/max full-range spelling emitted by its writer.
fn offset_range(value: SummaryOffsetRange) -> String {
    if value.is_empty() {
        return "[0, -1]".into();
    }
    if value.is_full() {
        return "[-1, -2]".into();
    }
    let (lower, upper) = value.half_open_bounds().unwrap();
    format!("[{lower}, {}]", upper.wrapping_sub(1))
}
