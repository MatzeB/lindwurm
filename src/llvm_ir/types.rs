use std::fmt;
mod validation;
pub use validation::TypeValidationError;

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum Type {
    Void,
    Label,
    Metadata,
    Token,
    X86Amx,
    X86Mmx,
    Integer(u32),
    Byte(u32),
    Half,
    BFloat,
    Float,
    Double,
    X86Fp80,
    Fp128,
    PpcFp128,
    Pointer {
        address_space: u32,
    },
    Array {
        count: u64,
        element: Box<Type>,
    },
    Vector {
        count: u64,
        scalable: bool,
        element: Box<Type>,
    },
    Struct {
        fields: Vec<Type>,
        packed: bool,
    },
    /// Unresolved type-reader spelling; bind with Module::bind_type.
    Named(super::TypeName),
    /// Nominal reference owned by a module, independent of its printed name.
    Identified(super::NamedTypeId),
    Function {
        result: Box<Type>,
        parameters: Vec<Type>,
        variadic: bool,
    },
    TargetExt {
        /// LLVM string bytes, including names that are not UTF-8.
        name: Vec<u8>,
        /// Type parameters precede integer parameters in assembly.
        type_parameters: Vec<Type>,
        int_parameters: Vec<u32>,
    },
    /// Older LLVM's typed pointer syntax.
    TypedPointer {
        pointee: Box<Type>,
        address_space: u32,
    },
}

impl Type {
    /// Storage representation used by the local LLVM target extension rules.
    /// Unknown extensions have a void (unsized) layout. Non-extension types
    /// return None.
    pub fn target_extension_layout(&self) -> Option<Self> {
        let Self::TargetExt { name, .. } = self else {
            return None;
        };
        Some(if name.starts_with(b"spirv.") {
            Self::Pointer { address_space: 0 }
        } else if name == b"aarch64.svcount" {
            Self::Vector {
                count: 16,
                scalable: true,
                element: Box::new(Self::Integer(1)),
            }
        } else {
            Self::Void
        })
    }

    /// Canonical LLVM IR type used by the editable value graph.
    pub fn into_opaque_pointers(self) -> Self {
        match self {
            Self::TypedPointer { address_space, .. } => Self::Pointer { address_space },
            Self::Array { count, element } => Self::Array {
                count,
                element: Box::new((*element).into_opaque_pointers()),
            },
            Self::Vector {
                count,
                scalable,
                element,
            } => Self::Vector {
                count,
                scalable,
                element: Box::new((*element).into_opaque_pointers()),
            },
            Self::Struct { fields, packed } => Self::Struct {
                fields: fields.into_iter().map(Self::into_opaque_pointers).collect(),
                packed,
            },
            Self::Function {
                result,
                parameters,
                variadic,
            } => Self::Function {
                result: Box::new((*result).into_opaque_pointers()),
                parameters: parameters
                    .into_iter()
                    .map(Self::into_opaque_pointers)
                    .collect(),
                variadic,
            },
            Self::TargetExt {
                name,
                type_parameters,
                int_parameters,
            } => Self::TargetExt {
                name,
                type_parameters: type_parameters
                    .into_iter()
                    .map(Self::into_opaque_pointers)
                    .collect(),
                int_parameters,
            },
            other => other,
        }
    }
}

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

/// Parse one LLVM type at the start of `input`, returning its byte length.
pub fn parse_type(input: &str) -> Result<(Type, usize), TypeError> {
    parse_type_with_address_spaces(input, AddressSpaces::default())
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct AddressSpaces {
    pub globals: u32,
    pub alloca: u32,
    pub program: u32,
}

/// Resolve symbolic `G`, `A`, and `P` address spaces while parsing types.
pub fn parse_type_with_address_spaces(
    input: &str,
    address_spaces: AddressSpaces,
) -> Result<(Type, usize), TypeError> {
    let mut parser = Parser {
        input,
        pos: 0,
        address_spaces,
    };
    parser.ws();
    let ty = parser.ty()?;
    ty.validate().map_err(|err| parser.error(err.to_string()))?;
    Ok((ty, parser.pos))
}

struct Parser<'a> {
    input: &'a str,
    pos: usize,
    address_spaces: AddressSpaces,
}

