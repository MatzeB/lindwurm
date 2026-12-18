//! A structured view of the LLVM types MIR keeps as text (`Type::Llvm`), for the rules that
//! look at widths, element counts and signatures. Parsing and printing round-trip the text the
//! LLVM printer writes; what the view does not model (target extension types) stays text.
use std::fmt;

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum LlvmType {
    Void,
    Token,
    Metadata,
    Integer(u32),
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
    Vector {
        count: u64,
        scalable: bool,
        element: Box<LlvmType>,
    },
    Array {
        count: u64,
        element: Box<LlvmType>,
    },
    Struct {
        fields: Vec<LlvmType>,
        packed: bool,
    },
    /// `%name` or `%"quoted name"`, as written.
    Named(String),
    Function {
        result: Box<LlvmType>,
        parameters: Vec<LlvmType>,
        variadic: bool,
    },
    /// Anything else, as written.
    Other(String),
}

/// An LLVM IR type made from an [`LlvmType`], with the table it is in.
pub use crate::llvm_ir::OwnedType as ScratchType;

std::thread_local! {
    /// The bodies of the module's identified struct types by name, set while a pass that has to
    /// look through them runs (`with_identified_types`).
    static IDENTIFIED: std::cell::RefCell<std::rc::Rc<crate::hash::HashMap<String, LlvmType>>> = Default::default();
    /// The last table built, with the stamp of the named types it was built from
    /// (`Module::named_types_stamp`): a rule can ask for it once per operation.
    static IDENTIFIED_CACHE: std::cell::RefCell<Option<IdentifiedCache>> = const { std::cell::RefCell::new(None) };
}

type IdentifiedCache = (
    (u64, u64),
    std::rc::Rc<crate::hash::HashMap<String, LlvmType>>,
);

/// Run `body` with the identified types of `data` resolvable through [`LlvmType::resolved`].
pub fn with_identified_types<R>(
    data: Option<&crate::llvm_ir::Module>,
    body: impl FnOnce() -> R,
) -> R {
    identified_types(data).with(body)
}

/// The identified types of a module, for a body that changes the module's data.
pub struct IdentifiedTypes(std::rc::Rc<crate::hash::HashMap<String, LlvmType>>);

pub fn identified_types(data: Option<&crate::llvm_ir::Module>) -> IdentifiedTypes {
    IdentifiedTypes(identified_table(data))
}

impl IdentifiedTypes {
    /// [`with_identified_types`] of these.
    pub fn with<R>(self, body: impl FnOnce() -> R) -> R {
        let previous = IDENTIFIED.with(|t| std::mem::replace(&mut *t.borrow_mut(), self.0));
        let result = body();
        IDENTIFIED.with(|t| *t.borrow_mut() = previous);
        result
    }
}

fn identified_table(
    data: Option<&crate::llvm_ir::Module>,
) -> std::rc::Rc<crate::hash::HashMap<String, LlvmType>> {
    let Some(module) = data else {
        return std::rc::Rc::default();
    };
    let types = module.named_types();
    let key = module.named_types_stamp();
    if let Some(table) = IDENTIFIED_CACHE.with(|cache| {
        cache
            .borrow()
            .as_ref()
            .filter(|(cached, _)| *cached == key)
            .map(|(_, table)| table.clone())
    }) {
        return table;
    }
    let mut table = crate::hash::HashMap::default();
    for definition in types {
        let Some(crate::llvm_ir::Type::Struct { fields, packed }) =
            definition.body.map(|body| module.ty(body))
        else {
            continue;
        };
        let Some(fields) = fields
            .iter()
            .map(|&field| LlvmType::from_llvm_identified(data)(module.ty(field)))
            .collect::<Option<Vec<_>>>()
        else {
            continue;
        };
        // The name as the printer spells it in the types the table resolves.
        let name = format!("%{}", definition.name);
        table.insert(
            name,
            LlvmType::Struct {
                fields,
                packed: *packed,
            },
        );
    }
    let table = std::rc::Rc::new(table);
    IDENTIFIED_CACHE.with(|cache| *cache.borrow_mut() = Some((key, table.clone())));
    table
}

