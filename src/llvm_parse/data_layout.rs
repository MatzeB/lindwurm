//! LLVM target data-layout specification grammar.
use crate::llvm_ir::{
    Alignment, DataLayout, FunctionPointerAlignment, FunctionPointerAlignmentKind, LayoutError,
    ManglingMode, PointerLayout,
};

fn invalid(message: impl Into<String>) -> LayoutError {
    LayoutError(message.into())
}

/// Decode a target layout. Empty input denotes LLVM's default target properties.
/// Module directive presence is tracked separately from those properties.
pub fn parse_data_layout(specification: &str) -> Result<DataLayout, LayoutError> {
    let mut layout = DataLayout::default();
    if !specification.is_empty() {
        for component in specification.split('-') {
            parse_component(&mut layout, component)
                .map_err(|error| invalid(format!("invalid data layout {component:?}: {error}")))?;
        }
    }
    Ok(layout)
}

fn parse_component(layout: &mut DataLayout, component: &str) -> Result<(), LayoutError> {
    if component.is_empty() {
        return Err(invalid("empty specification"));
    }
    if component == "e" || component == "E" {
        layout.set_little_endian(component == "e");
        return Ok(());
    }
    if component == "ve" {
        layout.set_vectors_element_aligned(true);
        return Ok(());
    }
    let kind = component.as_bytes()[0];
    let rest = component
        .get(1..)
        .ok_or_else(|| invalid("unknown specification"))?;
    match kind {
        b'i' | b'f' | b'v' => {
            let parts: Vec<_> = rest.split(':').collect();
            let width = number(parts[0], false)?;
            let alignment = type_alignments(&parts[1..], false)?;
            match kind {
                b'i' => layout.set_integer_alignment(width, alignment)?,
                b'f' => layout.set_float_alignment(width, alignment)?,
                _ => layout.set_vector_alignment(width, alignment)?,
            }
        }
        b'a' => {
            let parts: Vec<_> = rest.split(':').collect();
            if !parts[0].is_empty() && number(parts[0], true)? != 0 {
                return Err(invalid("aggregate size must be zero"));
            }
            layout.set_aggregate_alignment(type_alignments(&parts[1..], true)?)?;
        }
        b'p' => {
            let parts: Vec<_> = rest.split(':').collect();
            if parts.len() < 3 {
                return Err(invalid("expected p[AS]:size:abi[:preferred[:index]]"));
            }
            let parts = consumed_layout_fields(&parts, 5)?;
            let address_space = if parts[0].is_empty() {
                0
            } else {
                u32::try_from(number(parts[0], true)?)
                    .map_err(|_| invalid("address space out of range"))?
            };
            let bits = number(parts[1], false)?;
            let alignment = alignments(&parts[2..parts.len().min(4)], false, false)?;
            let index_bits = if parts.len() == 5 {
                number(parts[4], false)?
            } else {
                bits
            };
            if index_bits > bits {
                return Err(invalid("pointer index width exceeds size"));
            }
            layout.set_pointer_layout(
                address_space,
                PointerLayout {
                    bits,
                    alignment,
                    index_bits,
                },
            )?;
        }
        b'S' => layout.set_stack_alignment(optional_alignment(rest)?)?,
        b'P' | b'G' | b'A' => {
            let address_space = u32::try_from(number(rest, true)?)
                .map_err(|_| invalid("address space out of range"))?;
            match kind {
                b'P' => layout.set_program_address_space(address_space)?,
                b'G' => layout.set_globals_address_space(address_space)?,
                _ => layout.set_alloca_address_space(address_space)?,
            }
        }
        b'n' if component.starts_with("ni:") => {
            let mut spaces = layout.non_integral_address_spaces().to_vec();
            for part in component[3..].split(':') {
                spaces.push(nonzero_unsigned(part)?);
            }
            layout.set_non_integral_address_spaces(&spaces)?;
        }
        b'n' => {
            let mut widths = layout.native_integer_widths().to_vec();
            for part in rest.split(':') {
                widths.push(nonzero_unsigned(part)?);
            }
            layout.set_native_integer_widths(&widths)?;
        }
        b'F' if rest.starts_with('i') || rest.starts_with('n') => {
            layout.set_function_pointer_alignment(FunctionPointerAlignment {
                alignment: optional_alignment(&rest[1..])?,
                kind: if rest.starts_with('i') {
                    FunctionPointerAlignmentKind::Independent
                } else {
                    FunctionPointerAlignmentKind::MultipleOfFunctionAlignment
                },
            })?;
        }
        b'm' => {
            layout.set_mangling_mode(Some(match rest {
                ":e" => ManglingMode::Elf,
                ":o" => ManglingMode::MachO,
                ":w" => ManglingMode::WindowsCoff,
                ":x" => ManglingMode::WindowsCoffX86,
                ":l" => ManglingMode::Goff,
                ":m" => ManglingMode::Mips,
                ":a" => ManglingMode::XCoff,
                _ => return Err(invalid("unknown mangling mode")),
            }));
        }
        b's' => {}
        _ => return Err(invalid("unknown specification")),
    }
    Ok(())
}

