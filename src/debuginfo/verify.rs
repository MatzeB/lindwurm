//! Structural checks of the DWARF the reader read (Python `debuginfo/verify.py`):
//!
//! - each unit's length matches its DIEs, children lists are terminated (the reader notes
//!   what it finds);
//! - the forms are valid for the unit's version;
//! - every reference lands on a DIE of its unit, `DW_AT_type` on a type and
//!   `DW_AT_specification` on a declaration;
//! - strings start inside `.debug_str` at the start of a string;
//! - `DW_AT_decl_file` indexes the unit's line table;
//! - each subprogram's range lies in its section and in its unit's range, and no two
//!   subprograms overlap;
//! - split DWARF: each full unit of `.debug_info.dwo` has a skeleton with its DWO ID, and no
//!   `.dwo` section has relocations.
use super::dump::{
    Address, UnitContext, dump_units, format_value, is_reference_form, unit_context,
};
use super::dwarf::{AT, FORM, TAG};
use super::reader::{
    AttributeValue, Cursor, Die, ElfObject, Target, Unit, read_object, read_units,
};
use crate::bformat;
use crate::bytes::ByteString;

const VERSION_5_FORMS: [&str; 18] = [
    "strx",
    "addrx",
    "ref_sup4",
    "strp_sup",
    "data16",
    "line_strp",
    "implicit_const",
    "loclistx",
    "rnglistx",
    "ref_sup8",
    "strx1",
    "strx2",
    "strx3",
    "strx4",
    "addrx1",
    "addrx2",
    "addrx3",
    "addrx4",
];

const TYPES: [&str; 29] = [
    "array_type",
    "class_type",
    "enumeration_type",
    "pointer_type",
    "reference_type",
    "string_type",
    "structure_type",
    "subroutine_type",
    "typedef",
    "union_type",
    "ptr_to_member_type",
    "set_type",
    "subrange_type",
    "base_type",
    "const_type",
    "file_type",
    "packed_type",
    "volatile_type",
    "restrict_type",
    "interface_type",
    "unspecified_type",
    "shared_type",
    "rvalue_reference_type",
    "template_alias",
    "coarray_type",
    "dynamic_type",
    "atomic_type",
    "immutable_type",
    "LLVM_ptrauth_type",
];

fn walk(unit: &Unit, index: usize, result: &mut Vec<usize>) {
    result.push(index);
    for &child in &unit.dies[index].children {
        walk(unit, child, result);
    }
}

fn code_range(die: &Die, ctx: &UnitContext<'_>) -> Option<(Target, i128)> {
    let low = die.get(AT.get("low_pc"))?;
    let high = die.get(AT.get("high_pc"))?;
    let Address::Target(low) = ctx.address(low.form, &low.value) else {
        return None;
    };
    let low = &low;
    if high.form == FORM.get("addr") {
        let AttributeValue::Target(end) = &high.value else {
            return None;
        };
        if end.section != low.section {
            return None;
        }
        return Some((low.clone(), end.offset - low.offset));
    }
    Some((low.clone(), high.value.integer().unwrap_or(0)))
}