impl LlvmType {
    /// An identified struct type as the struct it names, when [`with_identified_types`] knows it.
    pub fn resolved(&self) -> std::borrow::Cow<'_, LlvmType> {
        if let Self::Named(name) = self
            && let Some(body) = IDENTIFIED.with(|t| t.borrow().get(name).cloned())
        {
            return std::borrow::Cow::Owned(body);
        }
        std::borrow::Cow::Borrowed(self)
    }

    /// [`from_llvm`](Self::from_llvm) of a type of `data`, through its identified types to
    /// their bodies.
    pub fn from_llvm_identified<'a>(
        data: Option<&'a crate::llvm_ir::Module>,
    ) -> impl Fn(&crate::llvm_ir::Type) -> Option<LlvmType> + 'a {
        move |ty| Self::resolve_llvm(data?, ty)
    }

    fn resolve_llvm(
        module: &crate::llvm_ir::Module,
        ty: &crate::llvm_ir::Type,
    ) -> Option<LlvmType> {
        use crate::llvm_ir::Type as T;
        match ty {
            T::Identified(id) => {
                let body = module.named_type(*id).ok()?.body?;
                Self::resolve_llvm(module, module.ty(body))
            }
            T::Struct { fields, packed } => Some(Self::Struct {
                fields: fields
                    .iter()
                    .map(|&f| Self::resolve_llvm(module, module.ty(f)))
                    .collect::<Option<_>>()?,
                packed: *packed,
            }),
            T::Array { count, element } => Some(Self::Array {
                count: *count,
                element: Box::new(Self::resolve_llvm(module, module.ty(*element))?),
            }),
            other => Self::from_llvm(module.types(), other),
        }
    }

    pub fn is_float(&self) -> bool {
        matches!(
            self,
            Self::Half
                | Self::BFloat
                | Self::Float
                | Self::Double
                | Self::X86Fp80
                | Self::Fp128
                | Self::PpcFp128
        )
    }
    /// The width of an integer type.
    pub fn integer_bits(&self) -> Option<u32> {
        match self {
            Self::Integer(bits) => Some(*bits),
            _ => None,
        }
    }
    /// The element type of a vector, or the type itself.
    pub fn scalar(&self) -> &LlvmType {
        match self {
            Self::Vector { element, .. } => element,
            other => other,
        }
    }
    pub fn is_vector(&self) -> bool {
        matches!(self, Self::Vector { .. })
    }
    pub fn address_space(&self) -> Option<u32> {
        match self {
            Self::Pointer { address_space } => Some(*address_space),
            _ => None,
        }
    }

    /// The same type as the LLVM IR model has it, in a table of its own; `None` for an
    /// unmodeled type.
    pub fn to_llvm(&self) -> Option<ScratchType> {
        let mut types = crate::llvm_ir::TypeTable::new();
        let ty = self.intern_llvm(&mut types)?;
        Some(ScratchType { types, ty })
    }

    /// [`to_llvm`](Self::to_llvm) into `types`.
    pub fn intern_llvm(
        &self,
        types: &mut crate::llvm_ir::TypeTable,
    ) -> Option<crate::llvm_ir::TypeRef> {
        use crate::llvm_ir::Type as T;
        let ty = match self {
            Self::Void => T::Void,
            Self::Token => T::Token,
            Self::Metadata => T::Metadata,
            Self::Integer(bits) => T::Integer(*bits),
            Self::Half => T::Half,
            Self::BFloat => T::BFloat,
            Self::Float => T::Float,
            Self::Double => T::Double,
            Self::X86Fp80 => T::X86Fp80,
            Self::Fp128 => T::Fp128,
            Self::PpcFp128 => T::PpcFp128,
            Self::Pointer { address_space } => T::Pointer {
                address_space: *address_space,
            },
            Self::Vector {
                count,
                scalable,
                element,
            } => T::Vector {
                count: *count,
                scalable: *scalable,
                element: element.intern_llvm(types)?,
            },
            Self::Array { count, element } => T::Array {
                count: *count,
                element: element.intern_llvm(types)?,
            },
            Self::Struct { fields, packed } => T::Struct {
                fields: fields
                    .iter()
                    .map(|field| field.intern_llvm(types))
                    .collect::<Option<_>>()?,
                packed: *packed,
            },
            Self::Function {
                result,
                parameters,
                variadic,
            } => T::Function {
                result: result.intern_llvm(types)?,
                parameters: parameters
                    .iter()
                    .map(|parameter| parameter.intern_llvm(types))
                    .collect::<Option<_>>()?,
                variadic: *variadic,
            },
            Self::Named(name) => T::Named(crate::llvm_parse::parse_type_name(
                name.as_bytes().strip_prefix(b"%")?,
            )?),
            Self::Other(_) => return None,
        };
        Some(types.intern(ty))
    }

    /// The type of the LLVM IR model, a type of `types`; `None` for an unmodeled one.
    pub fn from_llvm(types: &crate::llvm_ir::TypeTable, ty: &crate::llvm_ir::Type) -> Option<Self> {
        Self::from_llvm_naming(types, ty, &|_| None)
    }

    /// Expose one struct body before descending into a GEP field. Keep the
    /// names of identified fields so the next index can resolve them too.
    pub fn resolve_named_in_layout(&mut self, layout: &crate::llvm_ir::DataLayout) {
        if let Self::Named(_) = self
            && let Some(llvm) = self.to_llvm()
            && let Ok((types, resolved)) = layout.resolve_named(&llvm.types, llvm.get())
            && let Some(body) = Self::from_llvm_in_layout(layout, types, resolved)
        {
            *self = body;
        }
    }

    /// [`from_llvm`](Self::from_llvm), with each identified type by the name `layout` knows
    /// it by.
    pub fn from_llvm_in_layout(
        layout: &crate::llvm_ir::DataLayout,
        types: &crate::llvm_ir::TypeTable,
        ty: &crate::llvm_ir::Type,
    ) -> Option<Self> {
        Self::from_llvm_naming(types, ty, &|id| layout.identified_name(id).cloned())
    }

    fn from_llvm_naming(
        types: &crate::llvm_ir::TypeTable,
        ty: &crate::llvm_ir::Type,
        name: &dyn Fn(crate::llvm_ir::NamedTypeId) -> Option<crate::llvm_ir::TypeName>,
    ) -> Option<Self> {
        let from =
            |child: &crate::llvm_ir::TypeRef| Self::from_llvm_naming(types, &types[*child], name);
        use crate::llvm_ir::Type as T;
        Some(match ty {
            T::Void => Self::Void,
            T::Token => Self::Token,
            T::Metadata => Self::Metadata,
            T::Integer(bits) => Self::Integer(*bits),
            T::Half => Self::Half,
            T::BFloat => Self::BFloat,
            T::Float => Self::Float,
            T::Double => Self::Double,
            T::X86Fp80 => Self::X86Fp80,
            T::Fp128 => Self::Fp128,
            T::PpcFp128 => Self::PpcFp128,
            T::Pointer { address_space } => Self::Pointer {
                address_space: *address_space,
            },
            T::Vector {
                count,
                scalable,
                element,
            } => Self::Vector {
                count: *count,
                scalable: *scalable,
                element: Box::new(from(element)?),
            },
            T::Array { count, element } => Self::Array {
                count: *count,
                element: Box::new(from(element)?),
            },
            T::Struct { fields, packed } => Self::Struct {
                fields: fields.iter().map(from).collect::<Option<_>>()?,
                packed: *packed,
            },
            T::Function {
                result,
                parameters,
                variadic,
            } => Self::Function {
                result: Box::new(from(result)?),
                parameters: parameters.iter().map(from).collect::<Option<_>>()?,
                variadic: *variadic,
            },
            T::Named(name) => Self::Named(format!("%{name}")),
            T::Identified(id) => Self::Named(format!("%{}", name(*id)?)),
            _ => return None,
        })
    }

    /// Parse the text of a type; `None` if it is not one the printer writes.
    pub fn parse(text: &str) -> Option<Self> {
        let mut parser = Parser {
            text: text.as_bytes(),
            pos: 0,
        };
        let ty = parser.ty()?;
        parser.skip_space();
        (parser.pos == text.len()).then_some(ty)
    }
    /// The type at the start of `text` and the length it takes, for text that goes on with a
    /// value after the type (`i32 7`, `<2 x i8> <i8 1, i8 2>`).
    pub fn parse_prefix(text: &str) -> Option<(Self, usize)> {
        let mut parser = Parser {
            text: text.as_bytes(),
            pos: 0,
        };
        let ty = parser.base()?;
        Some((ty, parser.pos))
    }
    /// The type of a `Type::Llvm` text, which quotes function and target types.
    pub fn from_mir_text(text: &str) -> Self {
        // Avoid hashing and cloning the common scalar types. Only match the
        // printer's exact spellings so all other text still goes to the parser.
        let ty = match text {
            "ptr" => Self::Pointer { address_space: 0 },
            "i1" => Self::Integer(1),
            "i8" => Self::Integer(8),
            "i16" => Self::Integer(16),
            "i32" => Self::Integer(32),
            "i64" => Self::Integer(64),
            "i128" => Self::Integer(128),
            "half" => Self::Half,
            "bfloat" => Self::BFloat,
            "float" => Self::Float,
            "double" => Self::Double,
            "x86_fp80" => Self::X86Fp80,
            "fp128" => Self::Fp128,
            "ppc_fp128" => Self::PpcFp128,
            _ => return Self::from_mir_text_cached(text),
        };
        debug_assert_eq!(ty, Self::from_mir_text_uncached(text));
        ty
    }

    fn from_mir_text_cached(text: &str) -> Self {
        // The passes ask for the same few types over and over.
        std::thread_local! {
            static PARSED: std::cell::RefCell<crate::hash::HashMap<String, LlvmType>> =
                Default::default();
        }
        if let Some(ty) = PARSED.with(|parsed| parsed.borrow().get(text).cloned()) {
            return ty;
        }
        let ty = Self::from_mir_text_uncached(text);
        PARSED.with(|parsed| {
            let mut parsed = parsed.borrow_mut();
            // Bounded: a module with many distinct types does not grow it without end.
            if parsed.len() > 4096 {
                parsed.clear();
            }
            parsed.insert(text.to_string(), ty.clone());
        });
        ty
    }

    fn from_mir_text_uncached(text: &str) -> Self {
        let unquoted = text
            .strip_prefix('"')
            .and_then(|t| t.strip_suffix('"'))
            .map(|t| t.replace("\\\"", "\"").replace("\\\\", "\\"));
        let body = unquoted.as_deref().unwrap_or(text);
        Self::parse(body).unwrap_or_else(|| Self::Other(body.to_string()))
    }
    /// The text a `Type::Llvm` holds: function and target types are quoted.
    pub fn mir_text(&self) -> String {
        let text = self.to_string();
        if matches!(self, Self::Function { .. }) || text.starts_with("target(") {
            // The quoted text of a `str` is UTF-8.
            crate::mir_parse::quote_string(&text).to_text()
        } else {
            text
        }
    }
}

