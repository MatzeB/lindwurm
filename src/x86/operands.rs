//! The values in the properties of x86 machine instructions (Python's `x86/operands.py`):
//! condition codes, addresses with their relocations, and the property values an instruction's
//! layout (`InstructionInfo::properties`) asks for.
use super::instructions::{AddressKind, PropField, PropKind};
use super::registers::{RegisterUnits, SubRegIndex};

/// An x86 condition code (Python's `CCODE`). Bit 0 negates; the low four bits are the hardware
/// condition; `FLOAT` and `FLOAT_PARITY` mark conditions on floating-point comparison flags.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct CondCode(pub u8);

impl CondCode {
    pub const NEGATED: u8 = 0x1;
    pub const FLOAT: u8 = 0x10;
    pub const FLOAT_PARITY: u8 = 0x20;
    pub const OVERFLOW: Self = Self(0x0);
    pub const BELOW: Self = Self(0x2);
    pub const EQUAL: Self = Self(0x4);
    pub const BELOW_EQUAL: Self = Self(0x6);
    pub const SIGN: Self = Self(0x8);
    pub const PARITY: Self = Self(0xA);
    pub const LESS: Self = Self(0xC);
    pub const LESS_EQUAL: Self = Self(0xE);
    pub const NOT_OVERFLOW: Self = Self(0x1);
    pub const ABOVE_EQUAL: Self = Self(0x3);
    pub const NOT_EQUAL: Self = Self(0x5);
    pub const ABOVE: Self = Self(0x7);
    pub const NOT_SIGN: Self = Self(0x9);
    pub const NOT_PARITY: Self = Self(0xB);
    pub const GREATER_EQUAL: Self = Self(0xD);
    pub const GREATER: Self = Self(0xF);

    /// The spelling in the text format (`$x.equal`) and the value, canonical names first;
    /// `carry` is an accepted alias of `below`.
    const NAMES: [(&'static str, u8); 34] = [
        ("overflow", 0x0),
        ("below", 0x2),
        ("equal", 0x4),
        ("below_equal", 0x6),
        ("sign", 0x8),
        ("parity", 0xA),
        ("less", 0xC),
        ("less_equal", 0xE),
        ("not_overflow", 0x1),
        ("above_equal", 0x3),
        ("not_equal", 0x5),
        ("above", 0x7),
        ("not_sign", 0x9),
        ("not_parity", 0xB),
        ("greater_equal", 0xD),
        ("greater", 0xF),
        ("negated", 0x1),
        ("float", 0x10),
        ("float_parity", 0x20),
        ("float_unordered_below", 0x12),
        ("float_unordered_below_equal", 0x16),
        ("float_unordered_equal", 0x14),
        ("float_unordered", 0x1A),
        ("float_above_equal", 0x13),
        ("float_above", 0x17),
        ("float_ordered_not_equal", 0x15),
        ("float_ordered", 0x1B),
        ("float_below", 0x32),
        ("float_below_equal", 0x36),
        ("float_equal", 0x34),
        ("float_unordered_above_equal", 0x33),
        ("float_unordered_above", 0x37),
        ("float_not_equal", 0x35),
        ("carry", 0x2),
    ];

    /// The canonical name; the first one listed for the value (as Python's Enum prints it).
    pub fn name(self) -> Option<&'static str> {
        Self::NAMES
            .iter()
            .find(|(_, v)| *v == self.0)
            .map(|(n, _)| *n)
    }
    pub fn from_name(name: &str) -> Option<Self> {
        Self::NAMES
            .iter()
            .find(|(n, _)| *n == name)
            .map(|(_, v)| Self(*v))
    }
    /// The condition that holds for swapped operands: `a < b` is `b > a` (not the negation).
    pub fn swapped(self) -> Option<Self> {
        let swapped = match self.0 {
            2 => 7,
            3 => 6,
            4 => 4,
            5 => 5,
            6 => 3,
            7 => 2,
            12 => 15,
            13 => 14,
            14 => 13,
            15 => 12,
            18 => 55,
            19 => 54,
            20 => 20,
            21 => 21,
            22 => 51,
            23 => 50,
            26 => 26,
            27 => 27,
            50 => 23,
            51 => 22,
            52 => 52,
            53 => 53,
            54 => 19,
            55 => 18,
            _ => return None,
        };
        Some(Self(swapped))
    }
    pub fn is_negated(self) -> bool {
        self.0 & Self::NEGATED != 0
    }
    /// The condition an instruction encodes: for a FLOAT_PARITY one, the part besides the parity
    /// flag.
    pub fn hardware(self) -> Self {
        Self(self.0 & 0xF)
    }
    pub fn needs_parity(self) -> bool {
        self.0 & Self::FLOAT_PARITY != 0
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Relocation {
    Absolute,
    RipRel,
    GotPcRel,
    StackAddress,
    Plt,
    TpOff,
    DtpOff,
    GotTpOff,
    TlsGd,
    TlsLd,
    Tlvp,
    TlsDesc,
}

impl Relocation {
    const NAMES: [(&'static str, Relocation); 12] = [
        ("ABSOLUTE", Self::Absolute),
        ("RIPREL", Self::RipRel),
        ("GOTPCREL", Self::GotPcRel),
        ("STACK_ADDRESS", Self::StackAddress),
        ("PLT", Self::Plt),
        ("TPOFF", Self::TpOff),
        ("DTPOFF", Self::DtpOff),
        ("GOTTPOFF", Self::GotTpOff),
        ("TLSGD", Self::TlsGd),
        ("TLSLD", Self::TlsLd),
        ("TLVP", Self::Tlvp),
        ("TLSDESC", Self::TlsDesc),
    ];
    pub fn name(self) -> &'static str {
        Self::NAMES
            .iter()
            .find(|(_, r)| *r == self)
            .expect("every relocation is listed")
            .0
    }
    pub fn from_name(name: &str) -> Option<Self> {
        Self::NAMES
            .iter()
            .find(|(n, _)| *n == name)
            .map(|(_, r)| *r)
    }
}

/// A segment override of an address: `%fs:` and friends.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Segment {
    Fs,
    Gs,
    Ss,
}

impl Segment {
    pub fn name(self) -> &'static str {
        match self {
            Self::Fs => "fs",
            Self::Gs => "gs",
            Self::Ss => "ss",
        }
    }
    pub fn from_name(name: &str) -> Option<Self> {
        match name {
            "fs" => Some(Self::Fs),
            "gs" => Some(Self::Gs),
            "ss" => Some(Self::Ss),
            _ => None,
        }
    }
}