// Native widths and non-integral space entries use LLVM's unsigned range,
// independently of the narrower bounds on actual pointer address spaces.
fn nonzero_unsigned(text: &str) -> Result<u32, LayoutError> {
    if text.is_empty() || !text.bytes().all(|b| b.is_ascii_digit()) {
        return Err(invalid(format!("expected unsigned integer, got {text:?}")));
    }
    text.parse::<u32>()
        .ok()
        .filter(|&value| value != 0)
        .ok_or_else(|| invalid("nonzero unsigned integer out of range"))
}

// Stack/function-pointer alignment directives use LLVM's uint64 bit counts.
// Zero represents an absent alignment rather than a one-byte alignment.
fn optional_alignment(text: &str) -> Result<Option<u64>, LayoutError> {
    if text.is_empty() || !text.bytes().all(|b| b.is_ascii_digit()) {
        return Err(invalid(format!("expected unsigned integer, got {text:?}")));
    }
    let bits: u64 = text
        .parse()
        .map_err(|_| invalid("alignment out of range"))?;
    if bits == 0 {
        return Ok(None);
    }
    if bits < 8 || !bits.is_power_of_two() {
        return Err(invalid("alignment must be a power of two in bytes"));
    }
    Ok(Some(bits / 8))
}

fn number(text: &str, allow_zero: bool) -> Result<u64, LayoutError> {
    if text.is_empty() || !text.bytes().all(|b| b.is_ascii_digit()) {
        return Err(invalid(format!("expected unsigned integer, got {text:?}")));
    }
    let value: u64 = text.parse().map_err(|_| invalid("number out of range"))?;
    if value >= 1 << 24 || (!allow_zero && value == 0) {
        return Err(invalid("number out of range"));
    }
    Ok(value)
}
fn alignment(text: &str, allow_zero: bool) -> Result<u64, LayoutError> {
    let bits = number(text, allow_zero)?;
    if bits == 0 {
        return Ok(1);
    }
    if bits < 8 || !bits.is_power_of_two() {
        return Err(invalid("alignment must be a power of two in bytes"));
    }
    Ok(bits / 8)
}
// LLVM's legacy layout reader consumes known fields and leaves any remaining
// colon-separated suffix uninterpreted. Its final consumed split still rejects
// a trailing separator with no suffix at all.
fn consumed_layout_fields<'a>(
    parts: &'a [&'a str],
    maximum: usize,
) -> Result<&'a [&'a str], LayoutError> {
    if parts.len() == maximum + 1 && parts[maximum].is_empty() {
        return Err(invalid("trailing separator after layout field"));
    }
    Ok(&parts[..parts.len().min(maximum)])
}
fn type_alignments(parts: &[&str], aggregate: bool) -> Result<Alignment, LayoutError> {
    alignments(consumed_layout_fields(parts, 2)?, aggregate, true)
}
fn alignments(
    parts: &[&str],
    aggregate: bool,
    zero_preferred: bool,
) -> Result<Alignment, LayoutError> {
    if !(1..=2).contains(&parts.len()) {
        return Err(invalid(
            "expected ABI alignment and optional preferred alignment",
        ));
    }
    let abi = alignment(parts[0], aggregate)?;
    let preferred = if parts.len() == 2 {
        alignment(parts[1], zero_preferred)?
    } else {
        abi
    };
    if preferred < abi {
        return Err(invalid("preferred alignment is less than ABI alignment"));
    }
    Ok(Alignment::new(abi, preferred))
}