impl fmt::Display for LlvmType {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Void => f.write_str("void"),
            Self::Token => f.write_str("token"),
            Self::Metadata => f.write_str("metadata"),
            Self::Integer(bits) => write!(f, "i{bits}"),
            Self::Half => f.write_str("half"),
            Self::BFloat => f.write_str("bfloat"),
            Self::Float => f.write_str("float"),
            Self::Double => f.write_str("double"),
            Self::X86Fp80 => f.write_str("x86_fp80"),
            Self::Fp128 => f.write_str("fp128"),
            Self::PpcFp128 => f.write_str("ppc_fp128"),
            Self::Pointer { address_space: 0 } => f.write_str("ptr"),
            Self::Pointer { address_space } => write!(f, "ptr addrspace({address_space})"),
            Self::Vector {
                count,
                scalable,
                element,
            } => {
                write!(
                    f,
                    "<{}{count} x {element}>",
                    if *scalable { "vscale x " } else { "" }
                )
            }
            Self::Array { count, element } => write!(f, "[{count} x {element}]"),
            Self::Struct { fields, packed } => {
                f.write_str(if *packed { "<{" } else { "{" })?;
                for (index, field) in fields.iter().enumerate() {
                    f.write_str(if index == 0 { " " } else { ", " })?;
                    write!(f, "{field}")?;
                }
                if !fields.is_empty() {
                    f.write_str(" ")?;
                }
                f.write_str(if *packed { "}>" } else { "}" })
            }
            Self::Named(name) | Self::Other(name) => f.write_str(name),
            Self::Function {
                result,
                parameters,
                variadic,
            } => {
                write!(f, "{result} (")?;
                for (index, parameter) in parameters.iter().enumerate() {
                    if index > 0 {
                        f.write_str(", ")?;
                    }
                    write!(f, "{parameter}")?;
                }
                if *variadic {
                    f.write_str(if parameters.is_empty() {
                        "..."
                    } else {
                        ", ..."
                    })?;
                }
                f.write_str(")")
            }
        }
    }
}