/// What a constant address refers to besides its offset.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum AddressTarget {
    None,
    /// A global symbol (`@name`).
    Symbol(crate::bytes::ByteString),
    /// A frame slot of the function, by its name in `MIFunction::stack_objects`.
    FrameSlot(crate::bytes::ByteString),
    /// A jump table of the function, by its number.
    JumpTable(usize),
}

/// A symbol, relocation and offset (Python's `ConstantAddress`).
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct ConstantAddress {
    pub offset: i64,
    pub relocation: Relocation,
    pub target: AddressTarget,
}

impl ConstantAddress {
    pub fn offset(offset: i64) -> Self {
        Self {
            offset,
            relocation: Relocation::Absolute,
            target: AddressTarget::None,
        }
    }
}

/// An addressing mode (Python's `AddressProperties` and subclasses): `base` and `index` are
/// indices into the instruction's own operand list, or -1; `scale` is a power of two.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct AddressProps {
    pub kind: AddressKind,
    pub address: Option<ConstantAddress>,
    pub base: i32,
    pub index: i32,
    pub scale: u8,
    pub segment: Option<Segment>,
}

impl AddressProps {
    pub fn new(kind: AddressKind) -> Self {
        Self {
            kind,
            address: None,
            base: -1,
            index: -1,
            scale: 0,
            segment: None,
        }
    }
}

/// The value of one field of an instruction's properties.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum PropValue {
    Int(i128),
    /// An immediate that is the address of a symbol.
    Address(ConstantAddress),
    Mem(AddressProps),
    Cond(CondCode),
    Clobbers(RegisterUnits),
    /// The template of an inline assembly.
    Template(crate::bytes::ByteString),
    /// What the operands of an inline assembly template stand for.
    Asm(AsmOperands),
    /// The operands of a `TRAP_KEEP` folded into slots: the operand's position and the slot's name.
    TrapSlots(Vec<(usize, crate::bytes::ByteString)>),
    /// What a conditional move (CMOV16rr/32rr/64rr) keeps of the select it comes from, for the
    /// branch cmov conversion may make of it: the probabilities of the move taking its second
    /// source (the select's true value) and keeping its first. They follow the sources, not the
    /// condition.
    Probabilities(Hint<Option<Vec<u32>>>),
    /// Whether the select hint's probabilities are the select's own `!prof` weights.
    Profiled(Hint<bool>),
    /// Whether the select was `!unpredictable`: its condition follows no pattern a predictor
    /// learns, so the move stays one.
    Unpredictable(Hint<bool>),
}

