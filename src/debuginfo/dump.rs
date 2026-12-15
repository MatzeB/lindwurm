//! Print the DIE trees of an object in a stable, normalized text form (Python
//! `debuginfo/dump.py`).
//!
//! The form leaves out what changes with unrelated edits: offsets, forms and abbreviation
//! numbers. References print as the tag and name of what they point to, following unnamed
//! types (`-> DW_TAG_pointer_type -> DW_TAG_const_type -> DW_TAG_base_type "char"`);
//! addresses print as symbol and offset (`norm`, `.text+0x10`), a high_pc as the end of the
//! function it closes; `DW_AT_decl_file` as the file's name in the line table.
use super::dwarf::{ACCESS, AT, ATE, CC, Constants, FORM, INL, LANG, OP, TAG, VIRTUALITY};
use super::leb128::uleb128;
use super::reader::{
    AttributeValue, Cursor, Die, ElfObject, LineFile, Target, Unit, read_line_files, unit_base,
};
use crate::bformat;
use crate::bytes::{ByteString, join};
use std::fmt::Write;

fn enumerated(name: u32) -> Option<&'static Constants> {
    [
        ("language", &LANG),
        ("encoding", &ATE),
        ("accessibility", &ACCESS),
        ("virtuality", &VIRTUALITY),
        ("calling_convention", &CC),
        ("inline", &INL),
    ]
    .into_iter()
    .find(|(attribute, _)| AT.get(attribute) == name)
    .map(|(_, table)| table)
}

fn form_in(form: u32, names: &[&str]) -> bool {
    names.iter().any(|name| FORM.get(name) == form)
}

pub fn is_string_form(form: u32) -> bool {
    form_in(
        form,
        &[
            "string",
            "strp",
            "line_strp",
            "strx",
            "strx1",
            "strx2",
            "strx3",
            "strx4",
            "GNU_str_index",
        ],
    )
}

fn is_addrx_form(form: u32) -> bool {
    form_in(
        form,
        &[
            "addrx",
            "addrx1",
            "addrx2",
            "addrx3",
            "addrx4",
            "GNU_addr_index",
        ],
    )
}

pub fn is_reference_form(form: u32) -> bool {
    form_in(form, &["ref1", "ref2", "ref4", "ref8", "ref_udata"])
}

fn block_prefix(form: u32) -> Option<usize> {
    [("block1", 1), ("block2", 2), ("block4", 4)]
        .into_iter()
        .find(|(name, _)| FORM.get(name) == form)
        .map(|(_, size)| size)
}

fn is_base(name: u32) -> bool {
    [
        "str_offsets_base",
        "addr_base",
        "loclists_base",
        "rnglists_base",
        "GNU_addr_base",
        "GNU_ranges_base",
    ]
    .iter()
    .any(|base| AT.get(base) == name)
}

/// An address: relocated, or a plain number.
pub enum Address {
    Target(Target),
    Number(i128),
}

/// What reading a unit's values needs: the object, the unit, its line table's files. A split
/// unit reads strings from the `.dwo` sections, and addresses and the line table through its
/// skeleton.
pub struct UnitContext<'a> {
    pub obj: &'a ElfObject,
    pub unit: &'a Unit,
    pub skeleton: Option<&'a Unit>,
    pub files: Option<Vec<Option<LineFile>>>,
}

