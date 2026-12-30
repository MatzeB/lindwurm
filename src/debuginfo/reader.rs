//! Read the DWARF of an ELF relocatable object: for tests, the dumper and the verifier
//! (Python `debuginfo/reader.py`).
//!
//! [`read_object`] reads the sections, symbols and `RELA` relocations of an x86-64 ELF object
//! and applies the relocations of the debug sections, so that offsets into other debug
//! sections become plain numbers and addresses keep the section and offset they point to.
//! [`read_units`] parses `.debug_info` with `.debug_abbrev`, and [`read_line_files`] the file
//! table of `.debug_line`.
//!
//! Python decompresses `SHF_COMPRESSED` sections (zlib, zstd); this port has no zlib and
//! reports them as an error: `--dwarf-dump` asks the assembler for uncompressed sections.
use super::dwarf::{AT, FORM, UT};
use crate::bytes::ByteString;
use crate::hash::HashMap;

const SHT_SYMTAB: u32 = 2;
const SHT_RELA: u32 = 4;
const SHT_NOBITS: u32 = 8;
const SHF_COMPRESSED: u64 = 0x800;
const R_X86_64_64: u64 = 1;
const R_X86_64_32: u64 = 10;
const R_X86_64_DTPOFF64: u64 = 17;
const R_X86_64_DTPOFF32: u64 = 21;

/// Input the reader cannot make sense of.
#[derive(Debug, Clone)]
pub struct DwarfError(pub String);

type Result<T> = std::result::Result<T, DwarfError>;

fn fail<T>(message: impl Into<String>) -> Result<T> {
    Err(DwarfError(message.into()))
}

#[derive(Clone, Debug)]
pub struct Symbol {
    pub name: ByteString,
    pub value: u64,
    pub size: u64,
    pub section: Option<ByteString>,
    pub kind: u8,
}

/// What a relocated address points to: a section and an offset in it, and for TLS offsets
/// the symbol.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Target {
    pub section: ByteString,
    pub offset: i128,
    pub tls: Option<ByteString>,
    /// For a symbol of another object, its name; the offset is from it.
    pub external: Option<ByteString>,
}

#[derive(Default)]
pub struct ElfObject {
    pub sections: HashMap<ByteString, Vec<u8>>,
    pub symbols: Vec<Symbol>,
    /// Per section, the relocated places that point into code or data.
    pub targets: HashMap<ByteString, HashMap<u64, Target>>,
    /// The debug sections that have relocations at all.
    pub relocated: Vec<ByteString>,
}

impl ElfObject {
    pub fn section(&self, name: impl AsRef<[u8]>) -> &[u8] {
        self.sections.get(name.as_ref()).map_or(&[], Vec::as_slice)
    }

    pub fn targets_of(&self, name: impl AsRef<[u8]>) -> Option<&HashMap<u64, Target>> {
        self.targets.get(name.as_ref())
    }

    pub fn target_at(&self, section: impl AsRef<[u8]>, place: u64) -> Option<&Target> {
        self.targets.get(section.as_ref())?.get(&place)
    }

    /// `f`, `f+4` or `.text+0x10` for an address.
    pub fn describe(&self, target: &Target) -> ByteString {
        if let Some(tls) = &target.tls {
            return crate::bformat!("{}@dtpoff", tls);
        }
        if let Some(external) = &target.external {
            return if target.offset == 0 {
                external.clone()
            } else {
                crate::bformat!("{}{}", external, format!("{:+}", target.offset))
            };
        }
        // Python's max() keeps the first of equal values.
        let mut best: Option<&Symbol> = None;
        for symbol in &self.symbols {
            if symbol.section.as_ref() == Some(&target.section)
                && !symbol.name.is_empty()
                && symbol.kind != 3
                && i128::from(symbol.value) <= target.offset
                && target.offset < i128::from(symbol.value) + i128::from(symbol.size.max(1))
                && best.is_none_or(|b| symbol.value > b.value)
            {
                best = Some(symbol);
            }
        }
        let Some(best) = best else {
            return crate::bformat!("{}+0x{}", &target.section, format!("{:x}", target.offset));
        };
        let delta = target.offset - i128::from(best.value);
        if delta == 0 {
            best.name.clone()
        } else {
            crate::bformat!("{}+{}", &best.name, delta)
        }
    }