/// A field that takes no part in equality (Python's `compare=False`): two values are always
/// equal.
#[derive(Clone, Copy, Debug, Default)]
pub struct Hint<T>(pub T);
impl<T> PartialEq for Hint<T> {
    fn eq(&self, _: &Self) -> bool {
        true
    }
}
impl<T> Eq for Hint<T> {}
impl<T> std::hash::Hash for Hint<T> {
    fn hash<H: std::hash::Hasher>(&self, _: &mut H) {}
}

/// What `$N` of an inline assembly template stands for.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum AsmOperandKind {
    /// A result of the operation, by its index.
    Result,
    /// A register operand, by its index.
    Operand,
    /// Memory, whose address a register operand holds.
    Memory,
    /// An immediate.
    Immediate,
    /// A flag output: an operand number, captured after the template into a register result.
    FlagOutput,
    /// An effective address, for `p` with the `:a` modifier, whose register operand holds it.
    Address,
    /// A symbol with an addend (the index), for an `i` operand that is an address.
    Symbol,
    /// An indirect destination of `callbr` (`!i`): the index is its edge's position in `outs`.
    Label,
}

impl AsmOperandKind {
    pub fn letter(self) -> char {
        match self {
            Self::Result => 'r',
            Self::Operand => 'o',
            Self::Memory => 'm',
            Self::Immediate => 'i',
            Self::FlagOutput => 'f',
            Self::Address => 'a',
            Self::Symbol => 's',
            Self::Label => 'l',
        }
    }
    pub fn from_letter(letter: char) -> Option<Self> {
        Some(match letter {
            'r' => Self::Result,
            'o' => Self::Operand,
            'm' => Self::Memory,
            'i' => Self::Immediate,
            'f' => Self::FlagOutput,
            'a' => Self::Address,
            's' => Self::Symbol,
            'l' => Self::Label,
            _ => return None,
        })
    }
}

/// One entry of [`AsmOperands`]: the index of a result or operand, or the immediate. Registers use
/// their MIR constraint for the default spelling. A mixed-width tie can name a narrower part than
/// the register allocation needs to preserve.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct AsmOperand {
    /// A register input whose spill can be read directly by the template.
    pub memory_allowed: bool,
    /// Tied memory entries share one address, including the base added by frame lowering.
    pub address: Option<std::sync::Arc<AddressProps>>,
    pub kind: AsmOperandKind,
    pub index: i64,
    /// The width of the value; 0 for a register, whose constraint has it.
    pub bits: u32,
    /// The condition a flag output captures.
    pub condition: Option<CondCode>,
    /// The symbol of a symbolic immediate.
    pub symbol: Option<crate::bytes::ByteString>,
    /// The part of the register `$N` prints, where it is not the constraint's.
    pub spelling: Option<SubRegIndex>,
}

impl AsmOperand {
    pub fn memory(bits: u32, address: AddressProps) -> Self {
        Self {
            address: Some(address.into()),
            ..Self::new(AsmOperandKind::Memory, -1, bits)
        }
    }

    pub fn new(kind: AsmOperandKind, index: i64, bits: u32) -> Self {
        Self {
            memory_allowed: false,
            address: None,
            kind,
            index,
            bits,
            condition: None,
            symbol: None,
            spelling: None,
        }
    }
    /// A result or an operand in a register.
    pub fn register(kind: AsmOperandKind, index: i64, spelling: Option<SubRegIndex>) -> Self {
        Self {
            spelling,
            ..Self::new(kind, index, 0)
        }
    }
    /// Whether the template names the register of a result or an operand itself.
    pub fn is_direct_register(&self) -> bool {
        matches!(self.kind, AsmOperandKind::Result | AsmOperandKind::Operand)
    }
    /// How MIR writes it: `r1`, `o2:32` with a spelling of its own, `m1:16`, `f0:8:4` for a flag output of condition 4, `s8:64:sym` for a
    /// symbol.
    pub fn text(&self) -> crate::bytes::ByteString {
        let key = format!("{}{}", self.kind.letter(), self.index);
        if self.memory_allowed {
            return format!("{key}:{}:m", self.bits).into();
        }
        if self.is_direct_register() {
            return match self.spelling {
                None => key.into(),
                part => format!("{key}:{}", crate::x86::inline_asm::gpr_part_bits(part)).into(),
            };
        }
        let text = format!("{key}:{}", self.bits);
        if let Some(condition) = self.condition {
            return format!("{text}:{}", condition.0).into();
        }
        if let Some(symbol) = &self.symbol {
            return crate::bformat!("{}:{}", text, symbol);
        }
        text.into()
    }
    /// Whether the entry names an operand of the operation by its index.
    pub fn names_operand(&self) -> bool {
        matches!(self.kind, AsmOperandKind::Operand | AsmOperandKind::Address)
    }
}

