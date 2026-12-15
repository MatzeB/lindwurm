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
use super::dwarf::{AT, FORM, OP, RLE, TAG, UT};
use super::leb128::{sleb128, uleb128};
use super::target::DebugTarget;
use crate::bytes::ByteString;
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
    // Assemblers reject or cut off wider LEB128 operands.
    let limit = 1i128 << if form == Some("sdata") { 63 } else { 64 };
    if !(-(1i128 << 63)..limit).contains(&value) {
        let form = form.map_or("None".into(), |form| format!("'{form}'"));
        crate::raise::value_error(format!(
            "debug info constant wider than 64 bits: Constant(value={value}, form={form})"
        ));
    }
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
    out: ByteString,
    target: &'a dyn DebugTarget,
    version: i128,
    /// Writes the split unit: strings and addresses as indexes.
    split: bool,
    /// Version 5 skeletons also index strings, in a relocatable contribution.
    skeleton_string_indexes: bool,
    abbreviations: Vec<Abbreviation>,
    abbreviation_index: HashMap<AbbreviationKey, usize>,
    /// Per unit, per DIE, its abbreviation.
    die_abbreviations: HashMap<(usize, DieId), usize>,
    /// Labels in `.debug_str` and indexes in the current offsets contribution.
    strings: Vec<(Vec<u8>, String)>,
    string_index: HashMap<Vec<u8>, usize>,
    indexed_strings: IndexedStrings,
    /// The `.debug_addr` entries (address directives) and their indexes.
    addresses: Vec<ByteString>,
    address_indexes: HashMap<ByteString, usize>,
}

/// Strings by index, for `strx` forms: those of a split unit, or of one skeleton's string offsets
/// contribution.
#[derive(Default)]
struct IndexedStrings {
    values: Vec<Vec<u8>>,
    index: HashMap<Vec<u8>, usize>,
}

impl<'a> Writer<'a> {
    fn new(target: &'a dyn DebugTarget, version: i128, split: bool) -> Self {
        Self {
            out: ByteString::new(),
            target,
            version,
            split,
            skeleton_string_indexes: false,
            abbreviations: Vec::new(),
            abbreviation_index: HashMap::default(),
            die_abbreviations: HashMap::default(),
            strings: Vec::new(),
            string_index: HashMap::default(),
            indexed_strings: IndexedStrings::default(),
            addresses: Vec::new(),
            address_indexes: HashMap::default(),
        }
    }

    fn indexed_string(&mut self, value: &[u8]) -> usize {
        let strings = &mut self.indexed_strings;
        if let Some(&index) = strings.index.get(value) {
            return index;
        }
        let index = strings.values.len();
        strings.values.push(value.to_vec());
        strings.index.insert(value.to_vec(), index);
        index
    }

    fn address_index(&mut self, directive: &[u8]) -> usize {
        if let Some(&index) = self.address_indexes.get(directive) {
            return index;
        }
        let index = self.addresses.len();
        self.addresses.push(directive.into());
        self.address_indexes.insert(directive.into(), index);
        index
    }

