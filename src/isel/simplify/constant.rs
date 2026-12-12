//! LLVM constants as the simplifier sees them (Python's `llvm_ir.constants` objects).
//!
//! Generic MIR keeps constants other than integers and floating-point values as the LLVM text
//! of a `g.constant`; the simplifier reads that text into a [`Const`] and writes new constants
//! back the same way. Constants are shared as [`C`] (`Rc<Const>`): Python compares constant
//! objects by identity, and [`Rc::ptr_eq`] is that identity. `context::same()` compares them by
//! content where LLVM's uniquing would make them identical.
use crate::mir::LlvmType;
use num_bigint::BigInt;
use std::rc::Rc;

pub type C = Rc<Const>;

/// The opcode of a constant expression, as LLVM text spells it.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum ExprOpcode {
    GetElementPtr,
    Trunc,
    PtrToInt,
    PtrToAddr,
    IntToPtr,
    BitCast,
    AddrSpaceCast,
    Add,
    Sub,
    Xor,
    ExtractElement,
    InsertElement,
    ShuffleVector,
}

impl ExprOpcode {
    pub const ALL: [ExprOpcode; 13] = [
        Self::GetElementPtr,
        Self::Trunc,
        Self::PtrToInt,
        Self::PtrToAddr,
        Self::IntToPtr,
        Self::BitCast,
        Self::AddrSpaceCast,
        Self::Add,
        Self::Sub,
        Self::Xor,
        Self::ExtractElement,
        Self::InsertElement,
        Self::ShuffleVector,
    ];
    pub fn as_str(self) -> &'static str {
        match self {
            Self::GetElementPtr => "getelementptr",
            Self::Trunc => "trunc",
            Self::PtrToInt => "ptrtoint",
            Self::PtrToAddr => "ptrtoaddr",
            Self::IntToPtr => "inttoptr",
            Self::BitCast => "bitcast",
            Self::AddrSpaceCast => "addrspacecast",
            Self::Add => "add",
            Self::Sub => "sub",
            Self::Xor => "xor",
            Self::ExtractElement => "extractelement",
            Self::InsertElement => "insertelement",
            Self::ShuffleVector => "shufflevector",
        }
    }
    pub fn is_cast(self) -> bool {
        matches!(
            self,
            Self::Trunc
                | Self::PtrToInt
                | Self::PtrToAddr
                | Self::IntToPtr
                | Self::BitCast
                | Self::AddrSpaceCast
        )
    }
}

/// A constant expression (Python's `ConstantExpr`, `GetElementPtrConstantExpr` and
/// `PtrAddConstantExpr`).
#[derive(Clone, Debug)]
pub struct ConstExpr {
    pub ty: LlvmType,
    pub opcode: ExprOpcode,
    pub operands: Vec<C>,
    pub nuw: bool,
    pub nsw: bool,
    /// A `getelementptr`'s source element type; `i8` for a ptradd.
    pub source_element_type: Option<LlvmType>,
    pub inbounds: bool,
    pub nusw: bool,
    pub in_range: Option<(BigInt, BigInt)>,
    /// A `ptradd`, which LLVM writes as `getelementptr (i8, ...)` but without its flags.
    pub ptradd: bool,
}

#[derive(Clone, Debug)]
pub enum Const {
    /// `ConstantInt`: the signed value of its width, except that `i1 true` is 1.
    Int {
        ty: LlvmType,
        value: BigInt,
    },
    /// `ConstantFP`: the encoding in its type's format.
    Fp {
        ty: LlvmType,
        bits: u128,
    },
    Null {
        ty: LlvmType,
    },
    /// `zeroinitializer` of an aggregate or vector.
    Zero {
        ty: LlvmType,
    },
    Undef {
        ty: LlvmType,
    },
    Poison {
        ty: LlvmType,
    },
    Vector {
        ty: LlvmType,
        lanes: Vec<C>,
    },
    Array {
        ty: LlvmType,
        elements: Vec<C>,
    },
    /// `c"..."`, an `i8` array as a string.
    DataArray {
        ty: LlvmType,
        bytes: Vec<u8>,
    },
    Struct {
        ty: LlvmType,
        fields: Vec<C>,
    },
    /// `splat (T v)` of a scalable vector.
    Splat {
        ty: LlvmType,
        lane: C,
    },
    /// A global value: its symbol, unquoted.
    Global {
        ty: LlvmType,
        name: crate::bytes::ByteString,
    },
    Expr(ConstExpr),
    /// Anything else, as written (`none`, `blockaddress (...)`, `ptrauth (...)`, ...).
    Other {
        ty: LlvmType,
        text: String,
    },
}