/// The template's operands in order, and the ties of inputs to outputs: an operand index and the
/// result it shares a register with.
#[derive(Clone, Debug, Default, PartialEq, Eq, Hash)]
pub struct AsmOperands {
    pub entries: Vec<AsmOperand>,
    pub ties: Vec<(i64, i64)>,
    /// The template is in Intel syntax (`inteldialect`; Python's
    /// `InlineAsmProperties.intel_dialect`), written `, intel` after the operands.
    pub intel_dialect: bool,
}

impl PropValue {
    /// A symbol's address becomes a number only at link time.
    pub fn immediate_number(&self) -> Option<i128> {
        match self {
            Self::Int(value) => Some(*value),
            Self::Address(_) => None,
            Self::Mem(_)
            | Self::Cond(_)
            | Self::Clobbers(_)
            | Self::Template(_)
            | Self::Asm(_)
            | Self::TrapSlots(_)
            | Self::Probabilities(_)
            | Self::Profiled(_)
            | Self::Unpredictable(_) => panic!("expected an immediate, got {self:?}"),
        }
    }

    /// Follow a change of the operand list (Python's `remap_operands` of the properties that name
    /// operands): `mapping` has the new number of each operand, none for one that is gone. `program`
    /// says that a template is the program of an x87 expression.
    pub fn remap_operands(&mut self, mapping: &[Option<usize>], program: bool) {
        let remap = |index: i64| match usize::try_from(index) {
            Ok(index) => mapping[index].expect("an operand the properties name stays") as i64,
            // No operand.
            Err(_) => index,
        };
        match self {
            Self::Mem(address) => {
                address.base = remap(address.base.into()) as i32;
                address.index = remap(address.index.into()) as i32;
            }
            Self::Asm(asm) => {
                for entry in &mut asm.entries {
                    if let Some(address) = &mut entry.address {
                        // Folded reloads keep frame readiness at the old input index.
                        entry.index = remap(entry.index);
                        let address = std::sync::Arc::make_mut(address);
                        address.base = remap(address.base.into()) as i32;
                        address.index = remap(address.index.into()) as i32;
                    } else if entry.names_operand() {
                        entry.index = remap(entry.index);
                    }
                }
                for (operand, _) in &mut asm.ties {
                    *operand = remap(*operand);
                }
            }
            Self::Template(text) if program => {
                let words: Vec<String> = text
                    .to_text()
                    .split_whitespace()
                    .map(|word| match word.split_once(':') {
                        Some((kind, index)) if !word.starts_with("fld") => {
                            let index = index.parse().expect("an operand number");
                            format!("{kind}:{}", remap(index))
                        }
                        _ => word.into(),
                    })
                    .collect();
                *text = words.join(" ").into();
            }
            _ => {}
        }
    }
    /// The default of a field of `kind`, as Python's dataclass makes it: zero, an address with
    /// no registers, the first condition code.
    pub fn default_for(kind: PropKind) -> Self {
        match kind {
            PropKind::Int | PropKind::IntOrAddress => Self::Int(0),
            PropKind::Address(kind) => Self::Mem(AddressProps::new(kind)),
            PropKind::ConstantAddress => Self::Address(ConstantAddress::offset(0)),
            PropKind::CondCode => Self::Cond(CondCode::OVERFLOW),
            PropKind::Clobbers => Self::Clobbers(RegisterUnits::EMPTY),
            PropKind::Template => Self::Template(String::new().into()),
            PropKind::Asm => Self::Asm(AsmOperands::default()),
            PropKind::TrapSlots => Self::TrapSlots(Vec::new()),
            PropKind::Probabilities => Self::Probabilities(Hint(None)),
            PropKind::Profiled => Self::Profiled(Hint(false)),
            PropKind::Unpredictable => Self::Unpredictable(Hint(false)),
        }
    }
    /// Whether the value is one a field of `kind` can hold.
    pub fn fits(&self, kind: PropKind) -> bool {
        match (self, kind) {
            (Self::Int(_), PropKind::Int | PropKind::IntOrAddress) => true,
            (Self::Address(_), PropKind::IntOrAddress | PropKind::ConstantAddress) => true,
            (Self::Mem(address), PropKind::Address(kind)) => address.kind == kind,
            (Self::Cond(_), PropKind::CondCode) => true,
            (Self::Clobbers(_), PropKind::Clobbers) => true,
            (Self::Template(_), PropKind::Template) => true,
            (Self::Asm(_), PropKind::Asm) => true,
            (Self::TrapSlots(_), PropKind::TrapSlots) => true,
            (Self::Probabilities(_), PropKind::Probabilities) => true,
            (Self::Profiled(_), PropKind::Profiled) => true,
            (Self::Unpredictable(_), PropKind::Unpredictable) => true,
            _ => false,
        }
    }
}