impl UnitContext<'_> {
    /// The string of an attribute value of the form `form`.
    pub fn string(&self, form: u32, value: &AttributeValue) -> Vec<u8> {
        let number = match value {
            AttributeValue::Bytes(bytes) => return bytes.clone(),
            AttributeValue::Integer(number) => *number as usize,
            AttributeValue::Target(target) => target.offset as usize,
        };
        let cstring = |section: &str, at: usize| {
            Cursor::new(self.obj.section(section), at)
                .cstring()
                .map(<[u8]>::to_vec)
                .unwrap_or_default()
        };
        if form == FORM.get("strp") {
            return cstring(".debug_str", number);
        }
        if form == FORM.get("line_strp") {
            return cstring(".debug_line_str", number);
        }
        let (base, suffix) = if self.unit.split {
            // The offsets of a split unit start after version 5's header.
            (if self.unit.version >= 5 { 8 } else { 0 }, ".dwo")
        } else {
            let base = unit_base(self.unit, AT.get("str_offsets_base"))
                .filter(|&b| b != 0)
                .unwrap_or(8) as usize;
            (base, "")
        };
        let offsets = self.obj.section(format!(".debug_str_offsets{suffix}"));
        let offset = Cursor::new(offsets, base + 4 * number)
            .fixed(4)
            .unwrap_or(0) as usize;
        cstring(&format!(".debug_str{suffix}"), offset)
    }

    pub fn address(&self, form: u32, value: &AttributeValue) -> Address {
        let number = match value {
            AttributeValue::Target(target) => return Address::Target(target.clone()),
            AttributeValue::Integer(number) => *number,
            AttributeValue::Bytes(_) => 0,
        };
        if is_addrx_form(form) {
            let owner = self.skeleton.unwrap_or(self.unit);
            let base = unit_base(owner, AT.get("addr_base"))
                .or_else(|| unit_base(owner, AT.get("GNU_addr_base")))
                .unwrap_or(if owner.version >= 5 { 8 } else { 0 });
            let place = base + self.unit.address_size as i128 * number;
            if let Some(target) = u64::try_from(place)
                .ok()
                .and_then(|place| self.obj.target_at(".debug_addr", place))
            {
                return Address::Target(target.clone());
            }
            return Address::Number(i128::from(
                Cursor::new(self.obj.section(".debug_addr"), place as usize)
                    .fixed(self.unit.address_size)
                    .unwrap_or(0),
            ));
        }
        Address::Number(number)
    }

    fn describe_address(&self, value: &Address) -> ByteString {
        match value {
            Address::Target(target) => self.obj.describe(target),
            Address::Number(number) => format!("0x{number:x}").into(),
        }
    }
}

/// A line table file's path: its name in its directory, which assemblers split differently.
pub fn file_path(entry: &LineFile) -> Vec<u8> {
    if entry.name.starts_with(b"/") || entry.directory.is_empty() {
        return entry.name.clone();
    }
    let mut directory = entry.directory.as_slice();
    while let Some(rest) = directory.strip_suffix(b"/") {
        directory = rest;
    }
    [directory, b"/", &entry.name].concat()
}

/// Python's `bytes.decode("utf-8", "backslashreplace")`, quoted with `\` and `"` escaped.
pub fn quote(data: &[u8]) -> String {
    let mut text = String::new();
    for chunk in data.utf8_chunks() {
        text.push_str(chunk.valid());
        for byte in chunk.invalid() {
            write!(text, "\\x{byte:02x}").unwrap();
        }
    }
    format!("\"{}\"", text.replace('\\', "\\\\").replace('"', "\\\""))
}

fn die_name(die: &Die, ctx: &UnitContext<'_>) -> Option<Vec<u8>> {
    let attribute = die.get(AT.get("name"))?;
    if !is_string_form(attribute.form) {
        return None;
    }
    Some(ctx.string(attribute.form, &attribute.value))
}

pub fn describe_reference(die: Option<&Die>, ctx: &UnitContext<'_>, depth: usize) -> String {
    let Some(die) = die else {
        return "<invalid reference>".into();
    };
    let text = TAG.name(die.tag);
    if let Some(name) = die_name(die, ctx) {
        return format!("{text} {}", quote(&name));
    }
    if depth >= 6 {
        return text;
    }
    if let Some(referenced) = die.get(AT.get("type"))
        && is_reference_form(referenced.form)
    {
        let target = ctx.unit.at(referenced.value.integer().unwrap_or(-1));
        return format!("{text} -> {}", describe_reference(target, ctx, depth + 1));
    }
    text
}

/// The operations of a DWARF expression whose bytes start at offset `start` of
/// `.debug_info`.
pub fn decode_expression(block: &[u8], start: i128, ctx: &UnitContext<'_>) -> ByteString {
    decode(block, start, ctx).unwrap_or_else(|error| format!("<{}>", error.0).into())
}