    /// The function whose end `target` is, if any.
    pub fn function_end(&self, target: &Target) -> Option<ByteString> {
        self.symbols
            .iter()
            .find(|symbol| {
                symbol.section.as_ref() == Some(&target.section)
                    && symbol.kind == 2
                    && symbol.size != 0
                    && i128::from(symbol.value + symbol.size) == target.offset
            })
            .map(|symbol| symbol.name.clone())
    }
}

fn read(data: &[u8], offset: usize, size: usize) -> Result<u64> {
    let bytes = data
        .get(offset..offset + size)
        .ok_or_else(|| DwarfError("read past the end of the object".into()))?;
    Ok(bytes
        .iter()
        .rev()
        .fold(0u64, |value, &byte| (value << 8) | u64::from(byte)))
}

fn write(data: &mut [u8], offset: usize, size: usize, value: u64) -> Result<()> {
    let place = data
        .get_mut(offset..offset + size)
        .ok_or_else(|| DwarfError("relocation past the end of a section".into()))?;
    for (index, byte) in place.iter_mut().enumerate() {
        *byte = (value >> (8 * index)) as u8;
    }
    Ok(())
}

fn name_at(data: &[u8], table: usize, offset: usize) -> ByteString {
    let start = table + offset;
    let end = data[start.min(data.len())..]
        .iter()
        .position(|&b| b == 0)
        .map_or(data.len(), |n| start + n);
    data[start.min(end)..end].into()
}

struct Header {
    name: usize,
    kind: u32,
    flags: u64,
    offset: usize,
    size: usize,
    link: usize,
    info: usize,
    entsize: usize,
}

