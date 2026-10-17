//! Canonical target layout specifications generated from validated properties.
use crate::llvm_ir::{Alignment, DataLayout, FunctionPointerAlignmentKind};

fn aligned(prefix: &str, alignment: Alignment) -> String {
    if alignment.preferred == alignment.abi {
        format!("{prefix}:{}", alignment.abi * 8)
    } else {
        format!("{prefix}:{}:{}", alignment.abi * 8, alignment.preferred * 8)
    }
}

/// Print target properties in deterministic order, omitting LLVM defaults.
/// Source order, redundant directives and ignored legacy suffixes are discarded.
/// Type-context snapshots do not participate in a target specification.
pub fn format_data_layout(layout: &DataLayout) -> String {
    let defaults = DataLayout::default();
    let mut parts = Vec::new();
    if !layout.little_endian() {
        parts.push("E".into());
    }
    if let Some(mode) = layout.mangling_mode() {
        parts.push(format!("m:{}", mode.as_str()));
    }
    for (space, pointer) in layout.pointer_layouts() {
        if defaults
            .pointer_layouts()
            .any(|entry| entry == (space, pointer))
        {
            continue;
        }
        let mut text = format!(
            "p{}:{}:{}",
            if space == 0 {
                String::new()
            } else {
                space.to_string()
            },
            pointer.bits,
            pointer.alignment.abi * 8
        );
        if pointer.alignment.preferred != pointer.alignment.abi
            || pointer.index_bits != pointer.bits
        {
            text.push_str(&format!(":{}", pointer.alignment.preferred * 8));
        }
        if pointer.index_bits != pointer.bits {
            text.push_str(&format!(":{}", pointer.index_bits));
        }
        parts.push(text);
    }
    for (prefix, entries, default_entries) in [
        (
            'i',
            layout.integer_alignments().collect::<Vec<_>>(),
            defaults.integer_alignments().collect::<Vec<_>>(),
        ),
        (
            'f',
            layout.float_alignments().collect(),
            defaults.float_alignments().collect(),
        ),
        (
            'v',
            layout.vector_alignments().collect(),
            defaults.vector_alignments().collect(),
        ),
    ] {
        for (bits, alignment) in entries {
            if !default_entries.contains(&(bits, alignment)) {
                parts.push(aligned(&format!("{prefix}{bits}"), alignment));
            }
        }
    }
    if layout.aggregate_alignment() != defaults.aggregate_alignment() {
        parts.push(aligned("a", layout.aggregate_alignment()));
    }
    if !layout.native_integer_widths().is_empty() {
        parts.push(format!(
            "n{}",
            layout
                .native_integer_widths()
                .iter()
                .map(u32::to_string)
                .collect::<Vec<_>>()
                .join(":")
        ));
    }
    if let Some(alignment) = layout.stack_alignment() {
        parts.push(format!("S{}", alignment * 8));
    }
    let fp = layout.function_pointer_alignment();
    if fp != defaults.function_pointer_alignment() {
        parts.push(format!(
            "F{}{}",
            if fp.kind == FunctionPointerAlignmentKind::Independent {
                'i'
            } else {
                'n'
            },
            fp.alignment.unwrap_or(0) * 8
        ));
    }
    for (kind, space) in [
        ('P', layout.program_address_space()),
        ('G', layout.globals_address_space()),
        ('A', layout.alloca_address_space()),
    ] {
        if space != 0 {
            parts.push(format!("{kind}{space}"));
        }
    }
    if !layout.non_integral_address_spaces().is_empty() {
        parts.push(format!(
            "ni:{}",
            layout
                .non_integral_address_spaces()
                .iter()
                .map(u32::to_string)
                .collect::<Vec<_>>()
                .join(":")
        ));
    }
    if layout.vectors_element_aligned() {
        parts.push("ve".into());
    }
    parts.join("-")
}