fn decode(
    block: &[u8],
    start: i128,
    ctx: &UnitContext<'_>,
) -> Result<ByteString, super::reader::DwarfError> {
    let mut cursor = Cursor::new(block, 0);
    let mut parts: Vec<ByteString> = Vec::new();
    let section = if ctx.unit.split {
        ".debug_info.dwo"
    } else {
        ".debug_info"
    };
    let target = |place: i128| {
        u64::try_from(place)
            .ok()
            .and_then(|place| ctx.obj.target_at(section, place))
    };
    let op = |name: &str| OP.get(name);
    while cursor.position < block.len() {
        let opcode = cursor.fixed(1)? as u32;
        if (op("reg0")..op("reg0") + 32).contains(&opcode) {
            parts.push(format!("DW_OP_reg{}", opcode - op("reg0")).into());
            continue;
        }
        if (op("breg0")..op("breg0") + 32).contains(&opcode) {
            parts.push(format!("DW_OP_breg{} {}", opcode - op("breg0"), cursor.sleb()?).into());
            continue;
        }
        if (op("lit0")..op("lit0") + 32).contains(&opcode) {
            parts.push(format!("DW_OP_lit{}", opcode - op("lit0")).into());
            continue;
        }
        let name = OP.name(opcode);
        if opcode == op("addr") {
            let place = start + cursor.position as i128;
            let value = cursor.fixed(ctx.unit.address_size)?;
            let address = match target(place) {
                Some(target) => Address::Target(target.clone()),
                None => Address::Number(i128::from(value)),
            };
            parts.push(bformat!("{} {}", name, ctx.describe_address(&address)));
        } else if opcode == op("const8u") || opcode == op("const4u") {
            let place = start + cursor.position as i128;
            let value = cursor.fixed(if opcode == op("const8u") { 8 } else { 4 })?;
            match target(place) {
                Some(target) => parts.push(bformat!(
                    "{} {}",
                    name,
                    ctx.describe_address(&Address::Target(target.clone()))
                )),
                None => parts.push(format!("{name} {value}").into()),
            }
        } else if opcode == op("const1u") || opcode == op("const1s") {
            parts.push(format!("{name} {}", cursor.fixed(1)?).into());
        } else if opcode == op("const2u") || opcode == op("const2s") {
            parts.push(format!("{name} {}", cursor.fixed(2)?).into());
        } else if [op("plus_uconst"), op("constu"), op("regx"), op("piece")].contains(&opcode) {
            parts.push(format!("{name} {}", cursor.uleb()?).into());
        } else if opcode == op("consts") || opcode == op("fbreg") {
            parts.push(format!("{name} {}", cursor.sleb()?).into());
        } else if [
            op("addrx"),
            op("constx"),
            op("GNU_addr_index"),
            op("GNU_const_index"),
        ]
        .contains(&opcode)
        {
            let index = cursor.uleb()? as i128;
            let address = ctx.address(FORM.get("addrx"), &AttributeValue::Integer(index));
            parts.push(bformat!("{} {}", name, ctx.describe_address(&address)));
        } else if opcode == op("entry_value") {
            let size = cursor.uleb()? as usize;
            let inner = cursor.take(size)?;
            parts.push(bformat!(
                "{}({})",
                name,
                decode(inner, -(1i128 << 40), ctx)?
            ));
        } else if opcode == op("deref_size") {
            parts.push(format!("{name} {}", cursor.fixed(1)?).into());
        } else if opcode == op("bit_piece") {
            let size = cursor.uleb()?;
            parts.push(format!("{name} {size} {}", cursor.uleb()?).into());
        } else if opcode == op("implicit_value") {
            let size = cursor.uleb()? as usize;
            let bytes = cursor.take(size)?;
            let hex: String = bytes.iter().map(|b| format!("{b:02x}")).collect();
            parts.push(format!("{name} {hex}").into());
        } else {
            parts.push(name.into());
        }
    }
    Ok(join(&parts, ", "))
}

fn low_pc(die: &Die, ctx: &UnitContext<'_>) -> Option<Address> {
    let attribute = die.get(AT.get("low_pc"))?;
    Some(ctx.address(attribute.form, &attribute.value))
}