pub fn read_object(data: &[u8]) -> Result<ElfObject> {
    if data.len() < 0x40 || &data[..4] != b"\x7fELF" || data[4] != 2 || data[5] != 1 {
        return fail("not a little-endian ELF64 object");
    }
    let machine = read(data, 0x12, 2)?;
    if machine != 62 {
        // EM_X86_64
        return fail(format!("unsupported ELF machine {machine}"));
    }
    let shoff = read(data, 0x28, 8)? as usize;
    let shentsize = read(data, 0x3A, 2)? as usize;
    let shnum = read(data, 0x3C, 2)? as usize;
    let shstrndx = read(data, 0x3E, 2)? as usize;
    let mut headers = Vec::new();
    for index in 0..shnum {
        let at = shoff + index * shentsize;
        headers.push(Header {
            name: read(data, at, 4)? as usize,
            kind: read(data, at + 4, 4)? as u32,
            flags: read(data, at + 8, 8)?,
            offset: read(data, at + 24, 8)? as usize,
            size: read(data, at + 32, 8)? as usize,
            link: read(data, at + 40, 4)? as usize,
            info: read(data, at + 44, 4)? as usize,
            entsize: read(data, at + 56, 8)? as usize,
        });
    }
    let names_offset = headers
        .get(shstrndx)
        .ok_or_else(|| DwarfError("no section name table".into()))?
        .offset;
    // Comdat sections share a name, such as `.data`: those after the first are told apart by their
    // index.
    let mut section_names: Vec<ByteString> = Vec::with_capacity(headers.len());
    for (index, header) in headers.iter().enumerate() {
        let name = name_at(data, names_offset, header.name);
        let name = if section_names.contains(&name) {
            crate::bformat!("{}#{}", name, index)
        } else {
            name
        };
        section_names.push(name);
    }
    let mut raw: HashMap<ByteString, Vec<u8>> = HashMap::default();
    for (name, header) in section_names.iter().zip(&headers) {
        let contents = if header.kind == SHT_NOBITS {
            vec![0; header.size]
        } else if header.flags & SHF_COMPRESSED != 0 {
            return fail(format!(
                "{} is compressed, which the Rust reader does not read",
                name.escaped()
            ));
        } else {
            data.get(header.offset..header.offset + header.size)
                .ok_or_else(|| DwarfError(format!("{} lies outside the object", name.escaped())))?
                .to_vec()
        };
        raw.insert(name.clone(), contents);
    }
    let mut obj = ElfObject::default();
    let mut symbols = Vec::new();
    for header in &headers {
        if header.kind != SHT_SYMTAB {
            continue;
        }
        let strings = headers[header.link].offset;
        let step = if header.entsize == 0 {
            24
        } else {
            header.entsize
        };
        for offset in (header.offset..header.offset + header.size).step_by(step) {
            let name = read(data, offset, 4)? as usize;
            let info = read(data, offset + 4, 1)? as u8;
            let shndx = read(data, offset + 6, 2)? as usize;
            let value = read(data, offset + 8, 8)?;
            let size = read(data, offset + 16, 8)?;
            let section =
                (0 < shndx && shndx < section_names.len()).then(|| section_names[shndx].clone());
            let kind = info & 0xF;
            let mut symbol_name = if name != 0 {
                name_at(data, strings, name)
            } else {
                ByteString::new()
            };
            if kind == 3
                && let Some(section) = &section
            {
                symbol_name = section.clone();
            }
            symbols.push(Symbol {
                name: symbol_name,
                value,
                size,
                section,
                kind,
            });
        }
    }
    for header in &headers {
        if header.kind != SHT_RELA {
            continue;
        }
        let target_section = &section_names[header.info];
        if !target_section.starts_with(b".debug") {
            continue;
        }
        let contents = raw.get_mut(target_section).unwrap();
        if header.size != 0 && !obj.relocated.contains(target_section) {
            obj.relocated.push(target_section.clone());
        }
        let places = obj.targets.entry(target_section.clone()).or_default();
        let step = if header.entsize == 0 {
            24
        } else {
            header.entsize
        };
        for offset in (header.offset..header.offset + header.size).step_by(step) {
            let place = read(data, offset, 8)?;
            let info = read(data, offset + 8, 8)?;
            let addend = read(data, offset + 16, 8)? as i64;
            let symbol = symbols
                .get((info >> 32) as usize)
                .ok_or_else(|| DwarfError("relocation of no symbol".into()))?;
            let kind = info & 0xFFFF_FFFF;
            let value = i128::from(symbol.value) + i128::from(addend);
            let at = place as usize;
            match kind {
                R_X86_64_64 => write(contents, at, 8, value as u64)?,
                R_X86_64_32 => write(contents, at, 4, value as u64)?,
                R_X86_64_DTPOFF64 | R_X86_64_DTPOFF32 => {
                    write(
                        contents,
                        at,
                        if kind == R_X86_64_DTPOFF64 { 8 } else { 4 },
                        0,
                    )?;
                    places.insert(
                        place,
                        Target {
                            section: symbol.section.clone().unwrap_or_default(),
                            offset: value,
                            tls: Some(symbol.name.clone()),
                            external: None,
                        },
                    );
                    continue;
                }
                _ => {
                    return fail(format!(
                        "unexpected relocation type {kind} in {}",
                        target_section.escaped()
                    ));
                }
            }
            match &symbol.section {
                None => {
                    places.insert(
                        place,
                        Target {
                            section: ByteString::default(),
                            offset: i128::from(addend),
                            tls: None,
                            external: Some(symbol.name.clone()),
                        },
                    );
                }
                Some(section) if !section.starts_with(b".debug") => {
                    places.insert(
                        place,
                        Target {
                            section: section.clone(),
                            offset: value,
                            tls: None,
                            external: None,
                        },
                    );
                }
                Some(_) => {}
            }
        }
    }
    obj.symbols = symbols;
    obj.sections = raw;
    Ok(obj)
}

pub struct Cursor<'a> {
    pub data: &'a [u8],
    pub position: usize,
}

impl<'a> Cursor<'a> {
    pub fn new(data: &'a [u8], position: usize) -> Self {
        Self { data, position }
    }

    pub fn fixed(&mut self, size: usize) -> Result<u64> {
        if self.position + size > self.data.len() {
            return fail("read past the end of a section");
        }
        let value = read(self.data, self.position, size)?;
        self.position += size;
        Ok(value)
    }

    pub fn uleb(&mut self) -> Result<u128> {
        let (mut result, mut shift) = (0u128, 0u32);
        loop {
            let byte = self.fixed(1)? as u128;
            if shift < 128 {
                result |= (byte & 0x7F) << shift;
            }
            shift += 7;
            if byte & 0x80 == 0 {
                return Ok(result);
            }
        }
    }