impl Const {
    pub fn ty(&self) -> &LlvmType {
        match self {
            Self::Int { ty, .. }
            | Self::Fp { ty, .. }
            | Self::Null { ty }
            | Self::Zero { ty }
            | Self::Undef { ty }
            | Self::Poison { ty }
            | Self::Vector { ty, .. }
            | Self::Array { ty, .. }
            | Self::DataArray { ty, .. }
            | Self::Struct { ty, .. }
            | Self::Splat { ty, .. }
            | Self::Global { ty, .. }
            | Self::Other { ty, .. } => ty,
            Self::Expr(expr) => &expr.ty,
        }
    }
    /// Python's `isinstance(c, UndefValue)`: undef or poison.
    pub fn is_undef_or_poison(&self) -> bool {
        matches!(self, Self::Undef { .. } | Self::Poison { .. })
    }
    pub fn is_poison(&self) -> bool {
        matches!(self, Self::Poison { .. })
    }
    pub fn int(ty: LlvmType, value: impl Into<BigInt>) -> C {
        Rc::new(Self::Int {
            ty,
            value: value.into(),
        })
    }
    pub fn fp(ty: LlvmType, bits: u128) -> C {
        Rc::new(Self::Fp { ty, bits })
    }
    pub fn undef(ty: LlvmType) -> C {
        Rc::new(Self::Undef { ty })
    }
    pub fn poison(ty: LlvmType) -> C {
        Rc::new(Self::Poison { ty })
    }
    pub fn null(ty: LlvmType) -> C {
        Rc::new(Self::Null { ty })
    }
    pub fn zero_aggregate(ty: LlvmType) -> C {
        Rc::new(Self::Zero { ty })
    }
    /// The same kind of undefined value (undef or poison) of another type.
    pub fn undef_like(&self, ty: LlvmType) -> C {
        if self.is_poison() {
            Self::poison(ty)
        } else {
            Self::undef(ty)
        }
    }

    /// The LLVM text of the value without its type.
    pub fn value_text(&self) -> String {
        let mut out = String::new();
        self.write_value(&mut out);
        out
    }
    /// The LLVM text with its type, as a `g.constant` holds it.
    pub fn typed_text(&self) -> String {
        let mut out = String::new();
        self.write_typed(&mut out);
        out
    }
    fn write_typed(&self, out: &mut String) {
        out.push_str(&self.ty().to_string());
        out.push(' ');
        self.write_value(out);
    }
    fn write_operands(out: &mut String, operands: &[C]) {
        for (index, operand) in operands.iter().enumerate() {
            if index > 0 {
                out.push_str(", ");
            }
            operand.write_typed(out);
        }
    }
    fn write_value(&self, out: &mut String) {
        match self {
            Self::Int { ty, value } => {
                if *ty == LlvmType::Integer(1) {
                    out.push_str(if value.sign() == num_bigint::Sign::NoSign {
                        "false"
                    } else {
                        "true"
                    });
                } else {
                    out.push_str(&value.to_string());
                }
            }
            Self::Fp { ty, bits } => out.push_str(&format_float(ty, *bits)),
            Self::Null { .. } => out.push_str("null"),
            Self::Zero { .. } => out.push_str("zeroinitializer"),
            Self::Undef { .. } => out.push_str("undef"),
            Self::Poison { .. } => out.push_str("poison"),
            Self::Vector { lanes, .. } => {
                out.push('<');
                Self::write_operands(out, lanes);
                out.push('>');
            }
            Self::Array { elements, .. } => {
                out.push('[');
                Self::write_operands(out, elements);
                out.push(']');
            }
            Self::DataArray { bytes, .. } => {
                out.push('c');
                out.push_str(&llvm_quote(bytes));
            }
            Self::Struct { ty, fields } => {
                let packed = matches!(ty, LlvmType::Struct { packed: true, .. });
                out.push_str(if packed { "<{" } else { "{" });
                if !fields.is_empty() {
                    out.push(' ');
                    Self::write_operands(out, fields);
                    out.push(' ');
                }
                out.push_str(if packed { "}>" } else { "}" });
            }
            Self::Splat { lane, .. } => {
                out.push_str("splat (");
                lane.write_typed(out);
                out.push(')');
            }
            Self::Global { name, .. } => {
                out.push('@');
                out.push_str(&global_name_text(name));
            }
            Self::Expr(expr) => {
                out.push_str(expr.opcode.as_str());
                if expr.ptradd {
                    out.push_str(" (i8, ");
                } else if expr.opcode == ExprOpcode::GetElementPtr {
                    if expr.inbounds {
                        out.push_str(" inbounds");
                    } else if expr.nusw {
                        out.push_str(" nusw");
                    }
                    if expr.nuw {
                        out.push_str(" nuw");
                    }
                    if let Some((start, end)) = &expr.in_range {
                        out.push_str(&format!(" inrange({start}, {end})"));
                    }
                    out.push_str(" (");
                    out.push_str(
                        &expr
                            .source_element_type
                            .as_ref()
                            .expect("a GEP's source element type")
                            .to_string(),
                    );
                    out.push_str(", ");
                } else {
                    if expr.nuw {
                        out.push_str(" nuw");
                    }
                    if expr.nsw {
                        out.push_str(" nsw");
                    }
                    out.push_str(" (");
                }
                Self::write_operands(out, &expr.operands);
                if expr.opcode.is_cast() {
                    out.push_str(" to ");
                    out.push_str(&expr.ty.to_string());
                }
                out.push(')');
            }
            Self::Other { text, .. } => out.push_str(text),
        }
    }

