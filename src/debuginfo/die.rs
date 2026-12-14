//! The DIE tree the builder makes and the writer encodes (Python `debuginfo/die.py`).
//!
//! A [`Die`] is a tag, its attributes in order, and its children, kept in a [`Dies`] arena. An
//! attribute value says what it is, not how it is encoded; the writer picks the form:
//!
//! - `Constant`: an integer, data1 to data8 by size, or `udata`/`sdata` when the attribute
//!   asks for one (`form`); at most 64 bits wide;
//! - `Block`: bytes (`block1`), such as an integer of more than 64 bits;
//! - `String`: bytes in `.debug_str`;
//! - `Flag`: present;
//! - `Reference`: another DIE of the same unit (`ref4`);
//! - `Address`: an assembly expression of a code or data address (`addr`);
//! - `Length`: the difference of two labels, as `high_pc` (`data4`);
//! - `SectionOffset`: a label in another debug section (`sec_offset`);
//! - `Expression`: a DWARF expression, bytes and operations on addresses (`exprloc`).
//!
//! With split DWARF the writer turns strings and addresses into indexes of
//! `.debug_str_offsets.dwo` and `.debug_addr` (emit.rs); the tree is the same.

pub type DieId = usize;

/// A part of a DWARF expression.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Part {
    Bytes(Vec<u8>),
    /// `DW_OP_addr symbol`; with split DWARF `DW_OP_addrx` (`DW_OP_GNU_addr_index` in version
    /// 4) of its `.debug_addr` entry.
    AddressOperation(crate::bytes::ByteString),
    /// `DW_OP_const8u` of an address-sized value the assembler fills in, such as
    /// `.quad x@DTPOFF` (the directive); with split DWARF `DW_OP_GNU_const_index` of its
    /// `.debug_addr` entry, as llc writes.
    ConstantOperation(crate::bytes::ByteString),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Value {
    /// An integer; `form` names the form ("udata", "sdata", "data1", ...) when the attribute
    /// needs that one, None picks the smallest fixed size.
    Constant {
        value: i128,
        form: Option<&'static str>,
    },
    /// At most 255 bytes, an integer's in the target's byte order.
    Block(Vec<u8>),
    String(Vec<u8>),
    Flag,
    /// The address of `symbol`, an assembly expression such as `f` or `.Lfunc_begin0`.
    Address(crate::bytes::ByteString),
    /// `end - begin`, two labels of one section.
    Length {
        end: String,
        begin: String,
    },
    /// The offset of a label in its debug section.
    SectionOffset(String),
    Expression(Vec<Part>),
    Reference(DieId),
}

impl Value {
    pub fn constant(value: i128) -> Self {
        Self::Constant { value, form: None }
    }
    pub fn constant_form(value: i128, form: &'static str) -> Self {
        Self::Constant {
            value,
            form: Some(form),
        }
    }
}

#[derive(Debug)]
pub struct Die {
    pub tag: u32,
    pub attributes: Vec<(u32, Value)>,
    pub children: Vec<DieId>,
    pub parent: Option<DieId>,
    /// The offset from the unit's start, which the writer sets.
    pub offset: i64,
}

/// The DIEs of a module's units.
#[derive(Debug, Default)]
pub struct Dies {
    pub dies: Vec<Die>,
}

impl Dies {
    pub fn new_die(&mut self, tag: u32, parent: Option<DieId>) -> DieId {
        self.dies.push(Die {
            tag,
            attributes: Vec::new(),
            children: Vec::new(),
            parent,
            offset: -1,
        });
        self.dies.len() - 1
    }
    pub fn child(&mut self, parent: DieId, tag: u32) -> DieId {
        let die = self.new_die(tag, Some(parent));
        self.dies[parent].children.push(die);
        die
    }
    pub fn add(&mut self, die: DieId, attribute: u32, value: Value) {
        self.dies[die].attributes.push((attribute, value));
    }
    pub fn get(&self, die: DieId, attribute: u32) -> Option<&Value> {
        self.dies[die]
            .attributes
            .iter()
            .find(|(name, _)| *name == attribute)
            .map(|(_, value)| value)
    }
}