    pub fn sleb(&mut self) -> Result<i128> {
        let (mut result, mut shift) = (0i128, 0u32);
        loop {
            let byte = self.fixed(1)? as i128;
            if shift < 127 {
                result |= (byte & 0x7F) << shift;
            }
            shift += 7;
            if byte & 0x80 == 0 {
                if byte & 0x40 != 0 && shift < 128 {
                    result -= 1i128 << shift;
                }
                return Ok(result);
            }
        }
    }

    pub fn cstring(&mut self) -> Result<&'a [u8]> {
        let rest = self.data.get(self.position..).unwrap_or_default();
        let Some(end) = rest.iter().position(|&b| b == 0) else {
            return fail("unterminated string");
        };
        let value = &rest[..end];
        self.position += end + 1;
        Ok(value)
    }

    pub fn take(&mut self, size: usize) -> Result<&'a [u8]> {
        if self.position + size > self.data.len() {
            return fail("read past the end of a section");
        }
        let value = &self.data[self.position..self.position + size];
        self.position += size;
        Ok(value)
    }
}

pub struct Abbreviation {
    pub tag: u32,
    pub children: bool,
    pub attributes: Vec<(u32, u32, Option<i128>)>,
}

/// An attribute's value: an integer, bytes (a string, a block), or a Target for an address.
#[derive(Clone, Debug)]
pub enum AttributeValue {
    Integer(i128),
    Bytes(Vec<u8>),
    Target(Target),
}

impl AttributeValue {
    pub fn integer(&self) -> Option<i128> {
        match self {
            Self::Integer(value) => Some(*value),
            _ => None,
        }
    }
}

#[derive(Clone, Debug)]
pub struct Attribute {
    pub name: u32,
    pub form: u32,
    pub value: AttributeValue,
    /// Where the value is in .debug_info, for relocated addresses.
    pub offset: usize,
}

pub type DieIndex = usize;

pub struct Die {
    pub offset: usize,
    pub tag: u32,
    pub attributes: Vec<Attribute>,
    pub children: Vec<DieIndex>,
    pub has_children: bool,
}

impl Die {
    pub fn get(&self, name: u32) -> Option<&Attribute> {
        self.attributes.iter().find(|a| a.name == name)
    }
}

pub struct Unit {
    pub offset: usize,
    pub version: u32,
    pub address_size: usize,
    /// The unit's DIEs; the first is its top DIE.
    pub dies: Vec<Die>,
    /// The DIE at each offset from the unit's start.
    pub by_offset: HashMap<usize, DieIndex>,
    /// The structural problems found reading.
    pub problems: Vec<String>,
    /// Split DWARF: a full unit of `.debug_info.dwo`, the DWO ID of it or of a skeleton, and
    /// a full unit's skeleton (its index in the units read).
    pub split: bool,
    pub dwo_id: Option<u64>,
    pub skeleton: Option<usize>,
}

impl Unit {
    pub fn root(&self) -> &Die {
        &self.dies[0]
    }
    pub fn at(&self, offset: i128) -> Option<&Die> {
        let offset = usize::try_from(offset).ok()?;
        self.by_offset.get(&offset).map(|&index| &self.dies[index])
    }
}

pub fn read_abbreviations(data: &[u8], offset: usize) -> Result<HashMap<u128, Abbreviation>> {
    let mut cursor = Cursor::new(data, offset);
    let mut table = HashMap::default();
    loop {
        let code = cursor.uleb()?;
        if code == 0 {
            return Ok(table);
        }
        let tag = cursor.uleb()? as u32;
        let children = cursor.fixed(1)? != 0;
        let mut attributes = Vec::new();
        loop {
            let name = cursor.uleb()? as u32;
            let form = cursor.uleb()? as u32;
            if name == 0 && form == 0 {
                break;
            }
            let implicit = if form == FORM.get("implicit_const") {
                Some(cursor.sleb()?)
            } else {
                None
            };
            attributes.push((name, form, implicit));
        }
        if table.contains_key(&code) {
            return fail(format!("abbreviation code {code} defined twice"));
        }
        table.insert(
            code,
            Abbreviation {
                tag,
                children,
                attributes,
            },
        );
    }
}