    /// Read the text of a typed constant, `TYPE VALUE`.
    pub fn parse_typed(text: &str) -> Option<C> {
        let mut parser = ConstParser { text, pos: 0 };
        let constant = parser.typed()?;
        parser.skip_space();
        (parser.pos == text.len()).then_some(constant)
    }
}

/// A floating-point value as LLVM's printer writes it.
pub fn format_float(ty: &LlvmType, bits: u128) -> String {
    ty.to_llvm()
        .and_then(|llvm| crate::llvm_text::floating::format_floating_bits(llvm.get(), bits))
        .unwrap_or_else(|| format!("0x{bits:X}"))
}

/// Bytes in quotes as LLVM writes strings: printable characters but `"` and `\\` as they are,
/// others as `\XX`.
pub fn llvm_quote(bytes: &[u8]) -> String {
    let mut out = String::from("\"");
    for &c in bytes {
        if (0x20..0x7f).contains(&c) && c != b'"' && c != b'\\' {
            out.push(c as char);
        } else {
            out.push_str(&format!("\\{c:02X}"));
        }
    }
    out.push('"');
    out
}

/// A global's name as `@` takes it: quoted unless every character may stand bare.
pub fn global_name_text(name: &[u8]) -> String {
    let bare = !name.is_empty()
        && name
            .iter()
            .all(|c| c.is_ascii_alphanumeric() || b"-$._".contains(c))
        && !name[0].is_ascii_digit();
    let numbered = !name.is_empty() && name.iter().all(u8::is_ascii_digit);
    if bare || numbered {
        // ASCII.
        name.iter().map(|&c| c as char).collect()
    } else {
        llvm_quote(name)
    }
}

struct ConstParser<'a> {
    text: &'a str,
    pos: usize,
}