pub fn verify_units(obj: &ElfObject, units: &[Unit]) -> Vec<ByteString> {
    let mut relocated: Vec<&ByteString> = obj
        .relocated
        .iter()
        .filter(|section| section.ends_with(b".dwo"))
        .collect();
    relocated.sort();
    let mut errors: Vec<ByteString> = relocated
        .into_iter()
        .map(|section| bformat!("{} has relocations", section))
        .collect();
    let strings = obj.section(".debug_str");
    for unit in units {
        let place = format!(
            "{}unit at 0x{:x}",
            if unit.split { "split " } else { "" },
            unit.offset
        );
        errors.extend(unit.problems.iter().map(|p| format!("{place}: {p}").into()));
        let tops: &[&str] = if unit.dwo_id.is_some() && !unit.split && unit.version >= 5 {
            &["skeleton_unit"]
        } else {
            &["compile_unit", "partial_unit"]
        };
        if !tops.iter().any(|top| TAG.get(top) == unit.root().tag) {
            errors.push(format!("{place}: its top DIE is {}", TAG.name(unit.root().tag)).into());
        }
        if unit.split && unit.skeleton.is_none() {
            errors.push(format!("{place}: no skeleton unit has its DWO ID").into());
        }
        let skeleton = unit.skeleton.map(|index| &units[index]);
        let ctx = unit_context(obj, unit, skeleton);
        let mut dies = Vec::new();
        walk(unit, 0, &mut dies);
        let mut subprogram_ranges: Vec<(Target, i128, usize)> = Vec::new();
        for &index in &dies {
            let die = &unit.dies[index];
            let name = format!("{place}, DIE 0x{:x} {}", die.offset, TAG.name(die.tag));
            if die.has_children && die.children.is_empty() {
                // An empty children list is valid but wasteful; llc avoids it.
                errors.push(format!("{name}: has an empty children list").into());
            }
            for (position, attribute) in die.attributes.iter().enumerate() {
                let label = format!("{name} {}", AT.name(attribute.name));
                if unit.version < 5
                    && VERSION_5_FORMS
                        .iter()
                        .any(|f| FORM.get(f) == attribute.form)
                {
                    errors.push(
                        format!("{label}: {} needs DWARF 5", FORM.name(attribute.form)).into(),
                    );
                }
                if is_reference_form(attribute.form) {
                    let offset = attribute.value.integer().unwrap_or(-1);
                    let Some(target) = unit.at(offset) else {
                        errors.push(
                            format!("{label}: refers to 0x{offset:x}, which is no DIE").into(),
                        );
                        continue;
                    };
                    if (attribute.name == AT.get("type")
                        || attribute.name == AT.get("containing_type"))
                        && !TYPES.iter().any(|t| TAG.get(t) == target.tag)
                    {
                        errors
                            .push(format!("{label}: refers to a {}", TAG.name(target.tag)).into());
                    }
                    if attribute.name == AT.get("specification")
                        && target.get(AT.get("declaration")).is_none()
                    {
                        errors.push(
                            format!("{label}: refers to a DIE that is no declaration").into(),
                        );
                    }
                } else if attribute.form == FORM.get("strp") {
                    let offset = attribute.value.integer().unwrap_or(0) as usize;
                    if offset >= strings.len() || (offset != 0 && strings[offset - 1] != 0) {
                        errors.push(
                            format!("{label}: 0x{offset:x} is no string in .debug_str").into(),
                        );
                    }
                } else if attribute.name == AT.get("decl_file") {
                    if ctx.files.is_none() {
                        errors.push(format!("{label}: the unit has no line table").into());
                    } else if format_value(die, position, &ctx).starts_with("<file") {
                        errors.push(
                            format!(
                                "{label}: no file {} in the line table",
                                attribute.value.integer().unwrap_or(0)
                            )
                            .into(),
                        );
                    }
                }
            }
            if die.tag == TAG.get("subprogram")
                && let Some((begin, length)) = code_range(die, &ctx)
            {
                let size = obj.section(&begin.section).len() as i128;
                if begin.offset + length > size {
                    errors.push(bformat!(
                        "{}: its range ends beyond {}",
                        &name,
                        &begin.section
                    ));
                }
                subprogram_ranges.push((begin, length, index));
            }
        }
        // A split unit's code is in its skeleton's range.
        let owner = skeleton.unwrap_or(unit);
        let owner_skeleton = owner.skeleton.map(|index| &units[index]);
        let unit_range = code_range(owner.root(), &unit_context(obj, owner, owner_skeleton));
        let spans = unit_spans(obj, owner, unit_range);
        for (begin, length, index) in &subprogram_ranges {
            if let Some(spans) = &spans
                && !spans.iter().any(|(section, low, high)| {
                    *section == begin.section
                        && *low <= begin.offset
                        && begin.offset + length <= *high
                })
            {
                errors.push(
                    format!(
                        "{place}, DIE 0x{:x}: its range is outside the unit's",
                        unit.dies[*index].offset
                    )
                    .into(),
                );
            }
        }
        let mut ordered = subprogram_ranges.clone();
        ordered.sort_by(|a, b| (&a.0.section, a.0.offset).cmp(&(&b.0.section, b.0.offset)));
        for pair in ordered.windows(2) {
            let ((first, length, die), (second, _, other)) = (&pair[0], &pair[1]);
            if first.section == second.section && first.offset + length > second.offset {
                errors.push(
                    format!(
                        "{place}: the ranges of DIEs 0x{:x} and 0x{:x} overlap",
                        unit.dies[*die].offset, unit.dies[*other].offset
                    )
                    .into(),
                );
            }
        }
    }
    errors
}