fn form_is(form: u32, names: &[&str]) -> bool {
    names.iter().any(|name| FORM.get(name) == form)
}

fn form_value(
    cursor: &mut Cursor<'_>,
    form: u32,
    version: u32,
    address_size: usize,
    implicit: Option<i128>,
) -> Result<AttributeValue> {
    use AttributeValue::{Bytes, Integer};
    let fixed = |cursor: &mut Cursor<'_>, size| cursor.fixed(size).map(|v| Integer(i128::from(v)));
    if form == FORM.get("addr") {
        return fixed(cursor, address_size);
    }
    if form_is(form, &["data1", "ref1", "flag", "strx1", "addrx1"]) {
        return fixed(cursor, 1);
    }
    if form_is(form, &["data2", "ref2", "strx2", "addrx2"]) {
        return fixed(cursor, 2);
    }
    if form_is(form, &["strx3", "addrx3"]) {
        return fixed(cursor, 3);
    }
    if form_is(
        form,
        &[
            "data4",
            "ref4",
            "strp",
            "sec_offset",
            "line_strp",
            "strx4",
            "addrx4",
            "ref_sup4",
            "strp_sup",
        ],
    ) {
        return fixed(cursor, 4);
    }
    if form_is(form, &["data8", "ref8", "ref_sig8", "ref_sup8"]) {
        return fixed(cursor, 8);
    }
    if form == FORM.get("data16") {
        return Ok(Bytes(cursor.take(16)?.to_vec()));
    }
    if form == FORM.get("ref_addr") {
        return fixed(cursor, if version >= 3 { 4 } else { address_size });
    }
    if form == FORM.get("sdata") {
        return Ok(Integer(cursor.sleb()?));
    }
    if form_is(
        form,
        &[
            "udata",
            "ref_udata",
            "strx",
            "addrx",
            "GNU_str_index",
            "GNU_addr_index",
            "loclistx",
            "rnglistx",
        ],
    ) {
        return Ok(Integer(cursor.uleb()? as i128));
    }
    if form == FORM.get("string") {
        return Ok(Bytes(cursor.cstring()?.to_vec()));
    }
    if form_is(form, &["block", "exprloc"]) {
        let size = cursor.uleb()? as usize;
        return Ok(Bytes(cursor.take(size)?.to_vec()));
    }
    for (name, size) in [("block1", 1), ("block2", 2), ("block4", 4)] {
        if form == FORM.get(name) {
            let length = cursor.fixed(size)? as usize;
            return Ok(Bytes(cursor.take(length)?.to_vec()));
        }
    }
    if form == FORM.get("flag_present") {
        return Ok(Integer(1));
    }
    if form == FORM.get("implicit_const") {
        return Ok(Integer(implicit.expect("an implicit constant")));
    }
    if form == FORM.get("indirect") {
        let inner = cursor.uleb()? as u32;
        return form_value(cursor, inner, version, address_size, None);
    }
    fail(format!("unknown form 0x{form:x}"))
}

/// The units of `.debug_info`, then those of `.debug_info.dwo`, each linked to the skeleton
/// with its DWO ID.
pub fn read_units(obj: &ElfObject) -> Result<Vec<Unit>> {
    let mut units = read_section_units(obj, ".debug_info", ".debug_abbrev", false)?;
    let mut split = read_section_units(obj, ".debug_info.dwo", ".debug_abbrev.dwo", true)?;
    for unit in &mut split {
        // A later skeleton with the same DWO ID wins, as in Python's dict.
        unit.skeleton = unit.dwo_id.and_then(|id| {
            units
                .iter()
                .rposition(|skeleton| skeleton.dwo_id == Some(id))
        });
    }
    units.append(&mut split);
    Ok(units)
}

