//! LLVM type grammar; semantic type validation stays in llvm_ir.
use crate::llvm_ir::{OwnedType, Type, TypeName, TypeRef, TypeTable};
use std::fmt;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TypeError {
    pub offset: usize,
    pub message: String,
}

impl fmt::Display for TypeError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{} at byte {}", self.message, self.offset)
    }
}
impl std::error::Error for TypeError {}

/// Bytes the parser took as ASCII as text.
fn ascii(bytes: &[u8]) -> &str {
    std::str::from_utf8(bytes).expect("ASCII")
}

/// Parse one LLVM type at the start of `input`, in a table of its own, returning its byte length.
pub fn parse_type(input: impl AsRef<[u8]>) -> Result<(OwnedType, usize), TypeError> {
    let mut types = TypeTable::new();
    let (ty, consumed) = parse_type_in(&mut types, input)?;
    Ok((OwnedType { types, ty }, consumed))
}

/// [`parse_type`] into `types`.
pub fn parse_type_in(
    types: &mut TypeTable,
    input: impl AsRef<[u8]>,
) -> Result<(TypeRef, usize), TypeError> {
    let input = input.as_ref();
    parse_type_with_address_spaces(types, input, AddressSpaces::default())
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct AddressSpaces {
    pub globals: u32,
    pub alloca: u32,
    pub program: u32,
}

/// Resolve symbolic `G`, `A`, and `P` address spaces while parsing types.
pub fn parse_type_with_address_spaces(
    types: &mut TypeTable,
    input: impl AsRef<[u8]>,
    address_spaces: AddressSpaces,
) -> Result<(TypeRef, usize), TypeError> {
    let input = input.as_ref();
    let mut parser = Parser {
        input,
        pos: 0,
        address_spaces,
        names: Vec::new(),
        types,
    };
    parser.ws();
    let ty = parser.ty()?;
    parser.types[ty]
        .validate(parser.types)
        .map_err(|err| parser.error(err.to_string()))?;
    for name in &parser.names {
        super::text_order::record(name, None);
    }
    Ok((ty, parser.pos))
}

struct Parser<'a> {
    /// The table the types are interned in.
    types: &'a mut TypeTable,
    input: &'a [u8],
    pos: usize,
    address_spaces: AddressSpaces,
    /// The named types mentioned, for the module's reader once the whole type has been read.
    names: Vec<TypeName>,
}

