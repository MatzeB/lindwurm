use crate::llvm_ir::{
    ArgumentResolution, ArgumentResolutionKind, CompatibleVTableSummary, DevirtualizationKind,
    DevirtualizationResolution, IrError, Module, TypeIdSummary, TypeTestKind, TypeTestResolution,
};
use crate::llvm_print::format_llvm_bytes;
use std::fmt::Write;

fn type_test(value: TypeTestResolution) -> String {
    let kind = match value.kind {
        TypeTestKind::Unknown => "unknown",
        TypeTestKind::Unsatisfiable => "unsat",
        TypeTestKind::ByteArray => "byteArray",
        TypeTestKind::Inline => "inline",
        TypeTestKind::Single => "single",
        TypeTestKind::AllOnes => "allOnes",
    };
    let mut output = format!(
        "typeTestRes: (kind: {kind}, sizeM1BitWidth: {}",
        value.size_minus_one_bit_width
    );
    for (name, number) in [
        ("alignLog2", value.alignment_log2),
        ("sizeM1", value.size_minus_one),
        ("bitMask", u64::from(value.bit_mask)),
        ("inlineBits", value.inline_bits),
    ] {
        if number != 0 {
            write!(output, ", {name}: {number}").unwrap();
        }
    }
    output.push(')');
    output
}

fn argument(value: ArgumentResolution) -> String {
    let kind = match value.kind {
        ArgumentResolutionKind::Indirect => "indir",
        ArgumentResolutionKind::UniformReturnValue => "uniformRetVal",
        ArgumentResolutionKind::UniqueReturnValue => "uniqueRetVal",
        ArgumentResolutionKind::VirtualConstantPropagation => "virtualConstProp",
    };
    let mut output = format!("byArg: (kind: {kind}");
    if value.info != 0
        || matches!(
            value.kind,
            ArgumentResolutionKind::UniformReturnValue | ArgumentResolutionKind::UniqueReturnValue
        )
    {
        write!(output, ", info: {}", value.info).unwrap();
    }
    if value.byte != 0 {
        write!(output, ", byte: {}", value.byte).unwrap();
    }
    if value.bit != 0 {
        write!(output, ", bit: {}", value.bit).unwrap();
    }
    output.push(')');
    output
}

fn devirtualization(value: &DevirtualizationResolution) -> String {
    let kind = match value.kind {
        DevirtualizationKind::Indirect => "indir",
        DevirtualizationKind::SingleImplementation => "singleImpl",
        DevirtualizationKind::BranchFunnel => "branchFunnel",
    };
    let mut output = format!("wpdRes: (kind: {kind}");
    // Retain all native fields, including non-default data on a kind which may
    // currently ignore it. Future kind edits must not silently lose that data.
    if value.kind == DevirtualizationKind::SingleImplementation
        || !value.single_implementation.is_empty()
    {
        write!(
            output,
            ", singleImplName: {}",
            format_llvm_bytes(&value.single_implementation)
        )
        .unwrap();
    }
    if !value.by_arguments.is_empty() {
        output.push_str(", resByArg: (");
        for (index, (arguments, resolution)) in value.by_arguments.iter().enumerate() {
            if index != 0 {
                output.push_str(", ");
            }
            let arguments = arguments
                .iter()
                .map(ToString::to_string)
                .collect::<Vec<_>>()
                .join(", ");
            write!(output, "args: ({arguments}), {}", argument(*resolution)).unwrap();
        }
        output.push(')');
    }
    output.push(')');
    output
}

pub(super) fn print_type_id(value: &TypeIdSummary) -> String {
    let mut output = format!(
        "(name: {}, summary: ({}",
        format_llvm_bytes(&value.name),
        type_test(value.type_test)
    );
    if !value.devirtualizations.is_empty() {
        output.push_str(", wpdResolutions: (");
        for (index, (offset, resolution)) in value.devirtualizations.iter().enumerate() {
            if index != 0 {
                output.push_str(", ");
            }
            write!(
                output,
                "(offset: {offset}, {})",
                devirtualization(resolution)
            )
            .unwrap();
        }
        output.push(')');
    }
    output.push_str("))");
    output
}

pub(super) fn print_compatible(
    module: &Module,
    value: &CompatibleVTableSummary,
) -> Result<String, IrError> {
    let mut output = format!("(name: {}, summary: (", format_llvm_bytes(&value.name));
    for (index, entry) in value.vtables.iter().enumerate() {
        if index != 0 {
            output.push_str(", ");
        }
        let number = module.summary_entry(entry.vtable.target)?.number;
        let qualifier = entry
            .vtable
            .access
            .qualifier()
            .map(|value| format!("{value} "))
            .unwrap_or_default();
        write!(
            output,
            "(offset: {}, {qualifier}^{number})",
            entry.address_point_offset
        )
        .unwrap();
    }
    output.push_str("))");
    Ok(output)
}