impl ConstParser<'_> {
    fn rest(&self) -> &str {
        &self.text[self.pos..]
    }
    fn skip_space(&mut self) {
        while self.rest().starts_with(' ') {
            self.pos += 1;
        }
    }
    fn eat(&mut self, token: &str) -> bool {
        self.skip_space();
        if self.rest().starts_with(token) {
            self.pos += token.len();
            true
        } else {
            false
        }
    }
    /// A keyword: `token` not followed by a name character.
    fn keyword(&mut self, token: &str) -> bool {
        self.skip_space();
        let rest = self.rest();
        if rest.starts_with(token)
            && !rest[token.len()..]
                .bytes()
                .next()
                .is_some_and(|c| c.is_ascii_alphanumeric() || c == b'_' || c == b'.')
        {
            self.pos += token.len();
            true
        } else {
            false
        }
    }
    fn ty(&mut self) -> Option<LlvmType> {
        self.skip_space();
        let (ty, length) = LlvmType::parse_prefix(self.rest())?;
        self.pos += length;
        Some(ty)
    }
    fn typed(&mut self) -> Option<C> {
        let ty = self.ty()?;
        self.value(ty)
    }
    /// The text up to the matching close of the bracket just passed.
    fn balanced(&mut self, close: u8) -> Option<&str> {
        let start = self.pos;
        let bytes = self.text.as_bytes();
        let mut depth = 0i32;
        let mut quoted = false;
        while self.pos < bytes.len() {
            let c = bytes[self.pos];
            if quoted {
                if c == b'\\' {
                    self.pos += 1;
                } else if c == b'"' {
                    quoted = false;
                }
            } else if c == b'"' {
                quoted = true;
            } else if b"([{<".contains(&c) {
                depth += 1;
            } else if b")]}>".contains(&c) {
                if depth == 0 && c == close {
                    let inner = &self.text[start..self.pos];
                    self.pos += 1;
                    return Some(inner);
                }
                depth -= 1;
            }
            self.pos += 1;
        }
        None
    }
    fn list(&mut self, close: &str) -> Option<Vec<C>> {
        let mut items = Vec::new();
        if self.eat(close) {
            return Some(items);
        }
        loop {
            items.push(self.typed()?);
            if self.eat(close) {
                return Some(items);
            }
            if !self.eat(",") {
                return None;
            }
        }
    }
    fn integer(&mut self) -> Option<BigInt> {
        self.skip_space();
        let rest = self.rest();
        let length = rest
            .bytes()
            .enumerate()
            .take_while(|(i, c)| c.is_ascii_digit() || (*i == 0 && *c == b'-'))
            .count();
        let value = rest[..length].parse().ok()?;
        self.pos += length;
        Some(value)
    }
    fn word(&mut self) -> &str {
        self.skip_space();
        let rest = self.rest();
        let length = rest.bytes().take_while(|c| !b" ,)]}>".contains(c)).count();
        self.pos += length;
        &self.text[self.pos - length..self.pos]
    }
    fn global_name(&mut self) -> Option<crate::bytes::ByteString> {
        let rest = &self.text[self.pos..];
        if let Some(quoted) = rest.strip_prefix('"') {
            let bytes = quoted.as_bytes();
            let mut end = 0;
            while end < bytes.len() && bytes[end] != b'"' {
                if bytes[end] == b'\\' {
                    end += 1;
                }
                end += 1;
            }
            let raw = crate::llvm_text::names::unescape_llvm_bytes(&bytes[..end]);
            self.pos += end + 2;
            return Some(raw.into());
        }
        let length = rest
            .bytes()
            .take_while(|c| c.is_ascii_alphanumeric() || b"-$._".contains(c))
            .count();
        self.pos += length;
        Some(rest[..length].into())
    }

    fn value(&mut self, ty: LlvmType) -> Option<C> {
        self.skip_space();
        if self.keyword("undef") {
            return Some(Const::undef(ty));
        }
        if self.keyword("poison") {
            return Some(Const::poison(ty));
        }
        if self.keyword("zeroinitializer") {
            return Some(Const::zero_aggregate(ty));
        }
        if self.keyword("null") {
            return Some(Const::null(ty));
        }
        if self.keyword("true") {
            return Some(Const::int(ty, 1));
        }
        if self.keyword("false") {
            return Some(Const::int(ty, 0));
        }
        if self.eat("@") {
            let name = self.global_name()?;
            return Some(Rc::new(Const::Global { ty, name }));
        }
        if self.keyword("splat") {
            if !self.eat("(") {
                return None;
            }
            let lane = self.typed()?;
            return self.eat(")").then(|| Rc::new(Const::Splat { ty, lane }));
        }
        match &ty {
            LlvmType::Integer(_)
                if self
                    .rest()
                    .bytes()
                    .next()
                    .is_some_and(|c| c.is_ascii_digit() || c == b'-') =>
            {
                let value = self.integer()?;
                return Some(Const::int(ty, value));
            }
            ty if ty.is_float() => {
                let start = self.pos;
                let word = self.word().to_string();
                if let Some(bits) = ty.to_llvm().and_then(|llvm| {
                    crate::llvm_text::floating::parse_floating_bits(llvm.get(), &word)
                }) {
                    return Some(Const::fp(ty.clone(), bits));
                }
                self.pos = start;
            }
            LlvmType::Vector { .. } if self.eat("<") => {
                let lanes = self.list(">")?;
                return Some(Rc::new(Const::Vector { ty, lanes }));
            }
            LlvmType::Array { .. } => {
                if self.eat("[") {
                    let elements = self.list("]")?;
                    return Some(Rc::new(Const::Array { ty, elements }));
                }
                if self.rest().starts_with("c\"") {
                    self.pos += 2;
                    let start = self.pos;
                    let bytes = self.text.as_bytes();
                    while self.pos < bytes.len() && bytes[self.pos] != b'"' {
                        self.pos += 1;
                    }
                    let raw = &self.text[start..self.pos];
                    self.pos += 1;
                    return Some(Rc::new(Const::DataArray {
                        ty,
                        bytes: Some(crate::llvm_text::names::unescape_llvm_bytes(raw.as_bytes()))?,
                    }));
                }
            }
            LlvmType::Struct { .. } | LlvmType::Named(_) => {
                let packed = self.eat("<{");
                if packed || self.eat("{") {
                    let fields = self.list(if packed { "}>" } else { "}" })?;
                    return Some(Rc::new(Const::Struct { ty, fields }));
                }
            }
            _ => {}
        }
        self.expression(ty)
    }
    fn expression(&mut self, ty: LlvmType) -> Option<C> {
        let start = self.pos;
        for opcode in ExprOpcode::ALL {
            if !self.keyword(opcode.as_str()) {
                continue;
            }
            let mut expr = ConstExpr {
                ty: ty.clone(),
                opcode,
                operands: Vec::new(),
                nuw: false,
                nsw: false,
                source_element_type: None,
                inbounds: false,
                nusw: false,
                in_range: None,
                ptradd: false,
            };
            loop {
                if self.keyword("nuw") {
                    expr.nuw = true;
                } else if self.keyword("nsw") {
                    expr.nsw = true;
                } else if self.keyword("inbounds") {
                    expr.inbounds = true;
                } else if self.keyword("nusw") {
                    expr.nusw = true;
                } else if self.eat("inrange(") {
                    let low = self.integer()?;
                    if !self.eat(",") {
                        return None;
                    }
                    let high = self.integer()?;
                    if !self.eat(")") {
                        return None;
                    }
                    expr.in_range = Some((low, high));
                } else {
                    break;
                }
            }
            if !self.eat("(") {
                return None;
            }
            if opcode == ExprOpcode::GetElementPtr {
                expr.source_element_type = Some(self.ty()?);
                if !self.eat(",") {
                    return None;
                }
            }
            loop {
                expr.operands.push(self.typed()?);
                if opcode.is_cast() && self.keyword("to") {
                    self.ty()?;
                }
                if self.eat(")") {
                    break;
                }
                if !self.eat(",") {
                    return None;
                }
            }
            return Some(Rc::new(Const::Expr(expr)));
        }
        // Anything else (`blockaddress(...)`, `dso_local_equivalent @f`, `no_cfi @f`,
        // `ptrauth (...)`) stays as written: a keyword, then a parenthesized group or a global.
        self.pos = start;
        let keyword = self
            .rest()
            .bytes()
            .take_while(|c| c.is_ascii_alphanumeric() || *c == b'_')
            .count();
        if keyword == 0 {
            return None;
        }
        self.pos += keyword;
        let after = self.pos;
        self.skip_space();
        if self.eat("(") {
            self.balanced(b')')?;
        } else if self.eat("@") {
            self.global_name()?;
        } else {
            self.pos = after;
        }
        let text = self.text[start..self.pos].to_string();
        Some(Rc::new(Const::Other { ty, text }))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn constants_round_trip() {
        for text in [
            "i32 7",
            "i1 true",
            "<2 x i32> <i32 1, i32 -2>",
            "<4 x float> <float 1.000000e+00, float poison, float 0.000000e+00, float undef>",
            "{ i32, ptr } { i32 1, ptr null }",
            "<{ i8, i8 }> <{ i8 1, i8 2 }>",
            "[2 x i8] c\"a\\00\"",
            "[2 x i16] [i16 1, i16 2]",
            "ptr @g",
            "ptr @\"a b\"",
            "ptr getelementptr inbounds (i8, ptr @g, i64 4)",
            "i64 ptrtoint (ptr @g to i64)",
            "<vscale x 2 x i64> splat (i64 1)",
            "<2 x i64> zeroinitializer",
            "token none",
            "{ ptr, ptr, i64 } { ptr blockaddress(@f, %b), ptr @g, i64 7 }",
            "{ i64, ptr, ptr } { i64 3, ptr dso_local_equivalent @h, ptr @g }",
            "[2 x ptr] [ptr no_cfi @\"a b\", ptr @g]",
            "[1 x { ptr, ptr }] [{ ptr, ptr } { ptr ptrauth (ptr @h, i32 1), ptr @h }]",
            "{ i64, ptr } { i64 ptrtoint (ptr blockaddress(@f, %b) to i64), ptr @g }",
        ] {
            let constant = Const::parse_typed(text).unwrap_or_else(|| panic!("{text}"));
            assert_eq!(constant.typed_text(), text);
        }
    }
}
