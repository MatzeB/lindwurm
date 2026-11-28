//! DIE trees to the assembler directives of the debug sections (Python `debuginfo/emit.py`).
//!
//! [`write_units`] encodes the compile units: it picks a form for every attribute value
//! (die.rs), shares abbreviations between DIEs with the same tag, children flag and
//! (attribute, form) list, computes every DIE's offset so that a `DW_FORM_ref4` is a plain
//! number, and writes `.debug_abbrev`, `.debug_info`, `.debug_str` and the range lists, all
//! through the target's directives (target.rs).
//!
//! A unit's ranges are None for a unit whose `DW_AT_low_pc`/`DW_AT_high_pc` the builder set,
//! or the (begin, end) label pairs of its `DW_AT_ranges`.
use super::die::{DieId, Dies, Part, Value};
use super::dwarf::{AT, FORM, RLE, TAG, UT};
use super::leb128::{sleb128, uleb128};
use super::target::DebugTarget;
use crate::hash::HashMap;
use std::fmt::Write;

/// A unit to write: its DIEs, the compile unit's DIE, and its range list.
pub struct EncodedUnit {
    pub dies: Dies,
    pub root: DieId,
    pub ranges: Option<Vec<(String, String)>>,
}

const FIXED: [(&str, usize); 4] = [("data1", 1), ("data2", 2), ("data4", 4), ("data8", 8)];

fn fixed_size(form: &str) -> Option<usize> {
    FIXED
        .iter()
        .find(|(f, _)| *f == form)
        .map(|&(_, size)| size)
}

fn directive(size: usize) -> &'static str {
    match size {
        1 => ".byte",
        2 => ".short",
        4 => ".long",
        _ => ".quad",
    }
}

