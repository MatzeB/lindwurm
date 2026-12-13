//! ELF stack-size records, LLVM-compatible stack-usage text and frame-size diagnostics (Python
//! `x86/stack_metadata.py`): `-stack-size-section`, `-stack-usage-file=PATH` and the attribute
//! `"warn-stack-size"`.

use crate::bytes::ByteString;
use crate::hash::HashMap;
use crate::mir::{FunctionProperty, MIFunction};

/// Share one link-ordered stack-size section per input text section.
#[derive(Clone, Debug, Default)]
pub struct StackSizeSections {
    anchors: HashMap<ByteString, String>,
}

impl StackSizeSections {
    /// The record of `function`, whose code starts at the label `begin` in `text_section`,
    /// in the section group `group` (`"name",comdat`) if any; none for a dynamic stack.
    pub fn emit(
        &mut self,
        out: &mut ByteString,
        function: &MIFunction,
        text_section: &[u8],
        begin: &str,
        group: Option<&[u8]>,
    ) {
        if function
            .properties
            .contains(&FunctionProperty::DynamicStack)
        {
            return;
        }
        // Using a defined label as the link-order operand also works for text sections with
        // the same name and different unique IDs.
        let anchor = self
            .anchors
            .entry(text_section.into())
            .or_insert_with(|| begin.to_string());
        let flags = if group.is_none() { "o" } else { "oG" };
        out.push_str(&format!(
            "\t.pushsection\t.stack_sizes,\"{flags}\",@progbits,{anchor}"
        ));
        if let Some(group) = group {
            out.push(',');
            out.push_bytes(group);
        }
        out.push_str(&format!(
            "\n\t.quad\t{begin}\n\t.uleb128\t{}\n\t.popsection\n",
            function.frame_size
        ));
    }
}

/// The warning for a statically allocated frame above `limit` bytes, the IR's `warn-stack-size`:
/// LLVM's text, with the subprogram's file and scope line if there is one.
pub fn stack_size_warning(
    function: &MIFunction,
    data: Option<&crate::llvm_ir::Module>,
    limit: Option<u64>,
) -> Option<String> {
    use crate::bytes::ByteStrExt;
    use crate::debuginfo::metadata::{DI, subprogram_of};
    let size = function.frame_size;
    let limit = limit.filter(|&limit| size > limit)?;
    // The subprogram of the function's declaration in the module's data. As in Python, the
    // declaration left of an LLVM function has lost it: only MIR input gives a location.
    let location = data
        .and_then(|data| {
            let value = data.named_global(&function.name)?;
            match data.value(value).ok()?.kind {
                crate::llvm_ir::ValueKind::Function(declaration) => Some((data, declaration)),
                _ => None,
            }
        })
        .and_then(|(data, declaration)| {
            let subprogram = DI::new(data, subprogram_of(data, declaration)?);
            let file = DI::new(data, subprogram.node("file")?).string("filename");
            let line = subprogram.integer("scopeLine");
            Some(format!("{}:{line}:0", file.escaped()))
        })
        .unwrap_or_else(|| "<unknown>:0:0".into());
    let name: &[u8] = &function.name;
    let name = name.strip_prefix(b"\x01").unwrap_or(name);
    Some(format!(
        "warning: {location}: stack frame size ({size}) exceeds limit ({limit}) in function '{}'",
        name.escaped()
    ))
}

/// One `.su` row, excluding the return address from the frame size: the subprogram's file and
/// line, or else the input's path, then the function's name, its frame size and its kind.
pub fn stack_usage_entry(
    function: &MIFunction,
    data: Option<&crate::llvm_ir::Module>,
    input_name: &[u8],
) -> ByteString {
    use crate::debuginfo::metadata::DI;
    let subprogram = function
        .debug
        .as_ref()
        .and_then(|debug| debug.subprogram.id)
        .zip(data);
    let mut row = ByteString::new();
    match subprogram {
        Some((subprogram, data)) => {
            let subprogram = DI::new(data, subprogram);
            if let Some(file) = subprogram.node("file") {
                row.push_bytes(DI::new(data, file).string("filename"));
            }
            row.push_str(&format!(":{}", subprogram.integer("line")));
        }
        None => row.push_bytes(input_name),
    }
    row.push(':');
    row.push_bytes(&function.name);
    let kind = if function
        .properties
        .contains(&FunctionProperty::DynamicStack)
    {
        "dynamic"
    } else {
        "static"
    };
    row.push_str(&format!("\t{}\t{kind}\n", function.frame_size));
    row
}