impl<'a> Parser<'a> {
    fn rest(&self) -> &[u8] {
        &self.input[self.pos..]
    }
    fn ws(&mut self) {
        while self.rest().first().is_some_and(u8::is_ascii_whitespace) {
            self.pos += 1;
        }
    }
    fn eat(&mut self, s: &str) -> bool {
        self.ws();
        if self.rest().starts_with(s.as_bytes()) {
            self.pos += s.len();
            true
        } else {
            false
        }
    }
    fn require(&mut self, s: &str) -> Result<(), TypeError> {
        if self.eat(s) {
            Ok(())
        } else {
            Err(self.error(format!("expected {s}")))
        }
    }
    fn error(&self, message: String) -> TypeError {
        TypeError {
            offset: self.pos,
            message,
        }
    }
    // Type counts and numeric parameters accept unsigned decimal or u0x hex.
    fn number(&mut self) -> Result<u64, TypeError> {
        self.ws();
        if let Some(digits) = self.rest().strip_prefix(b"u0x") {
            let count = digits.iter().take_while(|b| b.is_ascii_hexdigit()).count();
            if count == 0
                || digits[count..]
                    .first()
                    .is_some_and(|&b| b.is_ascii_alphanumeric() || b == b'_')
            {
                return Err(self.error("invalid unsigned hexadecimal number".into()));
            }
            let value = u64::from_str_radix(ascii(&digits[..count]), 16)
                .map_err(|_| self.error("number out of range".into()))?;
            self.pos += 3 + count;
            return Ok(value);
        }
        let n = self
            .rest()
            .iter()
            .take_while(|b| b.is_ascii_digit())
            .count();
        if n == 0 {
            return Err(self.error("expected number".into()));
        }
        let value = ascii(&self.rest()[..n])
            .parse()
            .map_err(|_| self.error("number out of range".into()))?;
        self.pos += n;
        Ok(value)
    }
    fn word(&mut self) -> &'a str {
        self.ws();
        let n = self
            .rest()
            .iter()
            .take_while(|b| b.is_ascii_alphanumeric() || matches!(*b, b'_' | b'.' | b'$' | b'-'))
            .count();
        let word = ascii(&self.input[self.pos..self.pos + n]);
        self.pos += n;
        word
    }
    fn quoted(&mut self) -> Result<Vec<u8>, TypeError> {
        let consumed = crate::llvm_text::names::quoted_name_end(self.rest())
            .ok_or_else(|| self.error("unterminated quoted name".into()))?;
        let name = crate::llvm_text::names::decode_name(&self.rest()[..consumed], false)
            .ok_or_else(|| self.error("invalid quoted name".into()))?;
        self.pos += consumed;
        Ok(name)
    }
    fn named(&mut self) -> Result<TypeName, TypeError> {
        self.require("%")?;
        let length = if self.rest().starts_with(b"\"") {
            crate::llvm_text::names::quoted_name_end(self.rest())
                .ok_or_else(|| self.error("unterminated type name".into()))?
        } else {
            self.rest()
                .iter()
                .take_while(|byte| {
                    byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'$' | b'-')
                })
                .count()
        };
        let name = super::parse_type_name(&self.rest()[..length])
            .ok_or_else(|| self.error("invalid type name".into()))?;
        self.pos += length;
        Ok(name)
    }
    fn address_space(&mut self) -> Result<u32, TypeError> {
        let old = self.pos;
        self.ws();
        let present = self.rest().strip_prefix(b"addrspace").is_some_and(|tail| {
            !tail.first().is_some_and(|&b| {
                b.is_ascii_alphanumeric() || matches!(b, b'_' | b'.' | b'$' | b'-')
            })
        });
        if !present {
            return Ok(0);
        }
        self.pos += "addrspace".len();
        self.require("(")?;
        self.ws();
        if self.rest().starts_with(b"\"") {
            let name = self.quoted()?;
            self.require(")")?;
            return match name.as_slice() {
                b"G" => Ok(self.address_spaces.globals),
                b"A" => Ok(self.address_spaces.alloca),
                b"P" => Ok(self.address_spaces.program),
                _ => Err(self.error("unknown symbolic address space".into())),
            };
        }
        let n = self.number()?;
        self.require(")")?;
        u32::try_from(n).map_err(|_| {
            self.pos = old;
            self.error("address space out of range".into())
        })
    }
    fn ty(&mut self) -> Result<TypeRef, TypeError> {
        self.ws();
        let ty = if self.eat("<{") {
            let fields = self.fields("}")?;
            self.require(">")?;
            Type::Struct {
                fields,
                packed: true,
            }
        } else if self.eat("{") {
            Type::Struct {
                fields: self.fields("}")?,
                packed: false,
            }
        } else if self.eat("[") {
            let count = self.number()?;
            self.require("x")?;
            let element = self.ty()?;
            self.require("]")?;
            Type::Array { count, element }
        } else if self.eat("<") {
            let scalable = self.eat("vscale");
            if scalable {
                self.require("x")?;
            }
            let count = self.number()?;
            self.require("x")?;
            let element = self.ty()?;
            self.require(">")?;
            Type::Vector {
                count,
                scalable,
                element,
            }
        } else if self.rest().starts_with(b"%") {
            let name = self.named()?;
            self.names.push(name.clone());
            Type::Named(name)
        } else {
            let word = self.word();
            match word {
                "void" => Type::Void,
                "label" => Type::Label,
                "metadata" => Type::Metadata,
                "token" => Type::Token,
                "x86_amx" => Type::X86Amx,
                "x86_mmx" => Type::X86Mmx,
                "half" => Type::Half,
                "bfloat" => Type::BFloat,
                "float" => Type::Float,
                "double" => Type::Double,
                "x86_fp80" => Type::X86Fp80,
                "fp128" => Type::Fp128,
                "ppc_fp128" => Type::PpcFp128,
                "ptr" => Type::Pointer {
                    address_space: self.address_space()?,
                },
                "target" => self.target_ext()?,
                _ if word.len() > 1
                    && word.starts_with('i')
                    && word[1..].bytes().all(|b| b.is_ascii_digit()) =>
                {
                    let bits = word[1..]
                        .parse()
                        .map_err(|_| self.error("integer width out of range".into()))?;
                    if bits == 0 {
                        return Err(self.error("integer width must be positive".into()));
                    }
                    Type::Integer(bits)
                }
                _ if word.len() > 1
                    && word.starts_with('b')
                    && word[1..].bytes().all(|b| b.is_ascii_digit()) =>
                {
                    let bits = word[1..]
                        .parse()
                        .map_err(|_| self.error("byte width out of range".into()))?;
                    if bits == 0 {
                        return Err(self.error("byte width must be positive".into()));
                    }
                    Type::Byte(bits)
                }
                _ => return Err(self.error(format!("unknown type {word:?}"))),
            }
        };
        let mut ty = self.types.intern(ty);
        loop {
            let old = self.pos;
            if self.eat("(") {
                let mut parameters = Vec::new();
                let mut variadic = false;
                if !self.eat(")") {
                    loop {
                        if self.eat("...") {
                            variadic = true;
                            self.require(")")?;
                            break;
                        }
                        parameters.push(self.ty()?);
                        if self.eat(")") {
                            break;
                        }
                        self.require(",")?;
                    }
                }
                ty = self.types.intern(Type::Function {
                    result: ty,
                    parameters,
                    variadic,
                });
            } else {
                let address_space = self.address_space()?;
                if self.eat("*") {
                    ty = self.types.intern(Type::TypedPointer {
                        pointee: ty,
                        address_space,
                    });
                } else {
                    self.pos = old;
                    break;
                }
            }
        }
        Ok(ty)
    }
    fn fields(&mut self, end: &str) -> Result<Vec<TypeRef>, TypeError> {
        let mut fields = Vec::new();
        if self.eat(end) {
            return Ok(fields);
        }
        loop {
            fields.push(self.ty()?);
            if self.eat(end) {
                break;
            }
            self.require(",")?;
        }
        Ok(fields)
    }
    fn target_ext(&mut self) -> Result<Type, TypeError> {
        self.require("(")?;
        self.ws();
        let consumed = crate::llvm_text::names::quoted_name_end(self.rest())
            .ok_or_else(|| self.error("expected quoted target type name".into()))?;
        let name = crate::llvm_text::names::decode_llvm_bytes(&self.rest()[..consumed])
            .ok_or_else(|| self.error("invalid target type name".into()))?;
        self.pos += consumed;
        let mut type_parameters = Vec::new();
        let mut int_parameters = Vec::new();
        while self.eat(",") {
            self.ws();
            if self.rest().first().is_some_and(u8::is_ascii_digit)
                || self.rest().starts_with(b"u0x")
            {
                let number = self.number()?;
                let number = u32::try_from(number)
                    .map_err(|_| self.error("target integer out of range".into()))?;
                int_parameters.push(number);
            } else {
                if !int_parameters.is_empty() {
                    return Err(self.error("expected unsigned 32-bit target parameter".into()));
                }
                type_parameters.push(self.ty()?);
            }
        }
        self.require(")")?;
        Ok(Type::TargetExt {
            name,
            type_parameters,
            int_parameters,
        })
    }
}
