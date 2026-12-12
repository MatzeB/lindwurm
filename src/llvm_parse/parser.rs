//! The token-driven reader of LLVM IR (Python `llvm_parse/parser.py`): one token of lookahead
//! over the [`Scanner`], with Python's grammar and messages.
//!
//! Python builds the module as it reads, with stand-ins for globals defined further down. A
//! constant here is uniqued in the module, and a stand-in could not be replaced inside one,
//! so the reader keeps what an operand spells, a slice of the source cut at token boundaries,
//! and the module resolves the spellings once every global exists (`module.rs`), in the order
//! Python makes the uses.
use std::borrow::Cow;

use super::scanner::{IntegerText, Scanner, Token};
use super::types::AddressSpaces;
use super::{ParseError, error};
use crate::llvm_ir::{Type, TypeName, TypeRef, TypeTable};
use smallvec::SmallVec;

pub(super) type PResult<T> = Result<T, ParseError>;

pub(super) struct Parser<'a> {
    scanner: Scanner<'a>,
    /// The token under the cursor, and where it is.
    pub t: Token<'a>,
    pub start: usize,
    pub end: usize,
    pub line: usize,
    /// Where the token before it ended.
    pub prev_end: usize,
    /// Python's `_error_line`: where the construct being read started, if errors are to be
    /// reported there rather than at the token under the cursor.
    pub error_line: Option<usize>,
    /// The address spaces `addrspace("G")`, `("A")` and `("P")` stand for.
    pub spaces: AddressSpaces,
    /// The scanner's messages seen so far.
    reported: usize,
}

impl<'a> Parser<'a> {
    pub fn new(text: &'a [u8]) -> PResult<Self> {
        let mut parser = Parser {
            scanner: Scanner::new(text),
            t: Token::Error,
            start: 0,
            end: 0,
            line: 1,
            prev_end: 0,
            error_line: None,
            spaces: AddressSpaces::default(),
            reported: 0,
        };
        parser.next()?;
        Ok(parser)
    }