    fn form(&mut self, attribute: u32, value: &Value) -> &'static str {
        match value {
            Value::Constant { value, form } => constant_form(*value, *form),
            Value::String(bytes) => {
                if !(self.split || self.skeleton_string_indexes) {
                    return "strp";
                }
                if self.version < 5 {
                    return "GNU_str_index";
                }
                let index = self.indexed_string(bytes);
                if index < 1 << 8 {
                    "strx1"
                } else if index < 1 << 16 {
                    "strx2"
                } else {
                    "strx4"
                }
            }
            Value::Block(bytes) => {
                assert!(bytes.len() < 1 << 8);
                "block1"
            }
            Value::Flag => "flag_present",
            Value::Reference(_) => "ref4",
            Value::Address(_) => {
                if !self.split {
                    "addr"
                } else if self.version >= 5 {
                    "addrx"
                } else {
                    "GNU_addr_index"
                }
            }
            Value::Length { .. } => "data4",
            Value::SectionOffset(_) => {
                // A split unit's sections take no relocations.
                assert!(!self.split, "{}", AT.name(attribute));
                "sec_offset"
            }
            Value::Expression(_) => "exprloc",
        }
    }

    fn size(&mut self, form: &str, value: &Value) -> usize {
        if let Some(size) = fixed_size(form) {
            return size;
        }
        match (form, value) {
            ("udata", Value::Constant { value, .. }) => uleb128(*value as u128).len(),
            ("sdata", Value::Constant { value, .. }) => sleb128(*value).len(),
            ("block1", Value::Block(bytes)) => 1 + bytes.len(),
            ("strp" | "ref4" | "sec_offset" | "strx4", _) => 4,
            ("strx1", _) => 1,
            ("strx2", _) => 2,
            ("GNU_str_index", Value::String(bytes)) => {
                uleb128(self.indexed_string(bytes) as u128).len()
            }
            ("addrx" | "GNU_addr_index", Value::Address(symbol)) => {
                let directive = self.target.address(symbol);
                uleb128(self.address_index(&directive) as u128).len()
            }
            ("flag_present" | "implicit_const", _) => 0,
            ("addr", _) => self.target.address_size(),
            ("exprloc", Value::Expression(parts)) => {
                let length = self.expression_size(parts);
                uleb128(length as u128).len() + length
            }
            _ => panic!("no size for {form}"),
        }
    }

    /// The opcode of an operation whose operand the assembler fills in, and the `.debug_addr`
    /// entry or operand directive.
    fn operation(&self, part: &Part) -> (u32, ByteString) {
        match part {
            Part::AddressOperation(symbol) => {
                let directive = self.target.address(symbol);
                let opcode = if !self.split {
                    OP.get("addr")
                } else if self.version >= 5 {
                    OP.get("addrx")
                } else {
                    OP.get("GNU_addr_index")
                };
                (opcode, directive)
            }
            Part::ConstantOperation(directive) => {
                if !self.split {
                    assert_eq!(self.target.address_size(), 8);
                    (OP.get("const8u"), directive.clone())
                } else {
                    (OP.get("GNU_const_index"), directive.clone())
                }
            }
            Part::Bytes(_) => unreachable!("bytes are no operation"),
        }
    }

    fn expression_size(&mut self, parts: &[Part]) -> usize {
        let mut size = 0;
        for part in parts {
            if let Part::Bytes(bytes) = part {
                size += bytes.len();
                continue;
            }
            let (_, directive) = self.operation(part);
            if self.split {
                size += 1 + uleb128(self.address_index(&directive) as u128).len();
            } else {
                size += 1 + self.target.address_size();
            }
        }
        size
    }

    fn abbreviation(&mut self, dies: &Dies, die: DieId) -> usize {
        let data = &dies.dies[die];
        let mut attributes = Vec::with_capacity(data.attributes.len());
        for (attribute, value) in &data.attributes {
            let form = self.form(*attribute, value);
            let implicit = match (form, value) {
                ("implicit_const", Value::Constant { value, .. }) => Some(*value),
                _ => None,
            };
            attributes.push((*attribute, form, implicit));
        }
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
        let forms: Vec<&'static str> = self.abbreviations[abbreviation]
            .attributes
            .iter()
            .map(|&(_, form, _)| form)
            .collect();
        for (form, (_, value)) in forms.into_iter().zip(&dies.dies[die].attributes) {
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

    fn line(&mut self, directive: impl AsRef<[u8]>, comment: impl AsRef<[u8]>) {
        self.out.push('\t');
        self.out.push_bytes(directive.as_ref());
        let comment = comment.as_ref();
        if !comment.is_empty() {
            write!(self.out, "\t{} ", self.target.comment()).unwrap();
            self.out.push_bytes(comment);
            self.out.push('\n');
        } else {
            self.out.push('\n');
        }
    }

    fn value(&mut self, dies: &Dies, attribute: u32, form: &str, value: &Value) {
        let name = AT.name(attribute);
        if let Some(size) = fixed_size(form) {
            match value {
                Value::Length { end, begin } => self.line(format!(".long\t{end}-{begin}"), &name),
                Value::Constant { value, .. } => {
                    let number = value.rem_euclid(1i128 << (8 * size));
                    self.line(format!("{}\t{number}", directive(size)), &name);
                }
                _ => panic!("a fixed form of {value:?}"),
            }
            return;
        }
        match (form, value) {
            ("udata", Value::Constant { value, .. }) => {
                self.line(format!(".uleb128\t{value}"), &name)
            }
            ("sdata", Value::Constant { value, .. }) => {
                self.line(format!(".sleb128\t{value}"), &name)
            }
            ("block1", Value::Block(bytes)) => {
                self.line(format!(".byte\t{}", bytes.len()), &name);
                for byte in bytes {
                    self.line(format!(".byte\t{byte}"), "");
                }
            }
            ("strp", Value::String(bytes)) => {
                let label = self.string_label(bytes);
                let line = self.target.section_offset(&label, "debug_str");
                self.line(&line, &name);
            }
            ("strx1" | "strx2" | "strx4", Value::String(bytes)) => {
                let size = (form.as_bytes()[4] - b'0') as usize;
                let index = self.indexed_string(bytes);
                self.line(format!("{}\t{index}", directive(size)), &name);
            }
            ("GNU_str_index", Value::String(bytes)) => {
                let index = self.indexed_string(bytes);
                self.line(format!(".uleb128\t{index}"), &name);
            }
            ("addrx" | "GNU_addr_index", Value::Address(symbol)) => {
                let directive = self.target.address(symbol);
                let index = self.address_index(&directive);
                self.line(format!(".uleb128\t{index}"), &name);
            }
            ("ref4", Value::Reference(die)) => {
                let offset = dies.dies[*die].offset;
                assert!(offset >= 0, "reference to a DIE of another unit");
                self.line(format!(".long\t0x{offset:x}"), &name);
            }
            ("sec_offset", Value::SectionOffset(label)) => {
                let mut section = offset_section(attribute);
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
                self.line(format!(".uleb128\t{size}"), &name);
                for part in parts {
                    if let Part::Bytes(bytes) = part {
                        for byte in bytes {
                            self.line(format!(".byte\t{byte}"), "");
                        }
                        continue;
                    }
                    let (opcode, directive) = self.operation(part);
                    self.line(format!(".byte\t{opcode}"), OP.name(opcode));
                    if self.split {
                        let index = self.address_index(&directive);
                        self.line(format!(".uleb128\t{index}"), "");
                    } else {
                        self.line(&directive, "");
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
            format!(".uleb128\t{code}"),
            format!("Abbrev [{code}] 0x{:x} {}", data.offset, TAG.name(data.tag)),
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

    fn abbreviation_table(&mut self, section: &str) {
        let start = section_start(self.target, section);
        writeln!(self.out, "{}", self.target.section(section)).unwrap();
        writeln!(self.out, "{start}:").unwrap();
        let abbreviations = std::mem::take(&mut self.abbreviations);
        for abbreviation in &abbreviations {
            self.line(
                format!(".uleb128\t{}", abbreviation.code),
                "Abbreviation Code",
            );
            self.line(
                format!(".uleb128\t{}", abbreviation.tag),
                TAG.name(abbreviation.tag),
            );
            self.line(
                format!(".byte\t{}", u8::from(abbreviation.children)),
                if abbreviation.children {
                    "DW_CHILDREN_yes"
                } else {
                    "DW_CHILDREN_no"
                },
            );
            for &(attribute, form, implicit) in &abbreviation.attributes {
                self.line(format!(".uleb128\t{attribute}"), AT.name(attribute));
                self.line(
                    format!(".uleb128\t{}", FORM.get(form)),
                    format!("DW_FORM_{form}"),
                );
                if let Some(implicit) = implicit {
                    self.line(format!(".sleb128\t{implicit}"), "");
                }
            }
            self.line(".byte\t0", "EOM(1)");
            self.line(".byte\t0", "EOM(2)");
        }
        self.line(".byte\t0", "EOM(3)");
        self.abbreviations = abbreviations;
    }

    /// A unit's header and DIEs, in `.debug_info` or, split, `.debug_info.dwo`; `dwo_id` goes
    /// into a version 5 header.
    fn unit(
        &mut self,
        index: usize,
        dies: &Dies,
        die: DieId,
        unit_type: &str,
        dwo_id: Option<u64>,
    ) {
        let target = self.target;
        let prefix = if self.split {
            "debug_info_dwo"
        } else {
            "debug_info"
        };
        let begin = target.private_label(&format!(
            "{}_begin{index}",
            if self.split { "cu_dwo" } else { "cu" }
        ));
        let start = target.private_label(&format!("{prefix}_start{index}"));
        let finish = target.private_label(&format!("{prefix}_end{index}"));
        let abbreviations = if self.split {
            // One abbreviation table at the start of a section that takes no relocations.
            ".long\t0".to_string()
        } else {
            target.section_offset(&section_start(target, "debug_abbrev"), "debug_abbrev")
        };
        writeln!(self.out, "{begin}:").unwrap();
        self.line(format!(".long\t{finish}-{start}"), "Length of Unit");
        writeln!(self.out, "{start}:").unwrap();
        self.line(format!(".short\t{}", self.version), "DWARF version number");
        let address_size = format!(".byte\t{}", target.address_size());
        if self.version >= 5 {
            self.line(format!(".byte\t{}", UT.get(unit_type)), "DWARF Unit Type");
            self.line(&address_size, "Address Size (in bytes)");
            self.line(&abbreviations, "Offset Into Abbrev. Section");
            if let Some(dwo_id) = dwo_id {
                self.line(format!(".quad\t{dwo_id}"), "DWO ID");
            }
        } else {
            self.line(&abbreviations, "Offset Into Abbrev. Section");
            self.line(&address_size, "Address Size (in bytes)");
        }
        self.die(index, dies, die);
        writeln!(self.out, "{finish}:").unwrap();
    }

    fn string_table(&mut self) {
        if self.strings.is_empty() {
            return;
        }
        writeln!(self.out, "{}", self.target.section("debug_str")).unwrap();
        for (value, label) in std::mem::take(&mut self.strings) {
            writeln!(self.out, "{label}:").unwrap();
            self.line(format!(".asciz\t{}", asm_string(&value)), &value);
        }
    }
}

/// The debug section a `DW_FORM_sec_offset` attribute points into, where it is not the range
/// lists.
fn offset_section(attribute: u32) -> &'static str {
    if attribute == AT.get("stmt_list") {
        "debug_line"
    } else if attribute == AT.get("str_offsets_base") {
        "debug_str_offsets"
    } else if attribute == AT.get("addr_base") || attribute == AT.get("GNU_addr_base") {
        "debug_addr"
    } else {
        "debug_ranges"
    }
}

fn header_size(version: i128, dwo_id: bool) -> i64 {
    if version < 5 {
        11
    } else if dwo_id {
        20
    } else {
        12
    }
}

fn section_start(target: &dyn DebugTarget, section: &str) -> String {
    target.private_label(&format!("section_{}", section.replace('.', "_")))
}

pub fn ranges_label(target: &dyn DebugTarget, index: usize) -> String {
    target.private_label(&format!("debug_ranges{index}"))
}

/// Write the debug sections of `units`. A unit's `DW_AT_ranges` value must be the
/// `SectionOffset` of the label `ranges_label(index)`.
pub fn write_units(
    out: &mut ByteString,
    units: &mut [EncodedUnit],
    version: i128,
    target: &dyn DebugTarget,
) {
    let mut writer = Writer::new(target, version, false);
    for (index, unit) in units.iter_mut().enumerate() {
        writer.layout(
            index,
            &mut unit.dies,
            unit.root,
            header_size(version, false),
        );
    }
    writer.abbreviation_table("debug_abbrev");
    writeln!(writer.out, "{}", target.section("debug_info")).unwrap();
    for (index, unit) in units.iter().enumerate() {
        writer.unit(index, &unit.dies, unit.root, "compile", None);
    }
    let ranges: Vec<_> = units.iter().map(|unit| unit.ranges.as_ref()).collect();
    write_ranges_of(&mut writer, &ranges);
    writer.string_table();
    out.push_bytes(&writer.out);
}

/// A unit of split DWARF: the skeleton stays in the object and says where the code is (line
/// table, ranges) and where the rest is (`DW_AT_dwo_name`); `unit` is the full unit for the
/// `.dwo` file. The writer adds the DWO ID and the address table's base. Both DIEs are in
/// `dies`.
pub struct SplitUnit {
    pub dies: Dies,
    pub skeleton: DieId,
    pub unit: DieId,
    pub ranges: Option<Vec<(String, String)>>,
}

fn str_repr(text: impl AsRef<[u8]>) -> String {
    crate::bytes::python_repr(text.as_ref(), false)
}

/// Python's `repr()` of an attribute value (die.py's dataclasses).
fn value_repr(dies: &Dies, value: &Value) -> String {
    match value {
        Value::Constant { value, form } => format!(
            "Constant(value={value}, form={})",
            form.map_or("None".to_string(), str_repr)
        ),
        Value::Block(bytes) => format!("Block(value={})", crate::bytes::python_repr(bytes, true)),
        Value::String(bytes) => format!("String(value={})", crate::bytes::python_repr(bytes, true)),
        Value::Flag => "Flag()".to_string(),
        Value::Address(symbol) => format!("Address(symbol={})", str_repr(symbol)),
        Value::Length { end, begin } => {
            format!("Length(end={}, begin={})", str_repr(end), str_repr(begin))
        }
        Value::SectionOffset(label) => format!("SectionOffset(label={})", str_repr(label)),
        Value::Expression(parts) => {
            let items: Vec<String> = parts
                .iter()
                .map(|part| match part {
                    Part::Bytes(bytes) => crate::bytes::python_repr(bytes, true),
                    Part::AddressOperation(symbol) => {
                        format!("AddressOperation(symbol={})", str_repr(symbol))
                    }
                    Part::ConstantOperation(directive) => {
                        format!("ConstantOperation(directive={})", str_repr(directive))
                    }
                })
                .collect();
            let tuple = if items.len() == 1 {
                format!("({},)", items[0])
            } else {
                format!("({})", items.join(", "))
            };
            format!("Expression(parts={tuple})")
        }
        Value::Reference(die) => format!("ref {}", dies.dies[*die].tag),
    }
}

/// The DWO ID of a split unit: a hash of its DIEs, as LLVM's is, so that a skeleton and its
/// full unit match and units differ.
pub fn dwo_id(dies: &Dies, die: DieId) -> u64 {
    fn text(dies: &Dies, die: DieId, parts: &mut String) {
        let data = &dies.dies[die];
        write!(parts, "<{}", data.tag).unwrap();
        for (attribute, value) in &data.attributes {
            write!(parts, " {attribute}={}", value_repr(dies, value)).unwrap();
        }
        for &child in &data.children {
            text(dies, child, parts);
        }
        parts.push('>');
    }
    let mut parts = String::new();
    text(dies, die, &mut parts);
    let digest = super::md5::md5(parts.as_bytes());
    u64::from_le_bytes(digest[..8].try_into().expect("eight bytes"))
}

fn add_after(dies: &mut Dies, die: DieId, anchor: u32, attribute: u32, value: Value) {
    let attributes = &mut dies.dies[die].attributes;
    match attributes.iter().position(|(name, _)| *name == anchor) {
        Some(position) => attributes.insert(position + 1, (attribute, value)),
        None => attributes.insert(0, (attribute, value)),
    }
}

/// Write the skeletons of `units` with the address table and their full units into the `.dwo`
/// sections, all into `out`. A skeleton's `DW_AT_ranges` value must be the `SectionOffset` of
/// the label `ranges_label(index)`.
pub fn write_split_units(
    out: &mut ByteString,
    units: &mut [SplitUnit],
    version: i128,
    target: &dyn DebugTarget,
) {
    let ids: Vec<u64> = units
        .iter()
        .map(|unit| dwo_id(&unit.dies, unit.unit))
        .collect();
    let addr_base = target.private_label("addr_table_base0");
    let dwo_name = if version >= 5 {
        AT.get("dwo_name")
    } else {
        AT.get("GNU_dwo_name")
    };
    for (unit, &number) in units.iter_mut().zip(&ids) {
        if version < 5 {
            for die in [unit.skeleton, unit.unit] {
                add_after(
                    &mut unit.dies,
                    die,
                    dwo_name,
                    AT.get("GNU_dwo_id"),
                    Value::constant_form(i128::from(number), "data8"),
                );
            }
        }
        let base = if version >= 5 {
            AT.get("addr_base")
        } else {
            AT.get("GNU_addr_base")
        };
        unit.dies
            .add(unit.skeleton, base, Value::SectionOffset(addr_base.clone()));
    }

    let mut split = Writer::new(target, version, true);
    for (index, unit) in units.iter_mut().enumerate() {
        split.layout(index, &mut unit.dies, unit.unit, header_size(version, true));
    }
    let mut skeleton = Writer::new(target, version, false);
    skeleton.skeleton_string_indexes = version >= 5;
    // Per skeleton, the label of its string offsets and its strings by index.
    let mut string_offsets: Vec<(String, IndexedStrings)> = Vec::new();
    for (index, unit) in units.iter_mut().enumerate() {
        if version >= 5 {
            let base = target.private_label(&format!("str_offsets_base{index}"));
            add_after(
                &mut unit.dies,
                unit.skeleton,
                AT.get("stmt_list"),
                AT.get("str_offsets_base"),
                Value::SectionOffset(base.clone()),
            );
            skeleton.indexed_strings = IndexedStrings::default();
            skeleton.layout(
                index,
                &mut unit.dies,
                unit.skeleton,
                header_size(version, true),
            );
            string_offsets.push((base, std::mem::take(&mut skeleton.indexed_strings)));
            continue;
        }
        skeleton.layout(
            index,
            &mut unit.dies,
            unit.skeleton,
            header_size(version, true),
        );
    }
    skeleton.abbreviation_table("debug_abbrev");
    writeln!(skeleton.out, "{}", target.section("debug_info")).unwrap();
    for (index, (unit, &number)) in units.iter().zip(&ids).enumerate() {
        if version >= 5 {
            skeleton.indexed_strings = std::mem::take(&mut string_offsets[index].1);
        }
        skeleton.unit(index, &unit.dies, unit.skeleton, "skeleton", Some(number));
        if version >= 5 {
            string_offsets[index].1 = std::mem::take(&mut skeleton.indexed_strings);
        }
    }
    let ranges: Vec<_> = units.iter().map(|unit| unit.ranges.as_ref()).collect();
    write_ranges_of(&mut skeleton, &ranges);
    if !string_offsets.is_empty() {
        writeln!(skeleton.out, "{}", target.section("debug_str_offsets")).unwrap();
        for (base, strings) in &string_offsets {
            write_string_offsets_header(&mut skeleton, strings.values.len());
            writeln!(skeleton.out, "{base}:").unwrap();
            for value in &strings.values {
                let label = skeleton.string_label(value);
                let line = target.section_offset(&label, "debug_str");
                skeleton.line(&line, "");
            }
        }
    }
    skeleton.string_table();
    out.push_bytes(&skeleton.out);

    write_string_offsets(&mut split);
    split.abbreviation_table("debug_abbrev.dwo");
    writeln!(split.out, "{}", target.section("debug_info.dwo")).unwrap();
    for (index, (unit, &number)) in units.iter().zip(&ids).enumerate() {
        split.unit(index, &unit.dies, unit.unit, "split_compile", Some(number));
    }
    write_address_table(&mut split, &addr_base);
    out.push_bytes(&split.out);
}

fn write_string_offsets_header(writer: &mut Writer<'_>, count: usize) {
    writer.line(
        format!(".long\t{}", 4 + 4 * count),
        "Length of String Offsets Set",
    );
    writer.line(".short\t5", "Version");
    writer.line(".short\t0", "Padding");
}

/// `.debug_str.dwo` and its offsets by index, plain numbers in the `.dwo` file. Version 5's
/// offsets have a header, which a split unit's implicit `DW_AT_str_offsets_base` skips.
fn write_string_offsets(writer: &mut Writer<'_>) {
    let target = writer.target;
    let strings = writer.indexed_strings.values.clone();
    writeln!(writer.out, "{}", target.section("debug_str_offsets.dwo")).unwrap();
    if writer.version >= 5 {
        write_string_offsets_header(writer, strings.len());
    }
    let mut offset = 0;
    for value in &strings {
        writer.line(format!(".long\t{offset}"), "");
        offset += value.len() + 1;
    }
    writeln!(writer.out, "{}", target.section("debug_str.dwo")).unwrap();
    for value in &strings {
        writer.line(format!(".asciz\t{}", asm_string(value)), value);
    }
}

/// `.debug_addr`, in the object: the split units' addresses, which the linker relocates.
/// Version 4 (the GNU extension) has no header.
fn write_address_table(writer: &mut Writer<'_>, base: &str) {
    let target = writer.target;
    writeln!(writer.out, "{}", target.section("debug_addr")).unwrap();
    let addresses = writer.addresses.clone();
    if writer.version >= 5 {
        let start = target.private_label("debug_addr_start0");
        let end = target.private_label("debug_addr_end0");
        writer.line(format!(".long\t{end}-{start}"), "Length of contribution");
        writeln!(writer.out, "{start}:").unwrap();
        writer.line(".short\t5", "DWARF version number");
        writer.line(format!(".byte\t{}", target.address_size()), "Address size");
        writer.line(".byte\t0", "Segment selector size");
        writeln!(writer.out, "{base}:").unwrap();
        for directive in &addresses {
            writer.line(directive, "");
        }
        writeln!(writer.out, "{end}:").unwrap();
    } else {
        writeln!(writer.out, "{base}:").unwrap();
        for directive in &addresses {
            writer.line(directive, "");
        }
    }
}

fn write_ranges_of(writer: &mut Writer<'_>, units: &[Option<&Vec<(String, String)>>]) {
    if units.iter().any(Option::is_some) {
        if writer.version >= 5 {
            write_rnglists(writer, units);
        } else {
            write_ranges(writer, units);
        }
    }
}

fn write_ranges(writer: &mut Writer<'_>, units: &[Option<&Vec<(String, String)>>]) {
    let target = writer.target;
    writeln!(writer.out, "{}", target.section("debug_ranges")).unwrap();
    for (index, unit) in units.iter().enumerate() {
        let Some(ranges) = *unit else {
            continue;
        };
        writeln!(writer.out, "{}:", ranges_label(target, index)).unwrap();
        for (begin, end) in ranges {
            writer.line(target.address(begin.as_bytes()), "");
            writer.line(target.address(end.as_bytes()), "");
        }
        writer.line(target.address(b"0"), "");
        writer.line(target.address(b"0"), "");
    }
}

fn write_rnglists(writer: &mut Writer<'_>, units: &[Option<&Vec<(String, String)>>]) {
    let target = writer.target;
    let start = target.private_label("debug_list_header_start0");
    let end = target.private_label("debug_list_header_end0");
    writeln!(writer.out, "{}", target.section("debug_rnglists")).unwrap();
    writer.line(format!(".long\t{end}-{start}"), "Length");
    writeln!(writer.out, "{start}:").unwrap();
    writer.line(".short\t5", "Version");
    writer.line(format!(".byte\t{}", target.address_size()), "Address size");
    writer.line(".byte\t0", "Segment selector size");
    writer.line(".long\t0", "Offset entry count");
    for (index, unit) in units.iter().enumerate() {
        let Some(ranges) = *unit else {
            continue;
        };
        writeln!(writer.out, "{}:", ranges_label(target, index)).unwrap();
        for (begin, finish) in ranges {
            writer.line(
                format!(".byte\t{}", RLE.get("start_end")),
                "DW_RLE_start_end",
            );
            writer.line(target.address(begin.as_bytes()), "");
            writer.line(target.address(finish.as_bytes()), "");
        }
        writer.line(
            format!(".byte\t{}", RLE.get("end_of_list")),
            "DW_RLE_end_of_list",
        );
    }
    writeln!(writer.out, "{end}:").unwrap();
}
