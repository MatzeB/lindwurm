use crate::bytes::{ByteStrExt, ByteString};
use crate::hash::HashMap;
use crate::ir::{BlockId, OperandId, OperandOwner, OperationId, Trait, ValueId};
use crate::mir::generic::PropsKind;
use crate::mir::*;
use crate::mir_parse::scan::{Kind, Token, scan};
use std::collections::BTreeMap;
use std::error::Error;
use std::fmt;

mod machine;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ParseError {
    pub line: usize,
    pub column: usize,
    pub message: String,
}
impl fmt::Display for ParseError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "line {}:{}: {}", self.line, self.column, self.message)
    }
}
impl Error for ParseError {}
type Result<T> = std::result::Result<T, ParseError>;
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
struct ValueName {
    text: ByteString,
    numbered: bool,
}
struct FunctionState {
    function: MIFunction,
    values: HashMap<ValueName, ValueId>,
    // The first undefined block in table order determines the diagnostic.
    blocks: crate::hash::PreviousMap<ByteString, (BlockId, bool, Token)>,
    order: Vec<BlockId>,
    deferred: Vec<(OperandId, ValueName, Token)>,
    has_context: bool,
    calls: Vec<OperationId>,
    jump_tables: Vec<(ByteString, crate::mir::JumpTable, Token)>,
}
/// The successor probabilities a terminator is written with, and whether they are profiled.
type Probabilities = Option<(Vec<u32>, bool)>;
struct Parser<'a> {
    input: &'a [u8],
    tokens: Vec<Token>,
    pos: usize,
    module: Module,
    /// The arena of the function being read, which joins the module with it.
    context: crate::mir::Context,
    aliases: HashMap<String, String>,
}
impl<'a> Parser<'a> {
    fn token(&self) -> &Token {
        &self.tokens[self.pos]
    }
    fn error(&self, message: impl Into<String>) -> ParseError {
        Self::at(self.token(), message)
    }
    fn at(t: &Token, message: impl Into<String>) -> ParseError {
        let message = match &t.kind {
            Kind::Error(scan_error) => scan_error.clone(),
            _ => message.into(),
        };
        ParseError {
            line: t.line,
            column: t.column,
            message,
        }
    }
    fn bump(&mut self) -> Token {
        let t = self.token().clone();
        if t.kind != Kind::End {
            self.pos += 1;
        }
        t
    }
    fn is(&self, c: char) -> bool {
        self.token().kind == Kind::Punct(c)
    }
    fn eat(&mut self, c: char) -> bool {
        if self.is(c) {
            self.bump();
            true
        } else {
            false
        }
    }
    fn expect(&mut self, c: char) -> Result<()> {
        if self.eat(c) {
            Ok(())
        } else {
            Err(self.error(format!("expected '{c}'")))
        }
    }
    fn word_is(&self, s: &str) -> bool {
        matches!(&self.token().kind,Kind::Word(w) if w==s)
    }
    fn eat_word(&mut self, s: &str) -> bool {
        if self.word_is(s) {
            self.bump();
            true
        } else {
            false
        }
    }
    fn name(&mut self) -> Result<String> {
        match self.bump() {
            Token {
                kind: Kind::Word(s),
                ..
            } => Ok(s),
            t @ Token {
                kind: Kind::Quoted(_),
                ..
            } => Self::text(&t),
            t => Err(Self::at(&t, "expected a name")),
        }
    }
    /// A name that holds bytes as LLVM names do: a block's, a value's or a slot's.
    fn name_bytes(&mut self) -> Result<ByteString> {
        match self.bump() {
            Token {
                kind: Kind::Word(s),
                ..
            } => Ok(s.into()),
            Token {
                kind: Kind::Quoted(s),
                ..
            } => Ok(s),
            t => Err(Self::at(&t, "expected a name")),
        }
    }
    /// A quoted token's text, which has to be UTF-8 where MIR does not hold bytes.
    fn text(t: &Token) -> Result<String> {
        match &t.kind {
            Kind::Quoted(s) => s
                .to_str()
                .map(str::to_string)
                .ok_or_else(|| Self::at(t, "quoted name is not UTF-8")),
            _ => Err(Self::at(t, "expected a quoted string")),
        }
    }
    /// `!12`, a metadata node of the module's data, by its number.
    fn metadata_number(&mut self) -> Result<crate::mir::DebugNode> {
        let token = self.bump();
        let number = match &token.kind {
            Kind::Word(word) => word.strip_prefix('!').and_then(|n| n.parse::<u64>().ok()),
            _ => None,
        };
        let number = number.ok_or_else(|| Self::at(&token, "expected a metadata node number"))?;
        Ok(crate::mir::DebugNode {
            id: None,
            number: Some(number),
        })
    }
    /// `name [!1, !2]`, or nothing.
    fn metadata_numbers(&mut self, name: &str) -> Result<Vec<crate::mir::DebugNode>> {
        let mut found = Vec::new();
        if self.eat_word(name) {
            self.expect('[')?;
            while !self.eat(']') {
                found.push(self.metadata_number()?);
                if !self.eat(',') {
                    self.expect(']')?;
                    break;
                }
            }
        }
        Ok(found)
    }
    fn pseudo_probe(&mut self) -> Result<crate::mir::pseudo_probe::PseudoProbe> {
        crate::mir::pseudo_probe::PseudoProbe::parse(&self.quoted()?).map_err(|e| self.error(&e))
    }
    fn quoted(&mut self) -> Result<String> {
        let t = self.bump();
        Self::text(&t)
    }
    /// A quoted token's bytes.
    fn quoted_bytes(&mut self) -> Result<ByteString> {
        match self.bump() {
            Token {
                kind: Kind::Quoted(s),
                ..
            } => Ok(s),
            t => Err(Self::at(&t, "expected a quoted string")),
        }
    }
    /// The lines after the `{` just read up to one holding only `}`, unscanned, for a block
    /// in another language. Scanning continues after that line.
    fn raw_block(&mut self) -> Result<String> {
        let open = self.tokens[self.pos - 1].clone();
        let rest = &self.input[open.start + 1..];
        let line_end = rest.iter().position(|&b| b == b'\n');
        if line_end.is_none_or(|n| !rest[..n].trim_text().is_empty()) {
            return Err(Self::at(&open, "expected the end of the line after '{'"));
        }
        let body_start = open.start + 1 + line_end.unwrap() + 1;
        let mut offset = body_start;
        let mut line = open.line + 1;
        loop {
            if offset >= self.input.len() {
                return Err(Self::at(
                    &open,
                    "missing '}' alone on a line to end the block",
                ));
            }
            let end = self.input[offset..]
                .iter()
                .position(|&b| b == b'\n')
                .map_or(self.input.len(), |n| offset + n);
            if self.input[offset..end].trim_text() == b"}" {
                // Text in another language is UTF-8: the printer writes its bytes escaped.
                let text = std::str::from_utf8(&self.input[body_start..offset])
                    .map_err(|_| Self::at(&open, "a block that is not UTF-8"))?
                    .to_string();
                // Resume after the closing line, keeping its line number.
                let resume = end.min(self.input.len());
                let mut tokens = crate::mir_parse::scan::scan_from(self.input, resume, line, 1);
                self.tokens.truncate(self.pos);
                self.tokens.append(&mut tokens);
                return Ok(text);
            }
            offset = end + 1;
            line += 1;
        }
    }
    /// The text up to the end of the line after the word just read, unscanned, for text in
    /// another language. Scanning continues at the end of the line.
    fn rest_of_line(&mut self) -> Result<String> {
        let word = &self.tokens[self.pos - 1];
        let from = word.start
            + match &word.kind {
                Kind::Word(text) => text.len(),
                _ => 1,
            };
        let end = self.input[from..]
            .iter()
            .position(|&b| b == b'\n')
            .map_or(self.input.len(), |n| from + n);
        let line = word.line;
        let column = word.column + (from - word.start);
        // Text in another language is UTF-8: the printer writes its bytes escaped.
        let text = std::str::from_utf8(self.input[from..end].trim_text())
            .map_err(|_| Self::at(word, "a line that is not UTF-8"))?
            .to_string();
        self.tokens.truncate(self.pos);
        self.tokens.append(&mut crate::mir_parse::scan::scan_from(
            self.input,
            end,
            line,
            column + (end - from),
        ));
        Ok(text)
    }
    fn skip_lines(&mut self) {
        while self.token().kind == Kind::Newline {
            self.bump();
        }
    }
    fn end_line(&mut self) -> Result<()> {
        if matches!(self.token().kind, Kind::Newline | Kind::End) || self.is('}') {
            self.skip_lines();
            Ok(())
        } else {
            Err(self.error("expected end of line"))
        }
    }
    fn value_name(&mut self) -> Result<ValueName> {
        self.expect('%')?;
        let t = self.bump();
        match t.kind.clone() {
            Kind::Word(text) => {
                let numbered = !text.is_empty() && text.bytes().all(|b| b.is_ascii_digit());
                if !numbered && !crate::mir_parse::scan::simple_name(text.as_bytes()) {
                    return Err(Self::at(&t, "invalid SSA name"));
                }
                Ok(ValueName {
                    text: text.into(),
                    numbered,
                })
            }
            Kind::Quoted(text) => Ok(ValueName {
                text,
                numbered: false,
            }),
            _ => Err(Self::at(&t, "expected an SSA name after '%'")),
        }
    }
    fn define(&mut self, s: &mut FunctionState, name: ValueName, value: ValueId) -> Result<()> {
        if s.values.contains_key(&name) {
            return Err(self.error(format!("'%{}' is defined twice", name.text.escaped())));
        }
        if name.numbered {
            self.context
                .set_numbered_value_name(value, name.text.clone());
        } else {
            self.context.set_value_name(value, name.text.clone());
        }
        s.values.insert(name, value);
        Ok(())
    }
    /// `jump_tables { 0: ^dispatch, 0, 1, 2 }`: the outgoing edge of each table position.
    fn jump_tables(&mut self, s: &mut FunctionState) -> Result<()> {
        self.expect('{')?;
        self.skip_lines();
        let mut seen = crate::hash::HashSet::default();
        while !self.is('}') {
            let index = self.u64()?;
            if !seen.insert(index) {
                return Err(self.error("invalid or duplicate jump-table ID"));
            }
            self.expect(':')?;
            self.expect('^')?;
            let token = self.token().clone();
            let name = self.name_bytes()?;
            let mut entries = Vec::new();
            while self.eat(',') {
                entries.push(self.u64()? as usize);
            }
            s.jump_tables.push((
                name,
                crate::mir::JumpTable {
                    key: index as usize,
                    entries,
                },
                token,
            ));
            self.end_line()?;
            self.skip_lines();
        }
        self.expect('}')?;
        self.end_line()?;
        Ok(())
    }
    fn block_named(&mut self, s: &mut FunctionState, name: ByteString, t: Token) -> BlockId {
        if let Some(&(b, _, _)) = s.blocks.get(&name) {
            return b;
        }
        let b = self
            .context
            .add_block(s.function.body, name.clone(), BlockProperties::default());
        s.blocks.insert(name, (b, false, t));
        b
    }
    fn angle_text(&mut self) -> Result<String> {
        self.expect('<')?;
        let start = self.token().start;
        let mut depth = 1;
        while self.token().kind != Kind::End {
            if self.is('<') {
                depth += 1;
            }
            if self.is('>') {
                depth -= 1;
                if depth == 0 {
                    let end = self.token().start;
                    self.bump();
                    let text = std::str::from_utf8(self.input[start..end].trim_text())
                        .map_err(|_| self.error("a type parameter that is not UTF-8"))?;
                    if text.is_empty() {
                        return Err(self.error("empty type parameter"));
                    }
                    // A quoted type string reads its escapes as every quoted string does
                    // (`\HH` included), so it holds the text Python's scanner gives.
                    if let [
                        Token {
                            kind: Kind::Quoted(decoded),
                            ..
                        },
                        Token {
                            kind: Kind::End, ..
                        },
                    ] = &crate::mir_parse::scan::scan(text.as_bytes())[..]
                        && let Some(decoded) = decoded.to_str()
                    {
                        // The quoted text of a `str` is UTF-8.
                        return Ok(crate::mir_parse::scan::quote_string(decoded).to_text());
                    }
                    return Ok(text.to_string());
                }
            }
            self.bump();
        }
        Err(self.error("unterminated type parameter"))
    }
    /// A machine constraint after `x.`: a fixed register (`rdi`, `rdi<sub_32bit>`) or a register
    /// class with its parameters (`gr64<sub_32bit>`, `vr128<in x.vr256>`,
    /// `gr64<early_clobber>[x.rax]`).
    fn machine_constraint(&mut self, name: &str) -> Result<Type> {
        use crate::x86::registers::{Register, RegisterClass, SubRegIndex};
        let subregister = |p: &mut Self, word: &str| {
            SubRegIndex::by_name(word)
                .ok_or_else(|| p.error(format!("unknown subregister index '{word}'")))
        };
        if let Some(register) = Register::by_text_name(name) {
            // A result may be marked early-clobber, after its subregister index.
            let mut subreg = None;
            let mut early_clobber = false;
            while !early_clobber && self.eat('<') {
                let word = self.name()?;
                if word == "early_clobber" {
                    early_clobber = true;
                } else if subreg.is_none() {
                    subreg = Some(subregister(self, &word)?);
                } else {
                    return Err(self.error("expected 'early_clobber' after the subregister index"));
                }
                self.expect('>')?;
            }
            return Ok(Type::Register(FixedRegister {
                register,
                subregister: subreg,
                early_clobber,
            }));
        }
        let Some(class) = RegisterClass::by_text_name(name) else {
            return Err(self.error(format!(
                "unknown register class 'x.{name}'; use a qualified name such as 'x.gr64'"
            )));
        };
        let mut constraint = ClassConstraint::new(class);
        while self.eat('<') {
            let word = self.name()?;
            match word.as_str() {
                "early_clobber" => constraint.early_clobber = true,
                "in" => {
                    let outer = self.name()?;
                    constraint.outer = outer
                        .strip_prefix("x.")
                        .and_then(RegisterClass::by_text_name)
                        .map(Some)
                        .ok_or_else(|| self.error(format!("unknown register class '{outer}'")))?;
                }
                _ => constraint.subregister = Some(subregister(self, &word)?),
            }
            self.expect('>')?;
        }
        if self.eat('[') {
            let word = self.name()?;
            let register = word
                .strip_prefix("x.")
                .and_then(Register::by_text_name)
                .ok_or_else(|| self.error(format!("unknown register '{word}'")))?;
            if !class.contains(register) {
                return Err(self.error(format!(
                    "register 'x.{}' is not in class 'x.{name}'",
                    register.text_name()
                )));
            }
            constraint.assigned = Some(register);
            self.expect(']')?;
        }
        Ok(Type::Class(constraint))
    }
    fn ty(&mut self) -> Result<Type> {
        let name = self.name()?;
        let ty = match name.as_str() {
            "state" => Type::State,
            "anti_dependency" => Type::AntiDependency,
            "stack_address" => Type::StackAddress,
            "contents" => {
                self.expect('(')?;
                let slot = self.name_bytes()?;
                self.expect(')')?;
                Type::StackContents(slot)
            }
            "llvm" => Type::Llvm(self.angle_text()?),
            _ if name.starts_with("x.") => return self.machine_constraint(&name[2..]),
            _ if name.starts_with('i') && name[1..].bytes().all(|b| b.is_ascii_digit()) => {
                let bits: u32 = name[1..]
                    .parse()
                    .map_err(|_| self.error("invalid integer width"))?;
                if bits == 0 {
                    return Err(self.error("integer width must be positive"));
                }
                let source = if self.is('<') {
                    let s = self.angle_text()?;
                    if s == name { None } else { Some(s) }
                } else {
                    None
                };
                Type::Scalar {
                    bits,
                    source,
                    extension: None,
                }
            }
            "ptr" | "half" | "bfloat" | "float" | "double" | "fp128" | "x86_fp80" | "ppc_fp128" => {
                Type::Llvm(name)
            }
            _ => {
                return Err(self.error(format!(
                    "unsupported type '{name}'; target register types are outside this phase"
                )));
            }
        };
        if self.is('[') {
            self.bump();
            let mut register: Option<String> = None;
            let mut extension: Option<Extension> = None;
            loop {
                let item = self.name()?;
                if let Some(name) = item.strip_prefix("x.") {
                    register = Some(name.to_string());
                } else if let Some(kind) = match item.as_str() {
                    "signext" => Some(crate::mir::ExtensionKind::Sign),
                    "zeroext" => Some(crate::mir::ExtensionKind::Zero),
                    "bothext" => Some(crate::mir::ExtensionKind::Both),
                    _ => None,
                } {
                    self.expect('=')?;
                    let extent = self.u64()? as u32;
                    let source = ty.logical_bits().filter(|&bits| bits <= extent);
                    let Some(source_bits) = source else {
                        return Err(self.error("invalid extension width or source type"));
                    };
                    extension = Some(Extension {
                        kind,
                        source_bits,
                        extent_bits: extent,
                    });
                } else {
                    return Err(self.error(format!("unknown extension '{item}'")));
                }
                if !self.eat(',') {
                    self.expect(']')?;
                    break;
                }
            }
            // A carrier may declare its extension without a register.
            let Some(register) = register else {
                return match ty {
                    Type::Scalar { bits, source, .. } => Ok(Type::Scalar {
                        bits,
                        source,
                        extension,
                    }),
                    _ => Err(self.error("an extension without a register needs a carrier")),
                };
            };
            return Ok(Type::Fixed(
                Box::new(ty),
                Constraint {
                    register,
                    extension,
                },
            ));
        }
        Ok(ty)
    }
    fn data(&mut self, depth: usize) -> Result<DataValue> {
        if depth > 128 {
            return Err(self.error("data nesting exceeds 128 levels"));
        }
        self.skip_lines();
        if self.eat('@') {
            return Ok(DataValue::Symbol(self.name_bytes()?));
        }
        if self.eat('$') {
            let spelling = self.name()?;
            let Some((alias, name)) = spelling.split_once('.') else {
                return Err(self.error("symbolic constants require an imported dialect alias"));
            };
            if self.aliases.get(alias).map(String::as_str) != Some("generic") {
                return Err(self.error("unknown generic constant dialect alias"));
            }
            return Ok(DataValue::Enum(format!("g.{name}")));
        }
        if self.eat('{') {
            let mut object = BTreeMap::new();
            self.skip_lines();
            while !self.eat('}') {
                let key = self.name()?;
                self.expect(':')?;
                let value = self.data(depth + 1)?;
                if object.insert(key, value).is_some() {
                    return Err(self.error("duplicate object key"));
                }
                self.skip_lines();
                if !self.eat(',') {
                    self.expect('}')?;
                    break;
                }
                self.skip_lines();
            }
            return Ok(DataValue::Object(object));
        }
        for (open, close) in [('[', ']'), ('(', ')')] {
            if self.eat(open) {
                let mut values = Vec::new();
                self.skip_lines();
                while !self.eat(close) {
                    values.push(self.data(depth + 1)?);
                    self.skip_lines();
                    if !self.eat(',') {
                        self.expect(close)?;
                        break;
                    }
                    self.skip_lines();
                }
                return Ok(if open == '[' {
                    DataValue::List(values)
                } else {
                    DataValue::Tuple(values)
                });
            }
        }
        let token = self.token().clone();
        match &token.kind {
            Kind::Quoted(_) => Ok(DataValue::String(self.quoted_bytes()?)),

            Kind::Word(s) if s == "null" || s == "true" || s == "false" => {
                self.bump();
                Ok(match s.as_str() {
                    "null" => DataValue::Null,
                    "true" => DataValue::Bool(true),
                    _ => DataValue::Bool(false),
                })
            }
            Kind::Word(s) if numeric(s) => {
                let s = s.clone();
                self.bump();
                Ok(DataValue::Number(s))
            }
            Kind::Word(s)
                if [
                    "inf", "-inf", "qnan", "-qnan", "nan", "-nan", "snan", "-snan",
                ]
                .contains(&s.as_str()) =>
            {
                let mut s = s.clone();
                self.bump();
                if self.eat('(') {
                    let payload = self.name()?;
                    self.expect(')')?;
                    s = format!("{s}({payload})");
                }
                Ok(DataValue::Number(s))
            }
            Kind::QuotedBytes(data) => {
                let data = data.clone();
                self.bump();
                Ok(DataValue::Bytes(data))
            }
            Kind::Word(s) if s == "bytes" && self.tokens[self.pos + 1].kind == Kind::Punct('(') => {
                Err(self.error("byte strings are written b\"...\", not 'bytes(\"...\")'"))
            }
            Kind::Word(s)
                if s.starts_with(|c: char| c.is_ascii_uppercase())
                    && self.tokens[self.pos + 1].kind == Kind::Punct('(') =>
            {
                let name = s.clone();
                self.bump();
                self.bump();
                let mut fields = Vec::new();
                self.skip_lines();
                while !self.eat(')') {
                    let key = self.name()?;
                    self.expect('=')?;
                    fields.push((key, self.data(depth + 1)?));
                    self.skip_lines();
                    if !self.eat(',') {
                        self.expect(')')?;
                        break;
                    }
                    self.skip_lines();
                }
                Ok(DataValue::Constructor(name, fields))
            }
            Kind::Word(s)
                if s == "ptr"
                    && matches!(&self.tokens[self.pos + 1].kind, Kind::Word(w) if w == "addrspace") =>
            {
                // A global outside address space 0 says its type: `ptr addrspace(1) @name`.
                self.bump();
                self.bump();
                self.expect('(')?;
                let space = self.name()?;
                self.expect(')')?;
                self.skip_lines();
                if !self.eat('@') {
                    return Err(self.error("expected a symbol after the pointer type"));
                }
                Ok(DataValue::TypedSymbol(
                    format!("ptr addrspace({space})"),
                    self.name_bytes()?,
                ))
            }
            Kind::Word(s) if s == "llvm" || s == "ptr" || s.starts_with('i') => {
                Ok(DataValue::Type(self.ty()?))
            }
            _ => Err(Self::at(
                &token,
                "expected a number, string, boolean, null, type, symbol, or data collection",
            )),
        }
    }
    /// The `[...]` list after an operation name: a payload (constants and globals), keyed
    /// attributes and the successor probabilities of a terminator.
    /// The `[key=value, ...]` list of an x86 preparation operation, if it has one.
    fn x86_attributes(&mut self) -> Result<OperationProperties> {
        if !self.eat('[') {
            return Ok(OperationProperties::new(GenericProps::Plain(
                generic::Plain,
            )));
        }
        let mut map = BTreeMap::new();
        self.skip_lines();
        while !self.eat(']') {
            let key = self.name()?;
            self.expect('=')?;
            let value = self.data(0)?;
            map.insert(key, value);
            self.skip_lines();
            if !self.eat(',') {
                self.expect(']')?;
                break;
            }
            self.skip_lines();
        }
        Ok(OperationProperties::new(GenericProps::from(
            generic::LlvmSource {
                payload: DataValue::Null,
                attributes: map,
            },
        )))
    }
    fn attributes(&mut self, op: GenericOp) -> Result<(OperationProperties, Probabilities)> {
        let start = self.token().clone();
        let mut payload = None;
        let mut map = BTreeMap::new();
        let mut probabilities = None;
        let mut profiled = false;
        // `g.arbitrary [state]` or `g.arbitrary [x.gr64]`: a bare register class, none for the
        // state type.
        if op == GenericOp::Arbitrary
            && self.is('[')
            && self.tokens[self.pos + 2].kind == Kind::Punct(']')
            && let Kind::Word(word) = &self.tokens[self.pos + 1].kind
            && (word == "state" || word.starts_with("x."))
        {
            let class = if word == "state" {
                None
            } else {
                Some(
                    crate::x86::registers::RegisterClass::by_text_name(&word[2..])
                        .ok_or_else(|| self.error(format!("unknown register class '{word}'")))?,
                )
            };
            for _ in 0..3 {
                self.bump();
            }
            return Ok((
                OperationProperties::new(generic::Arbitrary {
                    register_class: class,
                }),
                None,
            ));
        }
        if self.eat('[') {
            self.skip_lines();
            while !self.eat(']') {
                let keyed = matches!(&self.token().kind, Kind::Word(_))
                    && self.tokens[self.pos + 1].kind == Kind::Punct('=');
                if keyed {
                    let key = self.name()?;
                    self.expect('=')?;
                    if key == "profiled" && op != GenericOp::Select && op.is_terminator() {
                        // A terminator's `profiled` marks its probabilities; a select's is a
                        // field.
                        let DataValue::Bool(value) = self.data(0)? else {
                            return Err(self.error("'profiled=true' requires probabilities"));
                        };
                        profiled = value;
                    } else if key == "probabilities" && op != GenericOp::Select {
                        if probabilities.is_some() {
                            return Err(self.error("duplicate probabilities"));
                        }
                        let DataValue::Tuple(values) = self.data(0)? else {
                            return Err(self.error("probabilities require a tuple"));
                        };
                        probabilities = Some(
                            values
                                .into_iter()
                                .map(|v| {
                                    let DataValue::Number(s) = v else {
                                        return Err(
                                            self.error("probabilities must be unsigned integers")
                                        );
                                    };
                                    unsigned(&s)
                                        .and_then(|n| u32::try_from(n).ok())
                                        .ok_or_else(|| self.error("probability does not fit u32"))
                                })
                                .collect::<Result<Vec<_>>>()?,
                        );
                    } else {
                        let key = match key.as_str() {
                            "operation_bits" => {
                                return Err(self.error(
                                    "the width an operation computes in is written 'bits=32'",
                                ));
                            }
                            "bits" => "operation_bits".to_string(),
                            _ => key,
                        };
                        let value = self.data(0)?;
                        if map.insert(key, value).is_some() {
                            return Err(self.error("duplicate operation attribute"));
                        }
                    }
                } else {
                    if payload.is_some() || !map.is_empty() || probabilities.is_some() {
                        return Err(self.error("payload must come first and appear once"));
                    }
                    payload = Some(self.data(0)?);
                }
                self.skip_lines();
                if !self.eat(',') {
                    self.expect(']')?;
                    break;
                }
                self.skip_lines();
            }
        }
        let fail = |message: String| Self::at(&start, message);
        if op == GenericOp::ThreadLocal
            && !self.module.data_blocks.is_empty()
            && let Some(DataValue::Symbol(name) | DataValue::TypedSymbol(_, name)) = &payload
        {
            // Read data lazily for TLS validation. The driver reuses it.
            if self.module.data.is_none() {
                self.module.data = Some(
                    self.module
                        .read_data_blocks()
                        .map_err(|err| fail(err.message))?,
                );
            }
            let data = self.module.data.as_ref().unwrap();
            if let Some(symbol) = data.named_global(name.as_bytes()) {
                // Python diagnoses the symbol at the token following the payload.
                let symbol_error = |message: String| {
                    let next = self.tokens[self.pos..]
                        .iter()
                        .find(|t| t.kind != Kind::Newline)
                        .unwrap_or(&start);
                    Self::at(next, message)
                };
                if !map.is_empty() {
                    return Err(symbol_error(format!(
                        "the attributes of @{} are in the data block",
                        name.escaped()
                    )));
                }
                if data
                    .value(symbol)
                    .ok()
                    .and_then(|v| crate::isel::thread_local::tls_properties(data, v.kind))
                    .is_none()
                {
                    return Err(symbol_error(format!(
                        "@{} is not thread-local",
                        name.escaped()
                    )));
                }
            }
        }
        let generic = match op.info().props {
            PropsKind::IConst => match payload {
                Some(DataValue::Number(text)) if map.is_empty() => text
                    .parse()
                    .map(|value| GenericProps::from(generic::IConst { value }))
                    .map_err(|_| fail("g.iconst takes an integer".into()))?,
                _ => return Err(fail("g.iconst takes an integer".into())),
            },
            PropsKind::FConst => match payload {
                Some(DataValue::Number(text)) if map.is_empty() => {
                    GenericProps::FConst(generic::FConst { text })
                }
                _ => return Err(fail("g.fconst takes a floating-point value".into())),
            },
            PropsKind::LlvmSource => GenericProps::from(generic::LlvmSource {
                payload: payload.unwrap_or(DataValue::Null),
                attributes: map,
            }),
            PropsKind::Plain if map.is_empty() && payload.is_none() => {
                GenericProps::Plain(generic::Plain)
            }
            kind => {
                if payload.is_some() {
                    return Err(fail(format!("g.{} takes no payload", op.spelling())));
                }
                // Builtins live in LLVM's namespace or the target dialect's.
                if matches!(op, GenericOp::BuiltinCall | GenericOp::BuiltinCallBr)
                    && !matches!(map.get("callee_name"), Some(DataValue::String(name))
                        if name.starts_with(b"llvm.") || name.starts_with(b"x86."))
                {
                    return Err(self.error(
                        "builtin call requires an LLVM intrinsic or target builtin callee_name",
                    ));
                }
                let mut record = GenericProps::from_attributes(kind, map).map_err(fail)?;
                self.module.alias_fact_pool.intern_record(&mut record);
                self.module.call_attribute_pool.intern_record(&mut record);
                record
            }
        };
        if profiled && probabilities.is_none() {
            return Err(self.error("'profiled=true' requires probabilities"));
        }
        Ok((
            OperationProperties::new(generic),
            probabilities.map(|p| (p, profiled)),
        ))
    }
    fn operation(&mut self, s: &mut FunctionState, block: BlockId) -> Result<()> {
        let mut results = Vec::new();
        if self.is('%') {
            loop {
                let name = self.value_name()?;
                self.expect(':')?;
                let ty = self.ty()?;
                results.push((name, ty));
                if !self.eat(',') {
                    break;
                }
            }
            self.expect('=')?;
        }
        let spelling = self.name()?;
        let Some((alias, mnemonic)) = spelling.split_once('.') else {
            return Err(self.error("operation requires an imported dialect alias, e.g. g.add"));
        };
        let dialect = self.aliases.get(alias).map(String::as_str);
        let mut machine = None;
        let ((opcode, properties), probabilities) = match dialect {
            Some("generic") => {
                let generic_op = GenericOp::from_spelling(mnemonic)
                    .ok_or_else(|| self.error(format!("unknown generic operation '{mnemonic}'")))?;
                let (properties, probabilities) = self.attributes(generic_op)?;
                ((generic_op.id(), properties), probabilities)
            }
            Some("x86") => {
                if let Some(x86_op) = crate::mir::x86_ops::X86Op::from_spelling(mnemonic) {
                    ((x86_op.id(), self.x86_attributes()?), None)
                } else if let Some(instruction) =
                    crate::x86::instructions::Opcode::by_name(mnemonic)
                {
                    let id = crate::mir::x86_instructions::instruction_op(
                        &mut self.context,
                        instruction,
                    );
                    machine = Some(instruction);
                    let (properties, probabilities) = self.machine_properties(instruction)?;
                    ((id, properties), probabilities)
                } else if let Some((_, reason)) = crate::x86::instructions::UNSUPPORTED
                    .iter()
                    .find(|(name, _)| *name == mnemonic)
                {
                    return Err(self.error(format!(
                        "x86 instruction '{mnemonic}' is not modeled: {reason}"
                    )));
                } else {
                    return Err(self.error(format!("unknown x86 operation '{mnemonic}'")));
                }
            }
            _ => {
                return Err(self.error(format!("unknown or unsupported dialect alias '{alias}'")));
            }
        };
        let op = self.context.add_operation(block, opcode, properties);
        // The probabilities are written with the terminator and belong to its block.
        if let Some((probabilities, profiled)) = probabilities {
            crate::mir::set_successor_probabilities(
                &mut self.context,
                block,
                Some(probabilities),
                profiled,
            );
        }
        if let Some(properties) = self.context.properties_mut::<OperationProperties>(op)
            && properties.generic().num_arguments() == Some(-1)
        {
            s.calls.push(op);
        }
        for (index, (name, mut ty)) in results.into_iter().enumerate() {
            // A result the opcode writes early is marked so whether the text says it or not, as
            // the operand ties come from the opcode.
            if let Some(instruction) = machine
                && matches!(ty, Type::Class(_) | Type::Register(_))
                && instruction.info().operands().iter().any(|spec| {
                    matches!(*spec, crate::x86::instructions::OperandSpec::WriteRegister {
                        result, early_clobber: true, ..
                    } if usize::from(result) == index)
                })
            {
                match &mut ty {
                    Type::Class(constraint) => constraint.early_clobber = true,
                    Type::Register(fixed) => fixed.early_clobber = true,
                    _ => {}
                }
            }
            let result = self.context.add_result(op, ty);
            self.define(s, name, result)?;
        }
        if !matches!(self.token().kind, Kind::Newline | Kind::End) && !self.is('}') {
            loop {
                let token = self.token().clone();
                if self.eat('$') {
                    if !self.eat_word("INVALID_VALUE") {
                        return Err(
                            self.error("only $INVALID_VALUE is supported as a bare operand")
                        );
                    }
                    add_mi_operand(&mut self.context, op, None, None);
                } else {
                    let name = self.value_name()?;
                    let constraint = if self.eat(':') {
                        Some(self.ty()?)
                    } else {
                        None
                    };
                    let operand = add_mi_operand(&mut self.context, op, None, constraint);
                    s.deferred.push((operand, name, token));
                }
                if !self.eat(',') {
                    break;
                }
            }
        }
        if machine.is_some_and(|m| {
            m == crate::x86::instructions::INLINEASM || m == crate::x86::instructions::INLINEASM_BR
        }) {
            crate::x86::inline_asm::drop_implied_spellings(&mut self.context, op);
        }
        self.end_line()
    }
    fn edge(&mut self, s: &mut FunctionState, block: BlockId) -> Result<()> {
        self.expect('>')?;
        self.expect('^')?;
        let token = self.token().clone();
        let name = self.name_bytes()?;
        let dest = self.block_named(s, name, token);
        let edge = self.context.add_successor(block, dest, &[]);
        if !matches!(self.token().kind, Kind::Newline | Kind::End) && !self.is('}') {
            loop {
                let token = self.token().clone();
                let operand = self.context.add_operand(OperandOwner::Edge(edge), None);
                if self.eat('$') {
                    if !self.eat_word("INVALID_VALUE") {
                        return Err(self.error("expected INVALID_VALUE"));
                    }
                } else {
                    let name = self.value_name()?;
                    s.deferred.push((operand, name, token));
                }
                if !self.eat(',') {
                    break;
                }
            }
        }
        self.end_line()
    }
    fn block(&mut self, s: &mut FunctionState) -> Result<()> {
        self.expect('^')?;
        let token = self.token().clone();
        let name = self.name_bytes()?;
        let block = self.block_named(s, name.clone(), token);
        if s.blocks[&name].1 {
            return Err(self.error(format!("block '{}' is defined twice", name.escaped())));
        }
        s.blocks.get_mut(&name).unwrap().1 = true;
        s.order.push(block);
        if self.eat('(') {
            while !self.eat(')') {
                let name = self.value_name()?;
                self.expect(':')?;
                let ty = self.ty()?;
                let arg = self.context.add_argument(block, ty);
                self.define(s, name, arg)?;
                if !self.eat(',') {
                    self.expect(')')?;
                    break;
                }
            }
        }
        let mut props = BlockProperties::default();
        if self.eat_word("align") {
            self.expect('=')?;
            props.alignment = self
                .u64()?
                .try_into()
                .map_err(|_| self.error("alignment does not fit u32"))?;
            if !props.alignment.is_power_of_two() {
                return Err(self.error("block alignment must be a positive power of two"));
            }
        }
        if self.eat_word("line_run") {
            self.expect('=')?;
            props.line_run = self
                .u64()?
                .try_into()
                .map_err(|_| self.error("the blocks of a line run do not fit u32"))?;
        }
        props.landing_pad = self.eat_word("landing_pad");
        if props.landing_pad && self.is('(') {
            // The actions are text in another language, up to the closing parenthesis.
            let open = self.tokens[self.pos].clone();
            let mut depth = 0;
            let mut end = open.start;
            for (offset, &c) in self.input[open.start..].iter().enumerate() {
                match c {
                    b'(' => depth += 1,
                    b')' => {
                        depth -= 1;
                        if depth == 0 {
                            end = open.start + offset;
                            break;
                        }
                    }
                    b'\n' => return Err(Self::at(&open, "unterminated landing pad actions")),
                    _ => {}
                }
            }
            // Text in another language is UTF-8: the printer writes its bytes escaped.
            props.landing_pad_actions = Some(
                std::str::from_utf8(&self.input[open.start + 1..end])
                    .map_err(|_| Self::at(&open, "landing pad actions that are not UTF-8"))?
                    .to_string(),
            );
            let resume = end + 1;
            self.tokens.truncate(self.pos);
            let column = open.column + (resume - open.start);
            self.tokens.append(&mut crate::mir_parse::scan::scan_from(
                self.input, resume, open.line, column,
            ));
        }
        props.no_edge_hoist = self.eat_word("no_edge_hoist");
        props.abnormal_entry = self.eat_word("abnormal_entry");
        if self.eat_word("block_address") {
            self.expect('=')?;
            props.block_address = Some(self.quoted()?);
        }
        if self.eat_word("irr_loop_weight") {
            self.expect('=')?;
            props.irr_loop_weight = Some(self.u64()?);
        }
        if self.eat_word("pseudo_probes") {
            self.expect('=')?;
            self.expect('(')?;
            loop {
                props.pseudo_probes.0.push(self.pseudo_probe()?);
                if !self.eat(',') {
                    break;
                }
            }
            self.expect(')')?;
        }
        *self.context.block_properties_mut(block) = props;
        self.expect(':')?;
        self.end_line()?;
        while !self.is('^')
            && !self.is('}')
            && !self.word_is("frame")
            && !self.word_is("jump_tables")
        {
            if self.token().kind == Kind::End {
                return Err(self.error("unterminated function body"));
            }
            let terminated = self
                .context
                .block(block)
                .terminator()
                .is_some_and(|o| self.context.has_trait(o, &Trait::Terminator));
            if self.is('>') {
                if !terminated {
                    return Err(self.error("edge must follow a terminator"));
                }
                self.edge(s, block)?;
            } else {
                if terminated {
                    return Err(
                        self.error("operation after terminator; expected an edge or block label")
                    );
                }
                self.operation(s, block)?;
            }
        }
        Ok(())
    }
    fn u64(&mut self) -> Result<u64> {
        let s = self.name()?;
        unsigned(&s).ok_or_else(|| self.error("expected an unsigned 64-bit integer"))
    }
    fn i64(&mut self) -> Result<i64> {
        let s = self.name()?;
        s.parse()
            .map_err(|_| self.error("expected a signed 64-bit integer"))
    }
    fn array_class(&mut self) -> Result<u8> {
        let token = self.bump();
        if let Kind::Word(text) = &token.kind {
            match unsigned(text) {
                Some(rank @ (1 | 2)) => return Ok(rank as u8),
                None if text.parse::<num_bigint::BigInt>().is_err() => {}
                _ => return Err(self.error("expected array protection class 1 or 2")),
            }
        }
        let got = String::from_utf8_lossy(&self.input[token.start..self.token().start]);
        Err(Self::at(
            &token,
            format!(
                "expected the array protection class, got '{}'",
                got.trim_end()
            ),
        ))
    }
    fn frame(&mut self, s: &mut FunctionState) -> Result<()> {
        self.expect('{')?;
        self.skip_lines();
        while !self.eat('}') {
            let name = self.name_bytes()?;
            if name.as_bytes() == b"size" && self.eat('=') {
                s.function.frame_size = self.u64()?;
            } else {
                self.expect(':')?;
                if !self.eat_word("size") {
                    return Err(self.error("expected size"));
                }
                self.expect('=')?;
                let size = self.u64()?;
                self.expect(',')?;
                if !self.eat_word("align") {
                    return Err(self.error("expected align"));
                }
                self.expect('=')?;
                let alignment = self.u64()?;
                if !alignment.is_power_of_two() {
                    return Err(self.error("stack alignment must be a positive power of two"));
                }
                let mut slot = StackObject::new(name, size, alignment);
                while self.eat(',') {
                    let key = self.name()?;
                    self.expect('=')?;
                    match key.as_str() {
                        "incoming" => slot.incoming_offset = Some(self.i64()?),
                        "outgoing" => slot.outgoing_offset = Some(self.i64()?),
                        "offset" => slot.offset = Some(self.i64()?),
                        "lifetime_scoped" => {
                            slot.lifetime_scoped = match self.name()?.as_str() {
                                "true" => true,
                                "false" => false,
                                _ => return Err(self.error("expected true or false")),
                            }
                        }
                        "pushed" => {
                            if !self.eat('$') {
                                return Err(self.error("expected a register such as '$x.rbx'"));
                            }
                            let name = self.name()?;
                            slot.pushed = name
                                .strip_prefix("x.")
                                .and_then(crate::x86::registers::Register::by_text_name);
                            if slot.pushed.is_none() {
                                return Err(self.error(format!("unknown register '{name}'")));
                            }
                        }
                        "pushed_store" => {
                            slot.pushed_store = match self.name()?.as_str() {
                                "true" => true,
                                "false" => false,
                                _ => return Err(self.error("expected true or false")),
                            }
                        }
                        "protector" => {
                            slot.protector = match self.name()?.as_str() {
                                "true" => true,
                                "false" => false,
                                _ => return Err(self.error("expected true or false")),
                            }
                        }
                        "does_not_escape" => {
                            slot.does_not_escape = match self.name()?.as_str() {
                                "true" => true,
                                "false" => false,
                                _ => return Err(self.error("expected true or false")),
                            }
                        }
                        "protected_array" => slot.protected_array = self.array_class()?,
                        "model" => {
                            slot.model = match self.name()?.as_str() {
                                "opaque" => StackModel::Opaque,
                                "direct" => StackModel::DirectAccesses,
                                "ssa" => StackModel::ContentsSSA,
                                _ => return Err(self.error("unknown stack model")),
                            }
                        }
                        _ => return Err(self.error(format!("unsupported stack property '{key}'"))),
                    }
                }
                if s.function.stack_objects.iter().any(|o| o.name == slot.name) {
                    return Err(self.error("duplicate stack object"));
                }
                s.function.stack_objects.push(slot);
            }
            self.end_line()?;
        }
        self.end_line()
    }
    fn function(&mut self) -> Result<()> {
        if !self.eat_word("func") {
            return Err(self.error("expected func"));
        }
        self.expect('@')?;
        let name = self.name_bytes()?;
        self.context = self.module.new_context();
        let function = MIFunction::new(&mut self.context, name);
        let mut s = FunctionState {
            function,
            values: HashMap::default(),
            blocks: Default::default(),
            order: Vec::new(),
            deferred: Vec::new(),
            has_context: false,
            jump_tables: Vec::new(),
            calls: Vec::new(),
        };
        while !self.is('{') {
            let keyword = self.name()?;
            let p = FunctionProperty::parse(&keyword)
                .ok_or_else(|| self.error(format!("unknown function property '{keyword}'")))?;
            if !s.function.properties.insert(p) {
                return Err(self.error("duplicate function property"));
            }
        }
        let line = self.bump().line;
        if self.is('^') && self.token().line == line {
            return Err(self.error("block labels must start on a new line"));
        }
        self.skip_lines();
        while !self.eat('}') {
            if s.order.is_empty() && self.word_is("attributes") {
                self.bump();
                s.function.attributes = Some(self.rest_of_line()?);
                self.end_line()?;
            } else if s.order.is_empty() && self.word_is("personality") {
                self.bump();
                s.function.personality = Some(self.rest_of_line()?);
                self.end_line()?;
            } else if s.order.is_empty() && self.word_is("type_infos") {
                self.bump();
                let text = self.rest_of_line()?;
                let inner = text
                    .trim()
                    .strip_prefix('[')
                    .and_then(|t| t.strip_suffix(']'));
                let inner = inner.ok_or_else(|| self.error("type_infos expects a list"))?;
                let infos = inner
                    .split(',')
                    .map(str::trim)
                    .filter(|item| !item.is_empty())
                    .map(|item| {
                        if item == "null" {
                            None
                        } else {
                            Some(item.trim_start_matches('@').trim_matches('"').into())
                        }
                    })
                    .collect();
                s.function.type_infos = Some(infos);
                self.end_line()?;
            } else if s.order.is_empty() && self.word_is("debug") {
                self.bump();
                if self.module.data_blocks.is_empty() {
                    return Err(self.error("'debug' needs the module's data"));
                }
                // `debug !12 variables [!20, !21] inlined [!30] called [!40]`: the function's
                // subprogram and variables and the subprograms inlined into it and called, nodes
                // of the module's data, which the driver finds once it reads the data.
                let subprogram = self.metadata_number()?;
                let variables = self.metadata_numbers("variables")?;
                let inlined = self.metadata_numbers("inlined")?;
                let called = self.metadata_numbers("called")?;
                s.function.debug = Some(crate::mir::FunctionDebug {
                    subprogram,
                    variables,
                    inlined,
                    called,
                });
                self.end_line()?;
            } else if s.order.is_empty() && self.word_is("section_prefix") {
                self.bump();
                s.function.section_prefix = Some(self.quoted_bytes()?);
                self.end_line()?;
            } else if s.order.is_empty() && self.word_is("profile") {
                self.bump();
                let mut counts = [0; 2];
                for (count, name) in counts.iter_mut().zip(["entry", "cold"]) {
                    if !self.eat_word(name) {
                        return Err(self.error(format!("expected '{name}=' and a count")));
                    }
                    self.expect('=')?;
                    *count = self.u64()?;
                }
                let [entry, cold] = counts;
                s.function.profile_counts = Some(crate::mir::ProfileCounts { entry, cold });
                self.end_line()?;
            } else if s.order.is_empty() && self.word_is("block_addresses") {
                self.bump();
                self.expect('[')?;
                while !self.eat(']') {
                    s.function.block_addresses.push(self.quoted()?);
                    if !self.eat(',') {
                        self.expect(']')?;
                        break;
                    }
                }
                self.end_line()?;
            } else if s.order.is_empty() && self.word_is("constant_pool") {
                self.bump();
                self.expect('{')?;
                s.function.constant_pool = Some(self.raw_block()?);
                self.end_line()?;
            } else if self.eat_word("context") {
                if s.has_context || !s.order.is_empty() {
                    return Err(self.error("context must appear once, before blocks"));
                }
                let DataValue::Object(data) = self.data(0)? else {
                    return Err(self.error("context requires an object"));
                };
                s.function.context_data = data;
                s.has_context = true;
                self.end_line()?;
            } else if self.eat_word("frame") {
                self.frame(&mut s)?;
            } else if self.eat_word("jump_tables") {
                self.jump_tables(&mut s)?;
            } else {
                self.block(&mut s)?;
            }
        }
        self.end_line()?;
        for (name, (_, defined, t)) in &s.blocks {
            if !defined {
                return Err(Self::at(
                    t,
                    format!("block '{}' is never defined", name.escaped()),
                ));
            }
        }
        for (operand, name, t) in s.deferred {
            let value = s.values.get(&name).ok_or_else(|| {
                Self::at(&t, format!("'%{}' is not defined", name.text.escaped()))
            })?;
            self.context.set_operand(operand, Some(*value));
        }
        // A call that does not count its arguments has every operand but the callee and the
        // state as one.
        for call in s.calls {
            let context = &self.context;
            let special = generic::SPECIAL_CALLS
                .iter()
                .any(|op| context.opcode(call) == op.id());
            let arguments = context
                .operation(call)
                .operands()
                .iter()
                .filter_map(|&operand| context.operand(operand).value)
                .filter(|&v| context.value(v).ty != Type::State)
                .count() as i64
                - i64::from(!special);
            if let Some(count) = self
                .context
                .properties_mut::<OperationProperties>(call)
                .and_then(|p| p.generic_mut().num_arguments_mut())
            {
                *count = arguments;
            }
        }
        for (name, entries, token) in s.jump_tables {
            let Some(&(block, _, _)) = s.blocks.get(&name) else {
                return Err(Self::at(
                    &token,
                    format!("unknown dispatch block '{}'", name.escaped()),
                ));
            };
            let properties = self.context.block_properties_mut(block);
            if properties.jump_table.is_some() {
                return Err(Self::at(&token, "dispatch block already owns a jump table"));
            }
            properties.jump_table = Some(entries);
        }
        self.context.reorder_blocks(s.function.body, s.order);
        let context = std::mem::take(&mut self.context);
        self.module.push_function(context, s.function);
        Ok(())
    }
    fn parse_target(&mut self, select_target: bool) -> Result<()> {
        self.skip_lines();
        let mut target = HashMap::default();
        let mut triple_line = 0;
        while self.eat_word("target") {
            let line = self.token().line;
            let key = self.name()?;
            if key == "triple" {
                triple_line = line;
            }
            if key != "triple" && key != "datalayout" {
                return Err(self.error("expected target triple or datalayout"));
            }
            if target.contains_key(&key) {
                return Err(self.error(format!("duplicate target {key} declaration")));
            }
            self.expect('=')?;
            let value = self.quoted_bytes()?;
            // Python reports the newline token on the line after the run
            // of blank and comment lines, once it has consumed the string.
            let end = self.tokens[self.pos..]
                .iter()
                .find(|t| t.kind != Kind::Newline)
                .unwrap();
            let value = match value.into_utf8() {
                Ok(value) => value,
                Err(_) => {
                    return Err(Self::at(
                        end,
                        format!("invalid target {key}: expected UTF-8"),
                    ));
                }
            };
            if value.trim().is_empty() {
                return Err(Self::at(end, format!("target {key} must be non-empty")));
            }
            target.insert(key, value);
            self.end_line()?;
        }
        self.module.target = MIRTarget {
            triple: target
                .remove("triple")
                .ok_or_else(|| self.error("missing required target triple declaration"))?,
            data_layout: target
                .remove("datalayout")
                .ok_or_else(|| self.error("missing required target datalayout declaration"))?,
        };
        if select_target {
            crate::mir::targets::target_for_triple(self.module.target.triple.as_bytes()).map_err(
                |message| ParseError {
                    line: triple_line,
                    column: 0,
                    message,
                },
            )?;
        }
        Ok(())
    }