impl Parser<'_> {
    fn rest(&self) -> &str {
        &self.input[self.pos..]
    }
    fn ws(&mut self) {
        while self.rest().starts_with(char::is_whitespace) {
            self.pos += self.rest().chars().next().unwrap().len_utf8();
        }
    }
    fn eat(&mut self, s: &str) -> bool {
        self.ws();
        if self.rest().starts_with(s) {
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
        if let Some(digits) = self.rest().strip_prefix("u0x") {
            let count = digits.bytes().take_while(u8::is_ascii_hexdigit).count();
            if count == 0
                || digits[count..].starts_with(|ch: char| ch.is_ascii_alphanumeric() || ch == '_')
            {
                return Err(self.error("invalid unsigned hexadecimal number".into()));
            }
            let value = u64::from_str_radix(&digits[..count], 16)
                .map_err(|_| self.error("number out of range".into()))?;
            self.pos += 3 + count;
            return Ok(value);
        }
        let n = self.rest().bytes().take_while(u8::is_ascii_digit).count();
        if n == 0 {
            return Err(self.error("expected number".into()));
        }
        let value = self.rest()[..n]
            .parse()
            .map_err(|_| self.error("number out of range".into()))?;
        self.pos += n;
        Ok(value)
    }
    fn word(&mut self) -> String {
        self.ws();
        let n = self
            .rest()
            .bytes()
            .take_while(|b| b.is_ascii_alphanumeric() || matches!(*b, b'_' | b'.' | b'$' | b'-'))
            .count();
        let word = self.rest()[..n].to_string();
        self.pos += n;
        word
    }
    fn quoted(&mut self) -> Result<String, TypeError> {
        let consumed = super::names::quoted_name_end(self.rest())
            .ok_or_else(|| self.error("unterminated quoted name".into()))?;
        let name = super::names::decode_name(&self.rest()[..consumed], false)
            .ok_or_else(|| self.error("invalid quoted name".into()))?;
        self.pos += consumed;
        Ok(name)
    }
    fn named(&mut self) -> Result<super::TypeName, TypeError> {
        self.require("%")?;
        let length = if self.rest().starts_with('"') {
            super::names::quoted_name_end(self.rest())
                .ok_or_else(|| self.error("unterminated type name".into()))?
        } else {
            self.rest()
                .bytes()
                .take_while(|byte| {
                    byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'$' | b'-')
                })
                .count()
        };
        let name = super::TypeName::parse_llvm(&self.rest()[..length])
            .ok_or_else(|| self.error("invalid type name".into()))?;
        self.pos += length;
        Ok(name)
    }
    fn address_space(&mut self) -> Result<u32, TypeError> {
        let old = self.pos;
        self.ws();
        let present = self.rest().strip_prefix("addrspace").is_some_and(|tail| {
            !tail.starts_with(|ch: char| {
                ch.is_ascii_alphanumeric() || matches!(ch, '_' | '.' | '$' | '-')
            })
        });
        if !present {
            return Ok(0);
        }
        self.pos += "addrspace".len();
        self.require("(")?;
        self.ws();
        if self.rest().starts_with('"') {
            let name = self.quoted()?;
            self.require(")")?;
            return match name.as_str() {
                "G" => Ok(self.address_spaces.globals),
                "A" => Ok(self.address_spaces.alloca),
                "P" => Ok(self.address_spaces.program),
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
    fn ty(&mut self) -> Result<Type, TypeError> {
        self.ws();
        let mut ty = if self.eat("<{") {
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
            let element = Box::new(self.ty()?);
            self.require("]")?;
            Type::Array { count, element }
        } else if self.eat("<") {
            let scalable = self.eat("vscale");
            if scalable {
                self.require("x")?;
            }
            let count = self.number()?;
            self.require("x")?;
            let element = Box::new(self.ty()?);
            self.require(">")?;
            Type::Vector {
                count,
                scalable,
                element,
            }
        } else if self.rest().starts_with('%') {
            Type::Named(self.named()?)
        } else {
            let word = self.word();
            match word.as_str() {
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
                ty = Type::Function {
                    result: Box::new(ty),
                    parameters,
                    variadic,
                };
            } else {
                let address_space = self.address_space()?;
                if self.eat("*") {
                    ty = Type::TypedPointer {
                        pointee: Box::new(ty),
                        address_space,
                    };
                } else {
                    self.pos = old;
                    break;
                }
            }
        }
        Ok(ty)
    }
    fn fields(&mut self, end: &str) -> Result<Vec<Type>, TypeError> {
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
        let consumed = super::names::quoted_name_end(self.rest())
            .ok_or_else(|| self.error("expected quoted target type name".into()))?;
        let name = super::names::decode_llvm_bytes(&self.rest()[..consumed])
            .ok_or_else(|| self.error("invalid target type name".into()))?;
        self.pos += consumed;
        let mut type_parameters = Vec::new();
        let mut int_parameters = Vec::new();
        while self.eat(",") {
            self.ws();
            if self.rest().starts_with(|c: char| c.is_ascii_digit())
                || self.rest().starts_with("u0x")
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

/// A type spelling using the surrounding module's declaration namespace.
/// Construct with Module::display_type. Standalone Type formatting remains
/// available for the source reader and source-retaining compatibility model.
pub struct TypeDisplay<'a> {
    pub(crate) ty: &'a Type,
    pub(crate) module: Option<&'a super::Module>,
}

pub(crate) struct NamedTypeDisplay<'a>(pub &'a super::TypeName);

impl fmt::Display for NamedTypeDisplay<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "%{}", self.0)
    }
}