    pub fn text(&self) -> &'a [u8] {
        self.scanner.text()
    }

    /// An error placed as Python's `_error` places it.
    pub fn error(&self, message: impl Into<String>) -> ParseError {
        error(self.error_line.unwrap_or(self.line), message)
    }

    /// Step to the next token. A message of the scanner is the parse's first error, as in
    /// Python, where the scanner reports it before the parser sees the error token.
    pub fn next(&mut self) -> PResult<()> {
        self.prev_end = self.end;
        self.t = self.scanner.scan();
        self.start = self.scanner.token_start;
        self.end = self.scanner.position();
        self.line = self.scanner.token_line;
        if let Some(message) = self.scanner.diagnostics.get(self.reported) {
            self.reported += 1;
            let (line, message) = message
                .strip_prefix("line ")
                .and_then(|rest| rest.split_once(": "))
                .and_then(|(line, message)| Some((line.parse().ok()?, message)))
                .unwrap_or((self.line, message.as_str()));
            return Err(error(line, message));
        }
        Ok(())
    }

    pub fn is_punct(&self, punct: &str) -> bool {
        matches!(self.t, Token::Punct(p) if p == punct)
    }

    pub fn is_keyword(&self, keyword: &str) -> bool {
        matches!(self.t, Token::Keyword(k) if k == keyword)
    }

    /// `_maybe_eat` of a punctuation token.
    pub fn eat_punct(&mut self, punct: &str) -> PResult<bool> {
        if self.is_punct(punct) {
            self.next()?;
            return Ok(true);
        }
        Ok(false)
    }

    /// `_maybe_eat` of a keyword.
    pub fn eat_keyword(&mut self, keyword: &str) -> PResult<bool> {
        if self.is_keyword(keyword) {
            self.next()?;
            return Ok(true);
        }
        Ok(false)
    }

    /// `_expect` of a punctuation token or keyword.
    pub fn expect(&mut self, spelling: &str) -> PResult<()> {
        let matches = match self.t {
            Token::Punct(p) | Token::Keyword(p) => p == spelling,
            _ => false,
        };
        if !matches {
            return Err(self.error(format!("Expected '{spelling}', got '{}'", self.t)));
        }
        self.next()
    }

    /// Python's `_error_on_eos`.
    pub fn error_on_eos(&self) -> PResult<()> {
        if self.t == Token::Eos {
            return Err(self.error("Unexpected end of stream"));
        }
        Ok(())
    }

    /// The source from `start` to the end of the last token read, as the module's resolvers
    /// read a spelling: comments and line breaks between tokens become one space.
    pub fn spelling(&self, start: usize) -> Cow<'a, [u8]> {
        let text = self.text();
        let raw = &text[start..self.prev_end.max(start)];
        if !raw.iter().any(|b| matches!(b, b';' | b'/' | b'\n' | b'\r')) {
            return Cow::Borrowed(raw);
        }
        // Rebuild it from its tokens: a quote may hold any of those characters. The spelling
        // starts at a token, so its tokens scan alike on their own.
        let mut scanner = Scanner::new(raw);
        let mut out = Vec::with_capacity(raw.len());
        let mut last_end = None;
        loop {
            let token = scanner.scan();
            if token == Token::Eos {
                break;
            }
            let token_start = scanner.token_start;
            if let Some(last_end) = last_end
                && last_end != token_start
            {
                out.push(b' ');
            }
            out.extend_from_slice(&raw[token_start..scanner.position()]);
            last_end = Some(scanner.position());
        }
        Cow::Owned(out)
    }

    /// An unsigned number: decimal or `u0x` digits (Python's `_parse_unsigned`).
    pub fn parse_unsigned(&mut self, what: &str) -> PResult<u64> {
        let Token::Integer(text) = self.t else {
            return Err(self.error(format!("Expected IntegerLiteral, got '{}'", self.t)));
        };
        let value = unsigned_value(text)
            .ok_or_else(|| self.error(format!("{what} must not be negative")))?;
        let value = value.ok_or_else(|| self.error(format!("{what} must fit 64 bit")))?;
        self.next()?;
        Ok(value)
    }

    /// `addrspace(N)`, or `default` if there is none.
    pub fn maybe_parse_addrspace(&mut self, default: u32) -> PResult<u32> {
        if !self.eat_keyword("addrspace")? {
            return Ok(default);
        }
        self.expect("(")?;
        let space = if let Token::StringLiteral(name) = &self.t {
            // `addrspace("A")`: one of the address spaces of the datalayout.
            let space = match name.as_ref() {
                b"A" => self.spaces.alloca,
                b"G" => self.spaces.globals,
                b"P" => self.spaces.program,
                _ => return Err(self.error(format!("Invalid symbolic addrspace {}", self.t))),
            };
            self.next()?;
            space
        } else {
            let space = self.parse_unsigned("Address space")?;
            if space >= 1 << 24 {
                return Err(self.error("Address space must fit 24 bits"));
            }
            space as u32
        };
        self.expect(")")?;
        Ok(space)
    }

    /// After the `[` or `<`: `N x type` and the closing bracket.
    fn parse_array_vector_type(&mut self, types: &mut TypeTable, is_vector: bool) -> PResult<Type> {
        let mut scalable = false;
        if is_vector && self.eat_keyword("vscale")? {
            scalable = true;
            self.expect("x")?;
        }
        let count = self.parse_unsigned("Type dimension")?;
        self.expect("x")?;
        let element = self.parse_type(types)?;
        if !is_vector {
            self.expect("]")?;
            return Ok(Type::Array { count, element });
        }
        self.expect(">")?;
        Ok(Type::Vector {
            count,
            scalable,
            element,
        })
    }

    fn parse_struct_body(&mut self, types: &mut TypeTable) -> PResult<Vec<TypeRef>> {
        self.expect("{")?;
        let mut fields = Vec::new();
        if self.eat_punct("}")? {
            return Ok(fields);
        }
        loop {
            self.error_on_eos()?;
            fields.push(self.parse_type(types)?);
            if self.eat_punct("}")? {
                return Ok(fields);
            }
            self.expect(",")?;
        }
    }

    /// `target("name", types..., ints...)`
    fn parse_target_ext_type(&mut self, types: &mut TypeTable) -> PResult<Type> {
        self.expect("target")?;
        self.expect("(")?;
        let Token::StringLiteral(name) = &self.t else {
            return Err(self.error(format!("Expected StringLiteral, got '{}'", self.t)));
        };
        let name = name.to_vec();
        self.next()?;
        let mut type_parameters = Vec::new();
        let mut int_parameters = Vec::new();
        while self.eat_punct(",")? {
            self.error_on_eos()?;
            if let Token::Integer(text) = self.t {
                let value = unsigned_value(text)
                    .flatten()
                    .and_then(|value| u32::try_from(value).ok())
                    .ok_or_else(|| self.error("Expected an unsigned 32-bit target parameter"))?;
                int_parameters.push(value);
                self.next()?;
            } else if !int_parameters.is_empty() {
                return Err(self.error("Expected integer, types come before the integers"));
            } else {
                type_parameters.push(self.parse_type(types)?);
            }
        }
        self.expect(")")?;
        Ok(Type::TargetExt {
            name,
            type_parameters,
            int_parameters,
        })
    }

    /// A type as written, typed pointers of old IR included (Python's `_parse_type`); the
    /// module makes those opaque and binds the names.
    pub fn parse_source_type(&mut self, types: &mut TypeTable) -> PResult<TypeRef> {
        let ty = match &self.t {
            Token::Keyword(word) => {
                let word = *word;
                let basic = match word {
                    "void" => Some(Type::Void),
                    "label" => Some(Type::Label),
                    "metadata" => Some(Type::Metadata),
                    "token" => Some(Type::Token),
                    "x86_amx" => Some(Type::X86Amx),
                    "half" => Some(Type::Half),
                    "bfloat" => Some(Type::BFloat),
                    "float" => Some(Type::Float),
                    "double" => Some(Type::Double),
                    "x86_fp80" => Some(Type::X86Fp80),
                    "fp128" => Some(Type::Fp128),
                    "ppc_fp128" => Some(Type::PpcFp128),
                    _ => None,
                };
                if let Some(basic) = basic {
                    self.next()?;
                    basic
                } else if word == "ptr" {
                    self.next()?;
                    Type::Pointer {
                        address_space: self.maybe_parse_addrspace(0)?,
                    }
                } else if word == "target" {
                    self.parse_target_ext_type(types)?
                } else {
                    return Err(self.error(format!("Expected type, got '{}'", self.t)));
                }
            }
            Token::INumber(digits) | Token::BNumber(digits) => {
                let byte = matches!(self.t, Token::BNumber(_));
                let bits = digits
                    .parse::<u32>()
                    .ok()
                    .filter(|&b| (1..1 << 23).contains(&b));
                let Some(bits) = bits else {
                    let what = if byte { "byte" } else { "integer" };
                    return Err(self.error(format!("Bitwidth for {what} type out of range")));
                };
                self.next()?;
                if byte {
                    Type::Byte(bits)
                } else {
                    Type::Integer(bits)
                }
            }
            Token::Punct("[") => {
                self.next()?;
                self.parse_array_vector_type(types, false)?
            }
            Token::Punct("<") => {
                self.next()?;
                if self.is_punct("{") {
                    let fields = self.parse_struct_body(types)?;
                    self.expect(">")?;
                    Type::Struct {
                        fields,
                        packed: true,
                    }
                } else {
                    self.parse_array_vector_type(types, true)?
                }
            }
            Token::Punct("{") => Type::Struct {
                fields: self.parse_struct_body(types)?,
                packed: false,
            },
            Token::ValueName(name) => {
                let name = TypeName::Named(name.to_vec());
                if !name.is_valid() {
                    return Err(self.error("Invalid type name"));
                }
                super::text_order::record(&name, Some(self.line));
                self.next()?;
                Type::Named(name)
            }
            Token::ValueId(digits) => {
                let number = digits
                    .parse::<u32>()
                    .map_err(|_| self.error("Type number out of range"))?;
                let name = TypeName::Number(number);
                super::text_order::record(&name, Some(self.line));
                self.next()?;
                Type::Named(name)
            }
            _ => return Err(self.error(format!("Expected type, got '{}'", self.t))),
        };
        let mut ty = types.intern(ty);
        // Suffixes: a function type, or the pointer spellings of old IR.
        loop {
            let suffixed = if self.is_punct("(") {
                let (parameters, variadic) = self.parse_function_type_parameters(types)?;
                Type::Function {
                    result: ty,
                    parameters,
                    variadic,
                }
            } else if self.eat_punct("*")? {
                Type::TypedPointer {
                    pointee: ty,
                    address_space: 0,
                }
            } else if self.is_keyword("addrspace") {
                // `T addrspace(N)*` of old IR.
                let address_space = self.maybe_parse_addrspace(0)?;
                self.expect("*")?;
                Type::TypedPointer {
                    pointee: ty,
                    address_space,
                }
            } else {
                return Ok(ty);
            };
            ty = types.intern(suffixed);
        }
    }

    /// The parameter list of a function type: `(types[, ...])`.
    fn parse_function_type_parameters(
        &mut self,
        types: &mut TypeTable,
    ) -> PResult<(Vec<TypeRef>, bool)> {
        self.expect("(")?;
        let mut parameters = Vec::new();
        if self.eat_punct(")")? {
            return Ok((parameters, false));
        }
        loop {
            self.error_on_eos()?;
            if self.eat_punct("...")? {
                self.expect(")")?;
                return Ok((parameters, true));
            }
            parameters.push(self.parse_type(types)?);
            if self.eat_punct(")")? {
                return Ok((parameters, false));
            }
            self.expect(",")?;
        }
    }

    /// A type, with the pointers of old IR made opaque.
    pub fn parse_type(&mut self, types: &mut TypeTable) -> PResult<TypeRef> {
        let ty = self.parse_source_type(types)?;
        Ok(Type::into_opaque_pointers(types, ty))
    }

    /// Step over one value (Python's `_parse_value` and `_parse_constant`), and return its
    /// spelling. What the value means is left to the module's resolvers.
    pub fn skip_value(&mut self) -> PResult<Cow<'a, [u8]>> {
        let start = self.start;
        self.skip_value_tokens()?;
        Ok(self.spelling(start))
    }

    fn skip_value_tokens(&mut self) -> PResult<()> {
        match &self.t {
            Token::ValueName(_)
            | Token::ValueId(_)
            | Token::Symbol(_)
            | Token::SymbolId(_)
            | Token::Integer(_)
            | Token::Float(_)
            | Token::HexDouble(_)
            | Token::FloatBits { .. }
            | Token::F0x(_) => self.next(),
            Token::Keyword(
                "true" | "false" | "null" | "none" | "undef" | "poison" | "zeroinitializer",
            ) => self.next(),
            Token::Punct("{" | "<" | "[") => self.skip_group(),
            Token::Keyword("c") => {
                self.next()?;
                if !matches!(self.t, Token::StringLiteral(_)) {
                    return Err(self.error(format!("Expected StringLiteral, got '{}'", self.t)));
                }
                self.next()
            }
            Token::Keyword("dso_local_equivalent" | "no_cfi") => {
                self.next()?;
                if !matches!(self.t, Token::Symbol(_) | Token::SymbolId(_)) {
                    return Err(self.error(format!("Expected global, got '{}'", self.t)));
                }
                self.next()
            }
            Token::Keyword("asm") => {
                // Inline assembly: its flags, the text, a comma and the constraints.
                self.next()?;
                while matches!(self.t, Token::Keyword(_) | Token::Identifier(_)) {
                    self.next()?;
                }
                for index in 0..2 {
                    if index == 1 {
                        self.expect(",")?;
                    }
                    if !matches!(self.t, Token::StringLiteral(_)) {
                        return Err(self.error(format!("Expected StringLiteral, got '{}'", self.t)));
                    }
                    self.next()?;
                }
                Ok(())
            }
            Token::Punct("!") | Token::MetadataName(_) => self.skip_metadata(),
            Token::Keyword(_) => {
                // A constant expression: its keyword and flags, then the operands in parentheses.
                if !is_constant_expression(&self.t) {
                    return Err(self.error(format!("Expected value, got '{}'", self.t)));
                }
                self.next()?;
                while !self.is_punct("(") {
                    let inrange = matches!(
                        self.t,
                        Token::Keyword("inrange") | Token::Identifier("inrange")
                    );
                    if !matches!(self.t, Token::Keyword(_) | Token::Identifier(_)) {
                        return Err(self.error(format!("Expected '(', got '{}'", self.t)));
                    }
                    self.next()?;
                    if inrange && self.is_punct("(") {
                        // `inrange(-8, 16)` of a getelementptr: a flag with its own arguments.
                        self.skip_group()?;
                    }
                }
                self.skip_group()
            }
            _ => Err(self.error(format!("Expected value, got '{}'", self.t))),
        }
    }

    /// From an opening bracket to the one that closes it.
    pub fn skip_group(&mut self) -> PResult<()> {
        let mut open: SmallVec<[&'static str; 8]> = SmallVec::new();
        loop {
            let closing = match self.t {
                Token::Punct("(") => Some(")"),
                Token::Punct("[") => Some("]"),
                Token::Punct("{") => Some("}"),
                Token::Punct("<") => Some(">"),
                _ => None,
            };
            if let Some(closing) = closing {
                open.push(closing);
            } else if let Token::Punct(p @ (")" | "]" | "}" | ">")) = self.t {
                if open.last() != Some(&p) {
                    return Err(self.error(format!("Unexpected '{p}'")));
                }
                open.pop();
            } else if self.t == Token::Eos {
                return Err(self.error("Unexpected end of stream"));
            }
            self.next()?;
            if open.is_empty() {
                return Ok(());
            }
        }
    }

    /// A metadata operand: `!N`, `!"text"`, `!{...}`, `[distinct] !Name(...)` or `!name`.
    pub fn skip_metadata(&mut self) -> PResult<()> {
        // `distinct !DILocation(...)` and its like, inline.
        if self.is_keyword("distinct") {
            self.next()?;
        }
        if let Token::MetadataName(_) = self.t {
            // `!DIExpression(...)` and its like; a bare `!name` is a named node.
            self.next()?;
            if self.is_punct("(") {
                self.skip_group()?;
            }
            return Ok(());
        }
        self.expect("!")?;
        match self.t {
            Token::Integer(_) | Token::StringLiteral(_) => self.next(),
            Token::Punct("{") => self.skip_group(),
            _ => Err(self.error(format!("Expected metadata, got '{}'", self.t))),
        }
    }
}