pub fn format_value(die: &Die, index: usize, ctx: &UnitContext<'_>) -> ByteString {
    let attribute = &die.attributes[index];
    let (name, form, value) = (attribute.name, attribute.form, &attribute.value);
    if is_base(name) {
        return "<base>".into();
    }
    if name == AT.get("GNU_dwo_id") {
        // A hash of the unit, which changes with anything in it.
        return "<dwo id>".into();
    }
    if is_string_form(form) {
        return quote(&ctx.string(form, value)).into();
    }
    let truthy = !matches!(value, AttributeValue::Integer(0))
        && !matches!(value, AttributeValue::Bytes(b) if b.is_empty());
    if form == FORM.get("flag_present") || (form == FORM.get("flag") && truthy) {
        return "true".into();
    }
    if form == FORM.get("flag") {
        return "false".into();
    }
    if is_reference_form(form) {
        let target = ctx.unit.at(value.integer().unwrap_or(-1));
        return format!("-> {}", describe_reference(target, ctx, 0)).into();
    }
    if form == FORM.get("addr") || is_addrx_form(form) {
        return ctx.describe_address(&ctx.address(form, value));
    }
    if name == AT.get("high_pc")
        && let AttributeValue::Integer(length) = value
    {
        if let Some(Address::Target(low)) = low_pc(die, ctx)
            && *length != 0
        {
            let end = Target {
                section: low.section.clone(),
                offset: low.offset + length,
                tls: None,
                external: None,
            };
            if let Some(function) = ctx.obj.function_end(&end) {
                return bformat!("end of {}", function);
            }
            return bformat!("{} + {}", ctx.obj.describe(&low), length);
        }
        return format!("low_pc + {length}").into();
    }
    if name == AT.get("stmt_list") {
        return "<line table>".into();
    }
    if name == AT.get("ranges") {
        return ranges(form, value, ctx);
    }
    if name == AT.get("const_value")
        && let AttributeValue::Bytes(bytes) = value
    {
        let bytes: Vec<String> = bytes.iter().map(|byte| format!("{byte:02x}")).collect();
        return format!("<{}>", bytes.join(" ")).into();
    }
    if block_prefix(form).is_some() || form_in(form, &["exprloc", "block"]) {
        let AttributeValue::Bytes(bytes) = value else {
            return "<no block>".into();
        };
        let prefix = block_prefix(form).unwrap_or_else(|| uleb128(bytes.len() as u128).len());
        return bformat!(
            "({})",
            decode_expression(bytes, (attribute.offset + prefix) as i128, ctx)
        );
    }
    if (name == AT.get("location") || name == AT.get("frame_base"))
        && form_in(form, &["sec_offset", "loclistx"])
    {
        return "<location list>".into();
    }
    if (name == AT.get("decl_file") || name == AT.get("call_file"))
        && let AttributeValue::Integer(number) = value
    {
        if let Some(files) = &ctx.files
            && let Ok(index) = usize::try_from(*number)
            && let Some(Some(entry)) = files.get(index)
        {
            return quote(&file_path(entry)).into();
        }
        return format!("<file {number}>").into();
    }
    if let Some(table) = enumerated(name)
        && let AttributeValue::Integer(number) = value
    {
        return table.name(*number as u32).into();
    }
    match value {
        AttributeValue::Target(target) => ctx.obj.describe(target),
        AttributeValue::Bytes(bytes) => bytes
            .iter()
            .map(|b| format!("{b:02x}"))
            .collect::<String>()
            .into(),
        AttributeValue::Integer(number) => number.to_string().into(),
    }
}