    fn parse(mut self, select_target: bool) -> Result<Module> {
        self.parse_target(select_target).map_err(|mut e| {
            // The driver reports target declarations by line only.
            if select_target {
                e.column = 0;
            }
            e
        })?;
        if self.word_is("addrsig") {
            self.bump();
            self.expect('[')?;
            let mut names = Vec::new();
            while !self.eat(']') {
                names.push(self.quoted_bytes()?);
                if !self.eat(',') {
                    self.expect(']')?;
                    break;
                }
            }
            self.module.addrsig = Some(names);
            self.end_line()?;
        }
        while self.token().kind != Kind::End {
            if self.word_is("func") {
                self.function()?;
            } else if self.word_is("data") && self.tokens[self.pos + 1].kind == Kind::Punct('{') {
                self.bump();
                self.bump();
                let line = self.tokens[self.pos - 1].line + 1;
                let text = self.raw_block()?;
                self.module.data = None;
                self.module.data_blocks.push(DataBlock { line, text });
                self.end_line()?;
            } else {
                let alias = self.name()?;
                if !crate::mir_parse::scan::simple_name(&alias) {
                    return Err(self.error("invalid dialect alias"));
                }
                self.expect('=')?;
                if !self.eat_word("import") {
                    return Err(self.error("expected import"));
                }
                let dialect = self.name()?;
                if dialect != "generic" && dialect != "x86" {
                    return Err(self.error(format!("dialect '{dialect}' is outside this phase")));
                }
                if self.aliases.insert(alias, dialect).is_some() {
                    return Err(self.error("duplicate dialect alias"));
                }
                self.end_line()?;
            }
        }
        // Standalone parsing preserves the original data blocks for printing.
        if !select_target {
            self.module.data = None;
        }
        Ok(self.module)
    }
}
fn numeric(s: &str) -> bool {
    let unsigned = s.strip_prefix(['-', '+']).unwrap_or(s);
    if let Some(hex) = unsigned.strip_prefix("0x") {
        if !hex.contains(['p', 'P', '.']) {
            return !hex.is_empty() && hex.bytes().all(|b| b.is_ascii_hexdigit());
        }
        let Some((mantissa, exponent)) = hex.split_once(['p', 'P']) else {
            return false;
        };
        return !mantissa.is_empty()
            && mantissa.bytes().all(|b| b.is_ascii_hexdigit() || b == b'.')
            && mantissa.bytes().filter(|&b| b == b'.').count() <= 1
            && exponent.parse::<i32>().is_ok();
    }
    (!unsigned.is_empty() && unsigned.bytes().all(|b| b.is_ascii_digit()))
        || s.parse::<f64>().is_ok_and(f64::is_finite)
}
fn unsigned(s: &str) -> Option<u64> {
    if let Some(s) = s.strip_prefix("0x") {
        u64::from_str_radix(s, 16).ok()
    } else {
        s.parse().ok()
    }
}

/// Parse a complete `.mi` file. Syntax and reference resolution happen here;
/// call Module::verify for structural and semantic diagnostics.
pub fn parse_file(input: impl AsRef<[u8]>) -> Result<Module> {
    parse_with_target(input.as_ref(), false)
}

pub(crate) fn parse_with_target(input: &[u8], select_target: bool) -> Result<Module> {
    let tokens = scan(input);
    Parser {
        input,
        tokens,
        pos: 0,
        module: Module::new(MIRTarget {
            triple: String::new(),
            data_layout: String::new(),
        }),
        context: crate::mir::Context::new(),
        aliases: HashMap::default(),
    }
    .parse(select_target)
}