fn read_section_units(
    obj: &ElfObject,
    section: &str,
    abbrev_section: &str,
    split: bool,
) -> Result<Vec<Unit>> {
    let info = obj.section(section);
    let abbrev = obj.section(abbrev_section);
    let empty = HashMap::default();
    let targets = obj.targets_of(section).unwrap_or(&empty);
    let mut units = Vec::new();
    let mut offset = 0;
    while offset < info.len() {
        let mut cursor = Cursor::new(info, offset);
        let length = cursor.fixed(4)? as usize;
        if length >= 0xFFFF_FFF0 {
            return fail("64-bit DWARF is not supported");
        }
        let end = offset + 4 + length;
        let version = cursor.fixed(2)? as u32;
        let (address_size, abbrev_offset);
        let mut dwo_id = None;
        if version >= 5 {
            let unit_type = cursor.fixed(1)? as u32;
            address_size = cursor.fixed(1)? as usize;
            abbrev_offset = cursor.fixed(4)? as usize;
            if unit_type == UT.get("skeleton") || unit_type == UT.get("split_compile") {
                dwo_id = Some(cursor.fixed(8)?);
            }
        } else {
            abbrev_offset = cursor.fixed(4)? as usize;
            address_size = cursor.fixed(1)? as usize;
        }
        if !(2..=5).contains(&version) {
            return fail(format!("unit at 0x{offset:x} has version {version}"));
        }
        let abbreviations = read_abbreviations(abbrev, abbrev_offset)?;
        let mut unit = Unit {
            offset,
            version,
            address_size,
            dies: Vec::new(),
            by_offset: HashMap::default(),
            problems: Vec::new(),
            split,
            dwo_id,
            skeleton: None,
        };
        let mut stack: Vec<DieIndex> = Vec::new();
        let mut root = false;
        while cursor.position < end {
            let die_offset = cursor.position - offset;
            let code = cursor.uleb()?;
            if code == 0 {
                if stack.is_empty() {
                    unit.problems.push(format!(
                        "0x{die_offset:x}: null entry outside any children list"
                    ));
                    continue;
                }
                stack.pop();
                if stack.is_empty() {
                    break;
                }
                continue;
            }
            let Some(abbreviation) = abbreviations.get(&code) else {
                return fail(format!(
                    "0x{:x}: unknown abbreviation {code}",
                    offset + die_offset
                ));
            };
            let mut die = Die {
                offset: die_offset,
                tag: abbreviation.tag,
                attributes: Vec::new(),
                children: Vec::new(),
                has_children: abbreviation.children,
            };
            for &(name, form, implicit) in &abbreviation.attributes {
                let place = cursor.position;
                let mut value = form_value(&mut cursor, form, version, address_size, implicit)?;
                if let Some(target) = targets.get(&(place as u64)) {
                    value = AttributeValue::Target(target.clone());
                }
                die.attributes.push(Attribute {
                    name,
                    form,
                    value,
                    offset: place,
                });
            }
            let index = unit.dies.len();
            unit.dies.push(die);
            unit.by_offset.insert(die_offset, index);
            if let Some(&parent) = stack.last() {
                unit.dies[parent].children.push(index);
            } else if !root {
                root = true;
            } else {
                unit.problems
                    .push(format!("0x{die_offset:x}: a second top-level DIE"));
            }
            if abbreviation.children {
                stack.push(index);
            } else if stack.is_empty() {
                break;
            }
        }
        if !stack.is_empty() {
            unit.problems
                .push("children list without its terminating null entry".into());
        }
        if cursor.position != end {
            unit.problems.push(format!(
                "the unit's length says it ends at 0x{end:x}, its DIEs at 0x{:x}",
                cursor.position
            ));
        }
        if !root {
            return fail(format!("unit at 0x{offset:x} has no DIE"));
        }
        if unit.dwo_id.is_none() {
            // Version 4's GNU extension has it as an attribute.
            if let Some(attribute) = unit.root().get(AT.get("GNU_dwo_id"))
                && let AttributeValue::Integer(value) = attribute.value
            {
                unit.dwo_id = Some(value as u64);
            }
        }
        units.push(unit);
        offset = end;
    }
    Ok(units)
}

pub fn unit_base(unit: &Unit, name: u32) -> Option<i128> {
    unit.root().get(name)?.value.integer()
}

#[derive(Clone, Debug)]
pub struct LineFile {
    pub name: Vec<u8>,
    pub directory: Vec<u8>,
    pub md5: bool,
}