impl fmt::Display for Type {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        TypeDisplay {
            ty: self,
            module: None,
        }
        .fmt(f)
    }
}

impl fmt::Display for TypeDisplay<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let display = |ty| TypeDisplay {
            ty,
            module: self.module,
        };
        match self.ty {
            Type::Void => f.write_str("void"),
            Type::Label => f.write_str("label"),
            Type::Metadata => f.write_str("metadata"),
            Type::Token => f.write_str("token"),
            Type::X86Amx => f.write_str("x86_amx"),
            Type::X86Mmx => f.write_str("x86_mmx"),
            Type::Integer(n) => write!(f, "i{n}"),
            Type::Byte(n) => write!(f, "b{n}"),
            Type::Half => f.write_str("half"),
            Type::BFloat => f.write_str("bfloat"),
            Type::Float => f.write_str("float"),
            Type::Double => f.write_str("double"),
            Type::X86Fp80 => f.write_str("x86_fp80"),
            Type::Fp128 => f.write_str("fp128"),
            Type::PpcFp128 => f.write_str("ppc_fp128"),
            Type::Pointer { address_space } => {
                if *address_space == 0 {
                    f.write_str("ptr")
                } else {
                    write!(f, "ptr addrspace({address_space})")
                }
            }
            Type::Array { count, element } => write!(f, "[{count} x {}]", display(element)),
            Type::Vector {
                count,
                scalable,
                element,
            } => {
                if *scalable {
                    write!(f, "<vscale x {count} x {}>", display(element))
                } else {
                    write!(f, "<{count} x {}>", display(element))
                }
            }
            Type::Struct { fields, packed } => {
                if fields.is_empty() {
                    return f.write_str(if *packed { "<{}>" } else { "{}" });
                }
                f.write_str(if *packed { "<{ " } else { "{ " })?;
                for (i, field) in fields.iter().enumerate() {
                    if i > 0 {
                        f.write_str(", ")?;
                    }
                    write!(f, "{}", display(field))?;
                }
                f.write_str(if *packed { " }>" } else { " }" })
            }
            Type::Named(name) => {
                let name = self
                    .module
                    .and_then(|module| module.type_definition(name))
                    .map_or(name, |definition| &definition.name);
                write!(f, "%{name}")
            }
            Type::Identified(id) => {
                if let Some(module) = self.module {
                    let name = &module.named_type(*id).map_err(|_| fmt::Error)?.name;
                    write!(f, "%{name}")
                } else {
                    // A declaration handle has no standalone assembly name.
                    // Diagnostics remain printable; assembly uses module context.
                    write!(f, "identified({id:?})")
                }
            }
            Type::Function {
                result,
                parameters,
                variadic,
            } => {
                write!(f, "{} (", display(result))?;
                for (i, ty) in parameters.iter().enumerate() {
                    if i > 0 {
                        f.write_str(", ")?;
                    }
                    write!(f, "{}", display(ty))?;
                }
                if *variadic {
                    if !parameters.is_empty() {
                        f.write_str(", ")?;
                    }
                    f.write_str("...")?;
                }
                f.write_str(")")
            }
            Type::TypedPointer {
                pointee,
                address_space,
            } => {
                if *address_space == 0 {
                    write!(f, "{}*", display(pointee))
                } else {
                    write!(f, "{} addrspace({address_space})*", display(pointee))
                }
            }
            Type::TargetExt {
                name,
                type_parameters,
                int_parameters,
            } => {
                write!(f, "target({}", super::names::format_llvm_bytes(name))?;
                for ty in type_parameters {
                    write!(f, ", {}", display(ty))?;
                }
                for n in int_parameters {
                    write!(f, ", {n}")?;
                }
                f.write_str(")")
            }
        }
    }
}