fn constant_form(value: i128, form: Option<&'static str>) -> &'static str {
    if let Some(form) = form {
        return form;
    }
    if value < 0 {
        return "sdata";
    }
    for (form, size) in FIXED {
        if value < 1i128 << (8 * size) {
            return form;
        }
    }
    "udata"
}

/// `data` as the quoted operand of `.asciz`.
pub fn asm_string(data: &[u8]) -> String {
    let mut out = String::from("\"");
    for &byte in data {
        if byte == b'"' || byte == b'\\' {
            out.push('\\');
            out.push(byte as char);
        } else if (0x20..0x7F).contains(&byte) {
            out.push(byte as char);
        } else {
            write!(out, "\\{byte:03o}").unwrap();
        }
    }
    out.push('"');
    out
}

type AbbreviationKey = (u32, bool, Vec<(u32, &'static str, Option<i128>)>);

struct Abbreviation {
    code: usize,
    tag: u32,
    children: bool,
    /// (attribute, form, implicit constant or None)
    attributes: Vec<(u32, &'static str, Option<i128>)>,
}

struct Writer<'a> {
    out: &'a mut String,
    target: &'a dyn DebugTarget,
    version: i128,
    abbreviations: Vec<Abbreviation>,
    abbreviation_index: HashMap<AbbreviationKey, usize>,
    /// Per unit, per DIE, its abbreviation.
    die_abbreviations: HashMap<(usize, DieId), usize>,
    strings: Vec<(Vec<u8>, String)>,
    string_index: HashMap<Vec<u8>, usize>,
}

impl Writer<'_> {
    fn form(value: &Value) -> &'static str {
        match value {
            Value::Constant { value, form } => constant_form(*value, *form),
            Value::String(_) => "strp",
            Value::Flag => "flag_present",
            Value::Reference(_) => "ref4",
            Value::Address(_) => "addr",
            Value::Length { .. } => "data4",
            Value::SectionOffset(_) => "sec_offset",
            Value::Expression(_) => "exprloc",
        }
    }

    fn size(&self, form: &str, value: &Value) -> usize {
        if let Some(size) = fixed_size(form) {
            return size;
        }
        match (form, value) {
            ("udata", Value::Constant { value, .. }) => uleb128(*value as u128).len(),
            ("sdata", Value::Constant { value, .. }) => sleb128(*value).len(),
            ("strp" | "ref4" | "sec_offset", _) => 4,
            ("flag_present" | "implicit_const", _) => 0,
            ("addr", _) => self.target.address_size(),
            ("exprloc", Value::Expression(parts)) => {
                let length = self.expression_size(parts);
                uleb128(length as u128).len() + length
            }
            _ => panic!("no size for {form}"),
        }
    }

    fn expression_size(&self, parts: &[Part]) -> usize {
        parts
            .iter()
            .map(|part| match part {
                Part::Bytes(bytes) => bytes.len(),
                Part::Address(_) => self.target.address_size(),
                Part::Data { size, .. } => *size,
            })
            .sum()
    }

    fn abbreviation(&mut self, dies: &Dies, die: DieId) -> usize {
        let data = &dies.dies[die];
        let attributes: Vec<_> = data
            .attributes
            .iter()
            .map(|(attribute, value)| {
                let form = Self::form(value);
                let implicit = match (form, value) {
                    ("implicit_const", Value::Constant { value, .. }) => Some(*value),
                    _ => None,
                };
                (*attribute, form, implicit)
            })
            .collect();
        let key = (data.tag, !data.children.is_empty(), attributes);
        if let Some(&index) = self.abbreviation_index.get(&key) {
            return index;
        }
        let index = self.abbreviations.len();
        self.abbreviations.push(Abbreviation {
            code: index + 1,
            tag: key.0,
            children: key.1,
            attributes: key.2.clone(),
        });
        self.abbreviation_index.insert(key, index);
        index
    }

    /// Set the offsets of `die` and its children from `offset`; the offset after them.
    fn layout(&mut self, unit: usize, dies: &mut Dies, die: DieId, mut offset: i64) -> i64 {
        let abbreviation = self.abbreviation(dies, die);
        self.die_abbreviations.insert((unit, die), abbreviation);
        dies.dies[die].offset = offset;
        offset += uleb128(self.abbreviations[abbreviation].code as u128).len() as i64;
        for ((_, form, _), (_, value)) in self.abbreviations[abbreviation]
            .attributes
            .iter()
            .zip(&dies.dies[die].attributes)
        {
            offset += self.size(form, value) as i64;
        }
        let children = dies.dies[die].children.clone();
        if !children.is_empty() {
            for child in children {
                offset = self.layout(unit, dies, child, offset);
            }
            offset += 1;
        }
        offset
    }

    fn string_label(&mut self, value: &[u8]) -> String {
        if let Some(&index) = self.string_index.get(value) {
            return self.strings[index].1.clone();
        }
        let label = self
            .target
            .private_label(&format!("info_string{}", self.strings.len()));
        self.string_index.insert(value.to_vec(), self.strings.len());
        self.strings.push((value.to_vec(), label.clone()));
        label
    }

    fn line(&mut self, directive: &str, comment: &str) {
        if comment.is_empty() {
            writeln!(self.out, "\t{directive}").unwrap();
        } else {
            writeln!(
                self.out,
                "\t{directive}\t{} {comment}",
                self.target.comment()
            )
            .unwrap();
        }
    }

    fn value(&mut self, dies: &Dies, attribute: u32, form: &str, value: &Value) {
        let name = AT.name(attribute);
        if let Some(size) = fixed_size(form) {
            match value {
                Value::Length { end, begin } => self.line(&format!(".long\t{end}-{begin}"), &name),
                Value::Constant { value, .. } => {
                    let number = value.rem_euclid(1i128 << (8 * size));
                    self.line(&format!("{}\t{number}", directive(size)), &name);
                }
                _ => panic!("a fixed form of {value:?}"),
            }
            return;
        }
        match (form, value) {
            ("udata", Value::Constant { value, .. }) => {
                self.line(&format!(".uleb128\t{value}"), &name)
            }
            ("sdata", Value::Constant { value, .. }) => {
                self.line(&format!(".sleb128\t{value}"), &name)
            }
            ("strp", Value::String(bytes)) => {
                let label = self.string_label(bytes);
                let line = self.target.section_offset(&label, "debug_str");
                self.line(&line, &name);
            }
            ("ref4", Value::Reference(die)) => {
                let offset = dies.dies[*die].offset;
                assert!(offset >= 0, "reference to a DIE of another unit");
                self.line(&format!(".long\t0x{offset:x}"), &name);
            }
            ("sec_offset", Value::SectionOffset(label)) => {
                let mut section = if attribute == AT.get("stmt_list") {
                    "debug_line"
                } else {
                    "debug_ranges"
                };
                if attribute == AT.get("ranges") && self.version >= 5 {
                    section = "debug_rnglists";
                }
                let line = self.target.section_offset(label, section);
                self.line(&line, &name);
            }
            ("addr", Value::Address(symbol)) => {
                let line = self.target.address(symbol);
                self.line(&line, &name);
            }
            ("exprloc", Value::Expression(parts)) => {
                let size = self.expression_size(parts);
                self.line(&format!(".uleb128\t{size}"), &name);
                for part in parts {
                    match part {
                        Part::Bytes(bytes) => {
                            for byte in bytes {
                                self.line(&format!(".byte\t{byte}"), "");
                            }
                        }
                        Part::Address(symbol) => {
                            let line = self.target.address(symbol);
                            self.line(&line, "");
                        }
                        Part::Data { directive, .. } => self.line(directive, ""),
                    }
                }
            }
            ("flag_present" | "implicit_const", _) => {}
            _ => panic!("form {form} for {value:?}"),
        }
    }

    fn die(&mut self, unit: usize, dies: &Dies, die: DieId) {
        let abbreviation = self.die_abbreviations[&(unit, die)];
        let (code, attributes) = {
            let a = &self.abbreviations[abbreviation];
            (a.code, a.attributes.clone())
        };
        let data = &dies.dies[die];
        self.line(
            &format!(".uleb128\t{code}"),
            &format!("Abbrev [{code}] 0x{:x} {}", data.offset, TAG.name(data.tag)),
        );
        for ((attribute, form, _), (_, value)) in attributes.iter().zip(&data.attributes) {
            self.value(dies, *attribute, form, value);
        }
        if !data.children.is_empty() {
            for &child in &data.children {
                self.die(unit, dies, child);
            }
            self.line(".byte\t0", "End Of Children Mark");
        }
    }
}

fn section_start(target: &dyn DebugTarget, section: &str) -> String {
    target.private_label(&format!("section_{section}"))
}

pub fn ranges_label(target: &dyn DebugTarget, index: usize) -> String {
    target.private_label(&format!("debug_ranges{index}"))
}

/// Write the debug sections of `units`. A unit's `DW_AT_ranges` value must be the
/// `SectionOffset` of the label `ranges_label(index)`.
pub fn write_units(
    out: &mut String,
    units: &mut [EncodedUnit],
    version: i128,
    target: &dyn DebugTarget,
) {
    let mut writer = Writer {
        out,
        target,
        version,
        abbreviations: Vec::new(),
        abbreviation_index: HashMap::default(),
        die_abbreviations: HashMap::default(),
        strings: Vec::new(),
        string_index: HashMap::default(),
    };
    let header = if version >= 5 { 12 } else { 11 };
    for (index, unit) in units.iter_mut().enumerate() {
        writer.layout(index, &mut unit.dies, unit.root, header);
    }

    let abbrev_start = section_start(target, "debug_abbrev");
    writeln!(writer.out, "{}", target.section("debug_abbrev")).unwrap();
    writeln!(writer.out, "{abbrev_start}:").unwrap();
    let abbreviations = std::mem::take(&mut writer.abbreviations);
    for abbreviation in &abbreviations {
        writer.line(
            &format!(".uleb128\t{}", abbreviation.code),
            "Abbreviation Code",
        );
        writer.line(
            &format!(".uleb128\t{}", abbreviation.tag),
            &TAG.name(abbreviation.tag),
        );
        writer.line(
            &format!(".byte\t{}", u8::from(abbreviation.children)),
            if abbreviation.children {
                "DW_CHILDREN_yes"
            } else {
                "DW_CHILDREN_no"
            },
        );
        for &(attribute, form, implicit) in &abbreviation.attributes {
            writer.line(&format!(".uleb128\t{attribute}"), &AT.name(attribute));
            writer.line(
                &format!(".uleb128\t{}", FORM.get(form)),
                &format!("DW_FORM_{form}"),
            );
            if let Some(implicit) = implicit {
                writer.line(&format!(".sleb128\t{implicit}"), "");
            }
        }
        writer.line(".byte\t0", "EOM(1)");
        writer.line(".byte\t0", "EOM(2)");
    }
    writer.line(".byte\t0", "EOM(3)");
    writer.abbreviations = abbreviations;

    writeln!(writer.out, "{}", target.section("debug_info")).unwrap();
    for (index, unit) in units.iter().enumerate() {
        let begin = target.private_label(&format!("cu_begin{index}"));
        let start = target.private_label(&format!("debug_info_start{index}"));
        let finish = target.private_label(&format!("debug_info_end{index}"));
        writeln!(writer.out, "{begin}:").unwrap();
        writer.line(&format!(".long\t{finish}-{start}"), "Length of Unit");
        writeln!(writer.out, "{start}:").unwrap();
        writer.line(&format!(".short\t{version}"), "DWARF version number");
        let abbrev_offset = target.section_offset(&abbrev_start, "debug_abbrev");
        let address_size = format!(".byte\t{}", target.address_size());
        if version >= 5 {
            writer.line(&format!(".byte\t{}", UT.get("compile")), "DWARF Unit Type");
            writer.line(&address_size, "Address Size (in bytes)");
            writer.line(&abbrev_offset, "Offset Into Abbrev. Section");
        } else {
            writer.line(&abbrev_offset, "Offset Into Abbrev. Section");
            writer.line(&address_size, "Address Size (in bytes)");
        }
        writer.die(index, &unit.dies, unit.root);
        writeln!(writer.out, "{finish}:").unwrap();
    }

    if units.iter().any(|unit| unit.ranges.is_some()) {
        if version >= 5 {
            write_rnglists(&mut writer, units);
        } else {
            write_ranges(&mut writer, units);
        }
    }

    if !writer.strings.is_empty() {
        writeln!(writer.out, "{}", target.section("debug_str")).unwrap();
        for (value, label) in std::mem::take(&mut writer.strings) {
            writeln!(writer.out, "{label}:").unwrap();
            writer.line(
                &format!(".asciz\t{}", asm_string(&value)),
                &String::from_utf8_lossy(&value),
            );
        }
    }
}

fn write_ranges(writer: &mut Writer<'_>, units: &[EncodedUnit]) {
    let target = writer.target;
    writeln!(writer.out, "{}", target.section("debug_ranges")).unwrap();
    for (index, unit) in units.iter().enumerate() {
        let Some(ranges) = &unit.ranges else {
            continue;
        };
        writeln!(writer.out, "{}:", ranges_label(target, index)).unwrap();
        for (begin, end) in ranges {
            writer.line(&target.address(begin), "");
            writer.line(&target.address(end), "");
        }
        writer.line(&target.address("0"), "");
        writer.line(&target.address("0"), "");
    }
}

fn write_rnglists(writer: &mut Writer<'_>, units: &[EncodedUnit]) {
    let target = writer.target;
    let start = target.private_label("debug_list_header_start0");
    let end = target.private_label("debug_list_header_end0");
    writeln!(writer.out, "{}", target.section("debug_rnglists")).unwrap();
    writer.line(&format!(".long\t{end}-{start}"), "Length");
    writeln!(writer.out, "{start}:").unwrap();
    writer.line(".short\t5", "Version");
    writer.line(&format!(".byte\t{}", target.address_size()), "Address size");
    writer.line(".byte\t0", "Segment selector size");
    writer.line(".long\t0", "Offset entry count");
    for (index, unit) in units.iter().enumerate() {
        let Some(ranges) = &unit.ranges else {
            continue;
        };
        writeln!(writer.out, "{}:", ranges_label(target, index)).unwrap();
        for (begin, finish) in ranges {
            writer.line(
                &format!(".byte\t{}", RLE.get("start_end")),
                "DW_RLE_start_end",
            );
            writer.line(&target.address(begin), "");
            writer.line(&target.address(finish), "");
        }
        writer.line(
            &format!(".byte\t{}", RLE.get("end_of_list")),
            "DW_RLE_end_of_list",
        );
    }
    writeln!(writer.out, "{end}:").unwrap();
}