/// The default properties of an instruction: one value per field of its layout.
pub fn default_properties(layout: &[PropField]) -> Vec<PropValue> {
    layout
        .iter()
        .map(|field| PropValue::default_for(field.kind))
        .collect()
}

/// The select hints of a conditional move's properties (Python's `select_hints`): the
/// probabilities and whether they are profiled; None for an instruction without them.
pub fn select_hints(machine: &[PropValue]) -> Option<(&Option<Vec<u32>>, bool)> {
    let probabilities = machine.iter().find_map(|value| match value {
        PropValue::Probabilities(Hint(probabilities)) => Some(probabilities),
        _ => None,
    })?;
    let profiled = machine
        .iter()
        .any(|value| matches!(value, PropValue::Profiled(Hint(true))));
    Some((probabilities, profiled))
}

/// Whether a conditional move's select hints say its select was `!unpredictable`.
pub fn unpredictable(machine: &[PropValue]) -> bool {
    machine
        .iter()
        .any(|value| matches!(value, PropValue::Unpredictable(Hint(true))))
}

/// The `unpredictable` select hint of a conditional move to change; None for an instruction
/// without select hints.
pub fn unpredictable_mut(machine: &mut [PropValue]) -> Option<&mut bool> {
    machine.iter_mut().find_map(|value| match value {
        PropValue::Unpredictable(Hint(value)) => Some(value),
        _ => None,
    })
}

/// The select hints of a conditional move's properties to change; None for an instruction
/// without them.
pub fn select_hints_mut(machine: &mut [PropValue]) -> Option<(&mut Option<Vec<u32>>, &mut bool)> {
    let mut probabilities = None;
    let mut profiled = None;
    for value in machine {
        match value {
            PropValue::Probabilities(Hint(value)) => probabilities = Some(value),
            PropValue::Profiled(Hint(value)) => profiled = Some(value),
            _ => {}
        }
    }
    Some((probabilities?, profiled?))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::x86::instructions::*;

    #[test]
    fn condition_codes_have_python_names() {
        assert_eq!(CondCode::EQUAL.name(), Some("equal"));
        assert_eq!(CondCode::from_name("carry"), Some(CondCode::BELOW));
        assert_eq!(CondCode::BELOW.name(), Some("below"));
        assert_eq!(CondCode::from_name("float_not_equal"), Some(CondCode(0x35)));
        assert!(
            CondCode::NOT_EQUAL.is_negated() && CondCode::GREATER.hardware() == CondCode::GREATER
        );
        assert_eq!(CondCode(0x34).hardware(), CondCode::EQUAL);
        assert!(CondCode(0x34).needs_parity());
    }

    #[test]
    fn layouts_give_default_properties() {
        let layout = MOV32mi.info().properties();
        assert_eq!(layout.len(), 2);
        let values = default_properties(layout);
        assert!(
            values
                .iter()
                .zip(layout)
                .all(|(v, field)| v.fits(field.kind))
        );
        assert!(MOV32ri.info().properties() == [PropField::new(PropKind::IntOrAddress, "src")]);
        assert_eq!(
            CALL64pcrel32.info().properties(),
            [
                PropField::new(PropKind::ConstantAddress, "dst"),
                PropField::new(PropKind::Clobbers, "clobbers")
            ]
        );
        assert_eq!(RET64.info().properties(), []);
    }

    #[test]
    fn unpredictable_does_not_take_part_in_equality() {
        let plain = default_properties(CMOV64rr.info().properties());
        let mut hinted = plain.clone();
        *unpredictable_mut(&mut hinted).expect("select hints") = true;
        assert!(unpredictable(&hinted) && !unpredictable(&plain));
        assert_eq!(plain, hinted);
    }

    #[test]
    fn relocations_round_trip_names() {
        for (name, relocation) in Relocation::NAMES {
            assert_eq!(Relocation::from_name(name), Some(relocation));
            assert_eq!(relocation.name(), name);
        }
        assert_eq!(Segment::from_name("fs"), Some(Segment::Fs));
    }
}