/// Whether `token` begins a constant expression with parenthesized operands.
fn is_constant_expression(token: &Token<'_>) -> bool {
    matches!(
        token,
        Token::Keyword(
            "getelementptr"
                | "blockaddress"
                | "ptrauth"
                | "splat"
                | "trunc"
                | "zext"
                | "sext"
                | "fptrunc"
                | "fpext"
                | "fptoui"
                | "fptosi"
                | "uitofp"
                | "sitofp"
                | "ptrtoint"
                | "ptrtoaddr"
                | "inttoptr"
                | "bitcast"
                | "addrspacecast"
                | "add"
                | "sub"
                | "mul"
                | "xor"
                | "shl"
                | "lshr"
                | "ashr"
                | "and"
                | "or"
                | "udiv"
                | "sdiv"
                | "urem"
                | "srem"
                | "fadd"
                | "fsub"
                | "fmul"
                | "fdiv"
                | "frem"
                | "icmp"
                | "fcmp"
                | "select"
                | "extractelement"
                | "insertelement"
                | "shufflevector"
                | "extractvalue"
                | "insertvalue"
        )
    )
}

/// The value of an unsigned literal: None if it is negative, Some(None) if it does not fit 64
/// bits.
fn unsigned_value(text: IntegerText<'_>) -> Option<Option<u64>> {
    match text {
        IntegerText::Decimal(digits) => {
            if digits.starts_with('-') && digits[1..].bytes().any(|b| b != b'0') {
                return None;
            }
            Some(digits.trim_start_matches('-').parse::<u64>().ok())
        }
        IntegerText::Hex { signed, digits } => {
            if signed {
                let value = text.value();
                if value < num_bigint::BigInt::from(0) {
                    return None;
                }
                return Some(u64::try_from(value).ok());
            }
            Some(u64::from_str_radix(digits, 16).ok())
        }
    }
}
