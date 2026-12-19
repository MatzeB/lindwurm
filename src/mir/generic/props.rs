//! Typed properties of generic operations.
//!
//! Every opcode names a record (`PropsKind`); `GenericProps` holds it. Records are generated
//! from Python's property dataclasses (`records.rs`) and convert to and from the
//! `name=value` attribute list of the text format with the same defaults and omission rules
//! as Python's generic printer.
use super::symbols::Symbol;
pub use super::symbols::*;
pub use crate::isel::alias_metadata::{SharedScopes, SharedTag};
use crate::mir::{DataValue, Type};
use num_bigint::BigInt;
use std::collections::BTreeMap;

/// LLVM instruction flag bits, in the bit order of Python's `FLAG_KEYWORDS`.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub struct Flags(pub u32);
impl Flags {
    pub const KEYWORDS: [(u32, &'static str); 14] = super::FLAG_KEYWORDS;
    pub fn contains(self, bits: u32) -> bool {
        self.0 & bits == bits
    }
    pub fn keyword_bit(keyword: &str) -> Option<u32> {
        Self::KEYWORDS
            .iter()
            .find(|(_, k)| *k == keyword)
            .map(|(b, _)| *b)
    }
}
/// Bytes, printed `b"..."`.
pub type Bytes = Vec<u8>;
/// An LLVM type, kept as `Type::Llvm` text until MIR owns LLVM types.
pub type LlvmType = Type;

/// A value of a record field, in the text format's data syntax.
pub trait Field: Sized + PartialEq {
    fn from_data(value: &DataValue) -> Result<Self, String>;
    /// Move nested call attributes from the input map into their shared record.
    fn from_owned(value: DataValue) -> Result<Self, String> {
        Self::from_data(&value)
    }
    fn to_data(&self) -> DataValue;
    /// Python prints nothing for `None` and `False`.
    fn falsy(&self) -> bool {
        false
    }
}
/// A register class is written `x.gr64`.
impl Field for crate::x86::registers::RegisterClass {
    fn from_data(value: &DataValue) -> Result<Self, String> {
        match value {
            DataValue::Enum(name) => name
                .strip_prefix("x.")
                .and_then(Self::by_text_name)
                .ok_or_else(|| format!("unknown register class '{name}'")),
            DataValue::Symbol(name) => name
                .to_str()
                .and_then(|name| name.strip_prefix("x."))
                .and_then(Self::by_text_name)
                .ok_or_else(|| format!("unknown register class '{}'", name.escaped())),

            _ => Err("expected a register class".into()),
        }
    }
    fn to_data(&self) -> DataValue {
        DataValue::Enum(format!("x.{}", self.text_name()))
    }
}
fn number(value: &DataValue) -> Result<&str, String> {
    match value {
        DataValue::Number(text) => Ok(text),
        _ => Err("expected a number".into()),
    }
}
impl Field for bool {
    fn from_data(value: &DataValue) -> Result<Self, String> {
        match value {
            DataValue::Bool(b) => Ok(*b),
            _ => Err("expected true or false".into()),
        }
    }
    fn to_data(&self) -> DataValue {
        DataValue::Bool(*self)
    }
    fn falsy(&self) -> bool {
        !*self
    }
}
impl Field for i64 {
    fn from_data(value: &DataValue) -> Result<Self, String> {
        let text = number(value)?;
        match text.strip_prefix("0x") {
            Some(hex) => i64::from_str_radix(hex, 16),
            None => text.parse(),
        }
        .map_err(|_| "expected an integer".into())
    }
    fn to_data(&self) -> DataValue {
        DataValue::Number(self.to_string())
    }
}
impl Field for BigInt {
    fn from_data(value: &DataValue) -> Result<Self, String> {
        number(value)?
            .parse()
            .map_err(|_| "expected an integer".into())
    }
    fn to_data(&self) -> DataValue {
        DataValue::Number(self.to_string())
    }
}
/// A string of text; MIR strings hold bytes, which have to be UTF-8 here.
impl Field for String {
    fn from_data(value: &DataValue) -> Result<Self, String> {
        match value {
            DataValue::String(s) => s
                .to_str()
                .map(str::to_string)
                .ok_or_else(|| "expected a string that is UTF-8".into()),
            _ => Err("expected a string".into()),
        }
    }
    fn to_data(&self) -> DataValue {
        DataValue::String(self.as_str().into())
    }
}
/// A string of bytes, such as a symbol name.
impl Field for crate::bytes::ByteString {
    fn from_data(value: &DataValue) -> Result<Self, String> {
        match value {
            DataValue::String(s) => Ok(s.clone()),
            _ => Err("expected a string".into()),
        }
    }
    fn to_data(&self) -> DataValue {
        DataValue::String(self.clone())
    }
}
impl Field for Bytes {
    fn from_data(value: &DataValue) -> Result<Self, String> {
        match value {
            DataValue::Bytes(b) => Ok(b.clone()),
            _ => Err("expected b\"...\"".into()),
        }
    }
    fn to_data(&self) -> DataValue {
        DataValue::Bytes(self.clone())
    }
}
impl Field for Type {
    fn from_data(value: &DataValue) -> Result<Self, String> {
        match value {
            DataValue::Type(t) => Ok(t.clone()),
            _ => Err("expected a type".into()),
        }
    }
    fn to_data(&self) -> DataValue {
        DataValue::Type(self.clone())
    }
}
impl Field for DataValue {
    fn from_owned(value: DataValue) -> Result<Self, String> {
        Ok(value)
    }
    fn from_data(value: &DataValue) -> Result<Self, String> {
        Ok(value.clone())
    }
    fn to_data(&self) -> DataValue {
        self.clone()
    }
    fn falsy(&self) -> bool {
        *self == DataValue::Null
    }
}
impl<T: Field> Field for Option<T> {
    fn from_data(value: &DataValue) -> Result<Self, String> {
        match value {
            DataValue::Null => Ok(None),
            _ => T::from_data(value).map(Some),
        }
    }
    fn to_data(&self) -> DataValue {
        self.as_ref().map_or(DataValue::Null, T::to_data)
    }
    fn falsy(&self) -> bool {
        self.is_none()
    }
}
impl<T: Field> Field for Vec<T> {
    fn from_owned(value: DataValue) -> Result<Self, String> {
        match value {
            DataValue::Tuple(items) => items.into_iter().map(T::from_owned).collect(),
            _ => Err("expected a tuple".into()),
        }
    }
    fn from_data(value: &DataValue) -> Result<Self, String> {
        match value {
            DataValue::Tuple(items) => items.iter().map(T::from_data).collect(),
            _ => Err("expected a tuple".into()),
        }
    }
    fn to_data(&self) -> DataValue {
        DataValue::Tuple(self.iter().map(T::to_data).collect())
    }
}
impl<T: Symbol + PartialEq> Field for T {
    fn from_data(value: &DataValue) -> Result<Self, String> {
        let DataValue::Enum(text) = value else {
            return Err(format!("expected a ${}.{} symbol", "g", T::KIND));
        };
        let name = text.strip_prefix("g.").ok_or("expected a generic symbol")?;
        let name = if T::UNQUALIFIED {
            name.strip_prefix(&format!("{}.", T::KIND)).unwrap_or(name)
        } else {
            name.strip_prefix(&format!("{}.", T::KIND))
                .ok_or_else(|| format!("expected $g.{}.<name>", T::KIND))?
        };
        T::from_name(name).ok_or_else(|| format!("unknown {} '{name}'", T::KIND))
    }
    fn to_data(&self) -> DataValue {
        if T::UNQUALIFIED {
            DataValue::Enum(format!("g.{}", self.name()))
        } else {
            DataValue::Enum(format!("g.{}.{}", T::KIND, self.name()))
        }
    }
}
impl Field for Flags {
    fn from_data(value: &DataValue) -> Result<Self, String> {
        let DataValue::Tuple(items) = value else {
            return Err("expected an instruction flag list".into());
        };
        let mut bits = 0;
        for item in items {
            let DataValue::String(keyword) = item else {
                return Err("expected an instruction flag list".into());
            };
            bits |= keyword
                .to_str()
                .and_then(Flags::keyword_bit)
                .ok_or("unknown generic instruction flag")?;
        }
        Ok(Flags(bits))
    }
    fn to_data(&self) -> DataValue {
        DataValue::Tuple(
            Self::KEYWORDS
                .iter()
                .filter(|(bit, _)| self.0 & bit != 0)
                .map(|(_, keyword)| DataValue::String((*keyword).into()))
                .collect(),
        )
    }
}

/// The attributes of an operation being read, consumed field by field; what is left over
/// when the record is built are unknown fields.
pub struct Attributes(BTreeMap<String, DataValue>);
impl Attributes {
    pub fn new(map: BTreeMap<String, DataValue>) -> Self {
        Self(map)
    }
    pub fn require<T: Field>(&mut self, name: &str) -> Result<T, String> {
        match self.0.remove(name) {
            Some(value) => T::from_owned(value).map_err(|e| format!("attribute '{name}': {e}")),
            None => Err(format!("missing required attribute '{name}'")),
        }
    }
    pub fn optional<T: Field>(&mut self, name: &str, default: T) -> Result<T, String> {
        match self.0.remove(name) {
            Some(value) => T::from_owned(value).map_err(|e| format!("attribute '{name}': {e}")),
            None => Ok(default),
        }
    }
    pub fn finish(self) -> Result<(), String> {
        match self.0.into_keys().next() {
            Some(name) => Err(format!("unknown attribute '{name}'")),
            None => Ok(()),
        }
    }
}
/// A record: a generated struct of fields with the text format's names and defaults.
pub trait Record: Sized {
    fn from_attributes(attributes: &mut Attributes) -> Result<Self, String>;
    /// The fields to print, in no particular order: those that are neither falsy nor equal to
    /// their default.
    fn to_attributes(&self) -> Vec<(&'static str, DataValue)>;
}

macro_rules! init_field {
    ($a:ident, call_attributes, $ty:ty, $d:expr) => {
        super::call_attributes::SharedCallAttributes::read($a)?
    };
    ($a:ident, $f:ident, $ty:ty) => {
        $a.require::<$ty>(stringify!($f))?
    };
    ($a:ident, $f:ident, $ty:ty, $d:expr) => {
        $a.optional::<$ty>(stringify!($f), $d)?
    };
}
macro_rules! print_field {
    ($out:ident, $self:ident, call_attributes, $ty:ty, $d:expr) => {
        if let Some(attributes) = &$self.call_attributes.0 {
            $out.extend(attributes.to_attributes());
        }
    };
    ($out:ident, $self:ident, pseudo_probe, $ty:ty, $d:expr) => {
        // Probes compare equal to the default for code generation, but print when present.
        if !$crate::mir::generic::Field::falsy(&$self.pseudo_probe) {
            $out.push((
                "pseudo_probe",
                $crate::mir::generic::Field::to_data(&$self.pseudo_probe),
            ));
        }
    };
    ($out:ident, $self:ident, $f:ident, $ty:ty) => {
        if !$crate::mir::generic::Field::falsy(&$self.$f) {
            $out.push((
                stringify!($f),
                $crate::mir::generic::Field::to_data(&$self.$f),
            ));
        }
    };
    ($out:ident, $self:ident, $f:ident, $ty:ty, $d:expr) => {
        let default: $ty = $d;
        if !$crate::mir::generic::Field::falsy(&$self.$f) && $self.$f != default {
            $out.push((
                stringify!($f),
                $crate::mir::generic::Field::to_data(&$self.$f),
            ));
        }
    };
}
macro_rules! record {
    ($name:ident { $($f:ident : $ty:ty $(= $d:expr)?),* $(,)? }) => {
        #[derive(Clone, Debug, PartialEq)]
        pub struct $name { $(pub $f: $ty),* }
        impl $crate::mir::generic::Record for $name {
            #[allow(unused_variables)]
            fn from_attributes(a: &mut $crate::mir::generic::Attributes) -> Result<Self, String> {
                Ok(Self { $($f: init_field!(a, $f, $ty $(, $d)?)),* })
            }
            #[allow(unused_variables, unused_mut)]
            fn to_attributes(&self) -> Vec<(&'static str, $crate::mir::DataValue)> {
                let mut out = Vec::new();
                $(print_field!(out, self, $f, $ty $(, $d)?);)*
                out
            }
        }
    };
}
macro_rules! generic_props {
    (inline: [$($inline:ident),* $(,)?], boxed: [$($boxed:ident),* $(,)?] $(,)?) => {
        /// The properties of a generic operation: the record its opcode names. The large
        /// records are boxed, so that the small ones do not take their size (Python keeps every
        /// record as an object of its own).
        #[derive(Clone, Debug, PartialEq)]
        pub enum GenericProps { $($inline($inline),)* $($boxed(Box<$boxed>),)* }
        $(impl From<$inline> for GenericProps {
            fn from(record: $inline) -> Self { Self::$inline(record) }
        })*
        $(impl From<$boxed> for GenericProps {
            fn from(record: $boxed) -> Self { Self::$boxed(Box::new(record)) }
        })*
        generic_props!(@common $($inline,)* $($boxed,)*);
    };
    (@common $($kind:ident),* $(,)?) => {
        impl GenericProps {
            pub fn kind(&self) -> super::PropsKind {
                match self { $(Self::$kind(_) => super::PropsKind::$kind),* }
            }
            /// Build the record of `kind` from attributes; unknown ones are an error.
            pub fn from_attributes(
                kind: super::PropsKind,
                attributes: ::std::collections::BTreeMap<String, $crate::mir::DataValue>,
            ) -> Result<Self, String> {
                let mut attributes = $crate::mir::generic::Attributes::new(attributes);
                let props = match kind {
                    $(super::PropsKind::$kind => <$kind as $crate::mir::generic::Record>::from_attributes(&mut attributes)?.into()),*
                };
                attributes.finish()?;
                Ok(props)
            }
            /// The attributes to print, sorted by name.
            pub fn to_attributes(&self) -> Vec<(&'static str, $crate::mir::DataValue)> {
                let mut out = match self { $(Self::$kind(record) => <$kind as $crate::mir::generic::Record>::to_attributes(record)),* };
                out.sort_by_key(|(name, _)| *name);
                out
            }
        }
    };
}
pub(super) use {generic_props, init_field, print_field, record};

/// The fields of an operation being made, by the names of the text format.
#[derive(Default, Clone, Debug)]
pub struct Fields(pub BTreeMap<String, DataValue>);
impl Fields {
    pub fn set<T: Field>(&mut self, name: &str, value: T) {
        self.0.insert(name.to_string(), value.to_data());
    }
    /// Set a field the record omits at its default (zero, false, absent).
    pub fn set_if(&mut self, name: &str, present: bool, value: impl FnOnce() -> DataValue) {
        if present {
            self.0.insert(name.to_string(), value());
        }
    }
}

/// Typed setters of the fields rules set, by value so that they chain:
/// `Fields::new().function_type(&ty).num_arguments(2)`. A field the opcode's record does not
/// have is an error when the operation is made. Types are the structured [`crate::mir::LlvmType`];
/// an optional field takes the value it holds.
macro_rules! typed_fields {
    ($($name:ident: $ty:ty),* $(,)?) => {
        impl Fields {
            $(pub fn $name(mut self, value: $ty) -> Self {
                self.set(stringify!($name), value);
                self
            })*
        }
    };
}
macro_rules! typed_optional_fields {
    ($($name:ident: $ty:ty),* $(,)?) => {
        impl Fields {
            $(pub fn $name(mut self, value: $ty) -> Self {
                self.set(stringify!($name), Some(value));
                self
            })*
        }
    };
}
macro_rules! typed_llvm_type_fields {
    ($($name:ident),* $(,)?) => {
        impl Fields {
            $(pub fn $name(mut self, value: &crate::mir::LlvmType) -> Self {
                self.set(stringify!($name), Type::Llvm(value.mir_text()));
                self
            })*
        }
    };
}
typed_fields! {
    pred: Predicate, flags: Flags, nonnull: bool, unpredictable: bool, indices: Vec<i64>,
    inbounds: bool, nusw: bool, nuw: bool, align: i64, volatile: bool, elementwise: bool,
    scale: i64, success_ordering: AtomicOrdering, failure_ordering: AtomicOrdering, weak: bool,
    operation: String, calling_convention: i64, tail_kind: TailCallKind,
    forwards_variadic_arguments: bool, runtime_call: bool, callee_name: crate::bytes::ByteString,
    cleanup: bool, kind: String,
}
typed_optional_fields! {
    ordering: AtomicOrdering, sync_scope: Bytes, memory_bits: i64, operation_bits: i64,
    range: Vec<i64>, probabilities: Vec<i64>,
}
typed_llvm_type_fields!(function_type, source_element_type, allocated_type);
impl Fields {
    /// The attributes of each argument of a call (a list per argument).
    pub fn argument_attributes(mut self, value: Vec<Vec<DataValue>>) -> Self {
        self.set("argument_attributes", value);
        self
    }
}
impl Fields {
    pub fn new() -> Self {
        Self::default()
    }
    /// The number of call arguments (the operands after the callee).
    pub fn num_arguments(mut self, count: usize) -> Self {
        self.set("num_arguments", count as i64);
        self
    }
}

/// Machine calls use the otherwise empty generic record for their optional
/// probe, keeping the machine operand layout and operation size unchanged.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Plain {
    pub pseudo_probe: crate::mir::pseudo_probe::CallProbe,
}
#[allow(non_upper_case_globals)] // Preserve the unit-like constructor used by generic builders.
pub const Plain: Plain = Plain {
    pseudo_probe: crate::mir::pseudo_probe::ProbeData(None),
};
impl Record for Plain {
    fn from_attributes(_: &mut Attributes) -> Result<Self, String> {
        Ok(Plain)
    }
    fn to_attributes(&self) -> Vec<(&'static str, DataValue)> {
        Vec::new()
    }
}
/// `g.iconst [value]`: the signed value in the result's carrier type.
#[derive(Clone, Debug, PartialEq)]
pub struct IConst {
    pub value: BigInt,
}
impl Record for IConst {
    fn from_attributes(_: &mut Attributes) -> Result<Self, String> {
        Err("g.iconst takes its value as a payload".into())
    }
    fn to_attributes(&self) -> Vec<(&'static str, DataValue)> {
        Vec::new()
    }
}
/// `g.fconst [0x1p+1]`: the encoding, as written; the result type names the format.
#[derive(Clone, Debug, PartialEq)]
pub struct FConst {
    pub text: String,
}
impl Record for FConst {
    fn from_attributes(_: &mut Attributes) -> Result<Self, String> {
        Err("g.fconst takes its value as a payload".into())
    }
    fn to_attributes(&self) -> Vec<(&'static str, DataValue)> {
        Vec::new()
    }
}
/// A global, thread-local variable or other LLVM constant: the payload comes first in the
/// text, then the symbol attributes.
#[derive(Clone, Debug, PartialEq)]
pub struct LlvmSource {
    pub payload: DataValue,
    pub attributes: BTreeMap<String, DataValue>,
}
impl Record for LlvmSource {
    fn from_attributes(_: &mut Attributes) -> Result<Self, String> {
        Err("LLVM source operations take a payload".into())
    }
    fn to_attributes(&self) -> Vec<(&'static str, DataValue)> {
        Vec::new()
    }
}