/// The unit's code as (section, begin, end), None when it says none.
fn unit_spans(
    obj: &ElfObject,
    unit: &Unit,
    unit_range: Option<(Target, i128)>,
) -> Option<Vec<(ByteString, i128, i128)>> {
    if let Some((begin, length)) = unit_range {
        return Some(vec![(
            begin.section.clone(),
            begin.offset,
            begin.offset + length,
        )]);
    }
    let ranges = unit.root().get(AT.get("ranges"))?;
    let start = ranges.value.integer()? as usize;
    let size = unit.address_size;
    let mut spans = Vec::new();
    let at = |section: &str, place: usize| obj.target_at(section, place as u64);
    if unit.version < 5 {
        let mut cursor = Cursor::new(obj.section(".debug_ranges"), start);
        loop {
            let place = cursor.position;
            if cursor.fixed(size).is_err() || cursor.fixed(size).is_err() {
                return Some(spans);
            }
            let (Some(begin), Some(end)) = (
                at(".debug_ranges", place),
                at(".debug_ranges", place + size),
            ) else {
                return Some(spans);
            };
            spans.push((begin.section.clone(), begin.offset, end.offset));
        }
    }
    if ranges.form != FORM.get("sec_offset") {
        return None;
    }
    let mut cursor = Cursor::new(obj.section(".debug_rnglists"), start);
    loop {
        let kind = cursor.fixed(1).ok()?;
        if kind == 0 {
            return Some(spans);
        }
        let place = cursor.position;
        if kind == 6 {
            cursor.fixed(size).ok()?;
            cursor.fixed(size).ok()?;
            if let (Some(begin), Some(end)) = (
                at(".debug_rnglists", place),
                at(".debug_rnglists", place + size),
            ) {
                spans.push((begin.section.clone(), begin.offset, end.offset));
            }
        } else if kind == 7 {
            cursor.fixed(size).ok()?;
            let length = cursor.uleb().ok()? as i128;
            if let Some(begin) = at(".debug_rnglists", place) {
                spans.push((begin.section.clone(), begin.offset, begin.offset + length));
            }
        } else {
            return None;
        }
    }
}

/// The dump of the object file `data` (dump.rs), then the verifier's errors, each line
/// `error: ...`.
pub fn dump_object(data: &[u8]) -> ByteString {
    let (obj, units) = match read_object(data).and_then(|obj| read_units(&obj).map(|u| (obj, u))) {
        Ok(read) => read,
        Err(error) => return format!("error: {}\n", error.0).into(),
    };
    let mut lines = dump_units(&obj, &units);
    lines.extend(
        verify_units(&obj, &units)
            .into_iter()
            .map(|problem| bformat!("error: {}", problem)),
    );
    lines
        .into_iter()
        .map(|line| bformat!("{}\n", line))
        .collect()
}

/// The lines of `assembly` that debug information must not change: all but `.file`,
/// `.loc`, the function begin labels and the debug sections, which the module writer puts
/// last (doc/debug_info.md, "Debug info must not change code").
pub fn code_lines(assembly: &str) -> Vec<&str> {
    let mut lines = Vec::new();
    for line in assembly.lines() {
        if line.starts_with(".section\t.debug_") || line.starts_with(".section\t__DWARF,") {
            break;
        }
        if line.starts_with("\t.file\t") || line.starts_with("\t.loc\t") {
            continue;
        }
        if (line.starts_with(".Lfunc_begin")
            || line.starts_with("Lfunc_begin")
            || line.starts_with("Lfunc_end"))
            && line.ends_with(':')
        {
            continue;
        }
        lines.push(line);
    }
    lines
}