fn ranges(form: u32, value: &AttributeValue, ctx: &UnitContext<'_>) -> ByteString {
    let start = value.integer().unwrap_or(0) as usize;
    let unit = ctx.unit;
    let size = unit.address_size;
    let read = |section: &str| -> Option<Vec<ByteString>> {
        let mut pieces = Vec::new();
        let data = ctx.obj.section(section);
        let at = |place: usize| ctx.obj.target_at(section, place as u64).cloned();
        let mut cursor = Cursor::new(data, start);
        if unit.version < 5 {
            loop {
                let place = cursor.position;
                let begin = cursor.fixed(size).ok()?;
                let end = cursor.fixed(size).ok()?;
                if begin == 0 && end == 0 && at(place).is_none() {
                    break;
                }
                pieces.push(range(at(place), at(place + size), ctx));
            }
            return Some(pieces);
        }
        loop {
            let kind = cursor.fixed(1).ok()?;
            if kind == 0 {
                break;
            }
            if kind == 6 {
                let place = cursor.position;
                cursor.fixed(size).ok()?;
                cursor.fixed(size).ok()?;
                pieces.push(range(at(place), at(place + size), ctx));
            } else if kind == 7 {
                let place = cursor.position;
                cursor.fixed(size).ok()?;
                let length = cursor.uleb().ok()? as i128;
                let begin = at(place);
                let end = begin.as_ref().map(|b| Target {
                    section: b.section.clone(),
                    offset: b.offset + length,
                    tls: None,
                    external: None,
                });
                pieces.push(range(begin, end, ctx));
            } else {
                return Some(vec![format!("\0{kind}").into()]);
            }
        }
        Some(pieces)
    };
    let pieces = if unit.version < 5 {
        read(".debug_ranges").unwrap_or_default()
    } else {
        if form == FORM.get("rnglistx") {
            return format!("<range list {start}>").into();
        }
        let read = read(".debug_rnglists").unwrap_or_default();
        if let [only] = read.as_slice()
            && let Some(kind) = only.strip_prefix(b"\0")
        {
            return bformat!("<range list with entry kind {}>", crate::bytes::Raw(kind));
        }
        read
    };
    bformat!("[{}]", join(&pieces, ", "))
}

fn range(begin: Option<Target>, end: Option<Target>, ctx: &UnitContext<'_>) -> ByteString {
    let (Some(begin), Some(end)) = (begin, end) else {
        return "<unrelocated range>".into();
    };
    let closing = match ctx.obj.function_end(&end) {
        Some(function) if !function.is_empty() => bformat!("end of {}", function),
        _ => ctx.obj.describe(&end),
    };
    bformat!("{} to {}", ctx.obj.describe(&begin), closing)
}

/// The context of `unit` and its skeleton, if it is a split unit that has one.
pub fn unit_context<'a>(
    obj: &'a ElfObject,
    unit: &'a Unit,
    skeleton: Option<&'a Unit>,
) -> UnitContext<'a> {
    // A split unit's DW_AT_decl_file indexes its skeleton's line table.
    let files = skeleton
        .unwrap_or(unit)
        .root()
        .get(AT.get("stmt_list"))
        .and_then(|statement| statement.value.integer())
        .and_then(|offset| read_line_files(obj, offset as usize).ok());
    UnitContext {
        obj,
        unit,
        skeleton,
        files,
    }
}

fn dump_die(index: usize, ctx: &UnitContext<'_>, depth: usize, lines: &mut Vec<ByteString>) {
    let die = &ctx.unit.dies[index];
    let indent = "  ".repeat(depth);
    lines.push(format!("{indent}{}", TAG.name(die.tag)).into());
    for (position, attribute) in die.attributes.iter().enumerate() {
        lines.push(bformat!(
            "{}  {} {}",
            &indent,
            AT.name(attribute.name),
            format_value(die, position, ctx)
        ));
    }
    for &child in &die.children {
        dump_die(child, ctx, depth + 1, lines);
    }
}

pub fn dump_units(obj: &ElfObject, units: &[Unit]) -> Vec<ByteString> {
    let mut lines = Vec::new();
    for unit in units {
        let skeleton = unit.skeleton.map(|index| &units[index]);
        let ctx = unit_context(obj, unit, skeleton);
        let kind = if unit.split {
            if skeleton.is_some() {
                "split unit"
            } else {
                "split unit, no skeleton"
            }
        } else if unit.dwo_id.is_some() {
            "skeleton unit"
        } else {
            "unit"
        };
        lines.push(
            format!(
                "{kind} DWARF {}, {}-byte addresses",
                unit.version, unit.address_size
            )
            .into(),
        );
        if let Some(files) = &ctx.files {
            let names: Vec<String> = files
                .iter()
                .flatten()
                .map(|entry| {
                    format!(
                        "{}{}",
                        quote(&file_path(entry)),
                        if entry.md5 { " md5" } else { "" }
                    )
                })
                .collect();
            lines.push(format!("line table files: {}", names.join(", ")).into());
        }
        dump_die(0, &ctx, 0, &mut lines);
    }
    lines
}