/// The file table of the line program at `offset`, indexed as `DW_AT_decl_file` indexes it:
/// from 0 in version 5, from 1 before (entry 0 is None then).
pub fn read_line_files(obj: &ElfObject, offset: usize) -> Result<Vec<Option<LineFile>>> {
    let data = obj.section(".debug_line");
    if offset >= data.len() {
        return fail(format!("no line table at 0x{offset:x}"));
    }
    let mut cursor = Cursor::new(data, offset);
    cursor.fixed(4)?;
    let version = cursor.fixed(2)?;
    if version >= 5 {
        cursor.fixed(1)?;
        cursor.fixed(1)?;
    }
    cursor.fixed(4)?; // header length
    cursor.fixed(1)?; // minimum instruction length
    if version >= 4 {
        cursor.fixed(1)?;
    }
    cursor.fixed(1)?;
    cursor.fixed(1)?;
    cursor.fixed(1)?;
    let opcode_base = cursor.fixed(1)?;
    for _ in 0..opcode_base.saturating_sub(1) {
        cursor.fixed(1)?;
    }
    let line_str = obj.section(".debug_line_str");
    let strings = obj.section(".debug_str");
    if version < 5 {
        let mut directories: Vec<Vec<u8>> = vec![Vec::new()];
        loop {
            let directory = cursor.cstring()?;
            if directory.is_empty() {
                break;
            }
            directories.push(directory.to_vec());
        }
        let mut files = vec![None];
        loop {
            let name = cursor.cstring()?;
            if name.is_empty() {
                break;
            }
            let index = cursor.uleb()? as usize;
            cursor.uleb()?;
            cursor.uleb()?;
            files.push(Some(LineFile {
                name: name.to_vec(),
                directory: directories.get(index).cloned().unwrap_or_default(),
                md5: false,
            }));
        }
        return Ok(files);
    }
    let entries = |cursor: &mut Cursor<'_>| -> Result<Vec<HashMap<u128, AttributeValue>>> {
        let count = cursor.fixed(1)?;
        let mut formats = Vec::new();
        for _ in 0..count {
            formats.push((cursor.uleb()?, cursor.uleb()? as u32));
        }
        let mut result = Vec::new();
        for _ in 0..cursor.uleb()? {
            let mut entry = HashMap::default();
            for &(content, form) in &formats {
                let value = if form == FORM.get("line_strp") {
                    let at = cursor.fixed(4)? as usize;
                    AttributeValue::Bytes(Cursor::new(line_str, at).cstring()?.to_vec())
                } else if form == FORM.get("strp") {
                    let at = cursor.fixed(4)? as usize;
                    AttributeValue::Bytes(Cursor::new(strings, at).cstring()?.to_vec())
                } else if form == FORM.get("string") {
                    AttributeValue::Bytes(cursor.cstring()?.to_vec())
                } else if form == FORM.get("udata") {
                    AttributeValue::Integer(cursor.uleb()? as i128)
                } else if form == FORM.get("data16") {
                    AttributeValue::Bytes(cursor.take(16)?.to_vec())
                } else if form_is(form, &["data1", "data2", "data4", "data8"]) {
                    let size = if form == FORM.get("data1") {
                        1
                    } else if form == FORM.get("data2") {
                        2
                    } else if form == FORM.get("data4") {
                        4
                    } else {
                        8
                    };
                    AttributeValue::Integer(i128::from(cursor.fixed(size)?))
                } else if form == FORM.get("block") {
                    let size = cursor.uleb()? as usize;
                    AttributeValue::Bytes(cursor.take(size)?.to_vec())
                } else {
                    return fail(format!("line table form 0x{form:x}"));
                };
                entry.insert(content, value);
            }
            result.push(entry);
        }
        Ok(result)
    };
    let bytes = |entry: &HashMap<u128, AttributeValue>, key| match entry.get(&key) {
        Some(AttributeValue::Bytes(bytes)) => bytes.clone(),
        _ => Vec::new(),
    };
    let directories: Vec<Vec<u8>> = entries(&mut cursor)?
        .iter()
        .map(|entry| bytes(entry, 1))
        .collect();
    let mut files = Vec::new();
    for entry in entries(&mut cursor)? {
        let index = entry.get(&2).and_then(AttributeValue::integer).unwrap_or(0) as usize;
        files.push(Some(LineFile {
            name: bytes(&entry, 1),
            directory: directories.get(index).cloned().unwrap_or_default(),
            md5: entry.contains_key(&5),
        }));
    }
    Ok(files)
}