struct Parser<'a> {
    text: &'a [u8],
    pos: usize,
}
impl Parser<'_> {
    fn skip_space(&mut self) {
        while self.text.get(self.pos) == Some(&b' ') {
            self.pos += 1;
        }
    }
    fn eat(&mut self, token: &str) -> bool {
        self.skip_space();
        if self.text[self.pos..].starts_with(token.as_bytes()) {
            self.pos += token.len();
            true
        } else {
            false
        }
    }
    fn number(&mut self) -> Option<u64> {
        self.skip_space();
        let start = self.pos;
        while self.text.get(self.pos).is_some_and(u8::is_ascii_digit) {
            self.pos += 1;
        }
        std::str::from_utf8(&self.text[start..self.pos])
            .ok()?
            .parse()
            .ok()
    }
    fn word(&mut self) -> &str {
        self.skip_space();
        let start = self.pos;
        while self
            .text
            .get(self.pos)
            .is_some_and(|c| c.is_ascii_alphanumeric() || *c == b'_' || *c == b'.')
        {
            self.pos += 1;
        }
        std::str::from_utf8(&self.text[start..self.pos]).unwrap_or("")
    }
    fn ty(&mut self) -> Option<LlvmType> {
        let base = self.base()?;
        // A function type: `result (parameters)`.
        self.skip_space();
        if self.text.get(self.pos) == Some(&b'(') {
            self.pos += 1;
            let mut parameters = Vec::new();
            let mut variadic = false;
            if !self.eat(")") {
                loop {
                    if self.eat("...") {
                        variadic = true;
                    } else {
                        parameters.push(self.ty()?);
                    }
                    if self.eat(")") {
                        break;
                    }
                    if !self.eat(",") {
                        return None;
                    }
                }
            }
            return Some(LlvmType::Function {
                result: Box::new(base),
                parameters,
                variadic,
            });
        }
        Some(base)
    }
    fn base(&mut self) -> Option<LlvmType> {
        self.skip_space();
        match self.text.get(self.pos)? {
            b'<' => {
                self.pos += 1;
                if self.eat("{") {
                    let fields = self.fields("}")?;
                    return self.eat(">").then_some(LlvmType::Struct {
                        fields,
                        packed: true,
                    });
                }
                let scalable = self.eat("vscale x");
                let count = self.number()?;
                if !self.eat("x") {
                    return None;
                }
                let element = Box::new(self.ty()?);
                self.eat(">").then_some(LlvmType::Vector {
                    count,
                    scalable,
                    element,
                })
            }
            b'[' => {
                self.pos += 1;
                let count = self.number()?;
                if !self.eat("x") {
                    return None;
                }
                let element = Box::new(self.ty()?);
                self.eat("]").then_some(LlvmType::Array { count, element })
            }
            b'{' => {
                self.pos += 1;
                let fields = self.fields("}")?;
                Some(LlvmType::Struct {
                    fields,
                    packed: false,
                })
            }
            b'%' => {
                let start = self.pos;
                self.pos += 1;
                if self.text.get(self.pos) == Some(&b'"') {
                    self.pos += 1;
                    while self.text.get(self.pos).is_some_and(|c| *c != b'"') {
                        self.pos += 1;
                    }
                    self.pos += 1;
                } else {
                    while self
                        .text
                        .get(self.pos)
                        .is_some_and(|c| c.is_ascii_alphanumeric() || b"_.$-".contains(c))
                    {
                        self.pos += 1;
                    }
                }
                // The printer spells a type name in ASCII, escaping other bytes.
                Some(LlvmType::Named(
                    std::str::from_utf8(&self.text[start..self.pos])
                        .ok()?
                        .to_string(),
                ))
            }
            _ => {
                let word = self.word().to_string();
                Some(match word.as_str() {
                    "void" => LlvmType::Void,
                    "token" => LlvmType::Token,
                    "metadata" => LlvmType::Metadata,
                    "half" => LlvmType::Half,
                    "bfloat" => LlvmType::BFloat,
                    "float" => LlvmType::Float,
                    "double" => LlvmType::Double,
                    "x86_fp80" => LlvmType::X86Fp80,
                    "fp128" => LlvmType::Fp128,
                    "ppc_fp128" => LlvmType::PpcFp128,
                    "ptr" => {
                        let mut address_space = 0;
                        let save = self.pos;
                        if self.word() == "addrspace" && self.eat("(") {
                            address_space = u32::try_from(self.number()?).ok()?;
                            if !self.eat(")") {
                                return None;
                            }
                        } else {
                            self.pos = save;
                        }
                        LlvmType::Pointer { address_space }
                    }
                    w if w.starts_with('i')
                        && w.len() > 1
                        && w[1..].bytes().all(|c| c.is_ascii_digit()) =>
                    {
                        LlvmType::Integer(w[1..].parse().ok()?)
                    }
                    _ => return None,
                })
            }
        }
    }
    /// The comma-separated types up to `close`.
    fn fields(&mut self, close: &str) -> Option<Vec<LlvmType>> {
        let mut fields = Vec::new();
        if self.eat(close) {
            return Some(fields);
        }
        loop {
            fields.push(self.ty()?);
            if self.eat(close) {
                return Some(fields);
            }
            if !self.eat(",") {
                return None;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::LlvmType;

    #[test]
    fn scalar_lookups_agree_with_the_parser() {
        let scalars =
            "ptr i1 i8 i16 i32 i64 i128 half bfloat float double x86_fp80 fp128 ppc_fp128";
        for text in scalars
            .split_whitespace()
            .chain(["i7", "i032", "\"i32\"", "ptr addrspace(1)"])
        {
            assert_eq!(
                LlvmType::from_mir_text(text),
                LlvmType::from_mir_text_uncached(text),
                "{text}"
            );
        }
    }

    #[test]
    fn the_types_the_printer_writes_round_trip() {
        for text in [
            "i32",
            "ptr",
            "ptr addrspace(256)",
            "float",
            "<4 x i32>",
            "<vscale x 2 x i64>",
            "[8 x i8]",
            "{ ptr, i32 }",
            "<{ i8, i16 }>",
            "{}",
            "void (i1, ptr)",
            "i32 (ptr, ...)",
            "void (...)",
            "%struct.S",
            "<2 x ptr addrspace(1)>",
            "{ { i8 }, [2 x float] }",
        ] {
            let ty = LlvmType::parse(text).unwrap_or_else(|| panic!("{text}"));
            assert_eq!(ty.to_string(), text);
        }
        assert!(LlvmType::parse("target(\"x\")").is_none());
        assert_eq!(
            LlvmType::from_mir_text("\"void (i1, ptr)\"").to_string(),
            "void (i1, ptr)"
        );
        assert_eq!(
            LlvmType::from_mir_text("\"void (i1, ptr)\"").mir_text(),
            "\"void (i1, ptr)\""
        );
        assert_eq!(
            LlvmType::parse("<4 x i1>").unwrap().scalar().integer_bits(),
            Some(1)
        );
    }
}
