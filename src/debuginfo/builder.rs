//! LLVM debug metadata to the DIE tree of one compile unit (Python `debuginfo/builder.py`).
//!
//! `UnitBuilder` follows llc's `DwarfUnit` and `DwarfCompileUnit` for what milestone 1 writes:
//! a DIE per type node, made where it is first needed under its scope's DIE and kept,
//! namespace and class scopes made on demand, subprograms (declarations inside their class,
//! definitions with their code range and parameters) and global variables. A node's DIE is
//! made once; attribute order is llc's.
use super::die::{DieId, Dies, Part, Value};
use super::dwarf::{ACCESS, AT, ATE, CC, INL, LANG, OP, TAG, VIRTUALITY};
use super::leb128::{sleb128, uleb128};
use super::metadata::{DI, is_definition, is_kind};
use super::module::FileTable;
use super::target::DebugTarget;
use crate::hash::{HashMap, HashSet};
use crate::llvm_ir::{
    Constant, DebugNodeKind as K, GlobalId, IntegerValue, MetadataId, MetadataValue, Module,
    OperandId, Type, TypeRef, ValueKind,
};
use std::cell::RefCell;

const TYPE_KINDS: [K; 4] = [
    K::BasicType,
    K::DerivedType,
    K::CompositeType,
    K::SubroutineType,
];

/// What emission says about one function with a subprogram: the subprogram, the local variables
/// its records name, the subprograms inlined into it and the declared ones it calls, and its
/// code's labels and section.
#[derive(Clone, Debug)]
pub struct DebugFunction {
    pub subprogram: MetadataId,
    pub variables: Vec<MetadataId>,
    pub inlined: Vec<MetadataId>,
    pub called: Vec<MetadataId>,
    pub begin: String,
    pub end: String,
    pub section: crate::bytes::ByteString,
    /// The function's position among all the module's emitted functions: functions next to
    /// each other share a range.
    pub number: usize,
}

// Languages whose prototyped functions say so (llvm::dwarf::isC()).
const C_LANGUAGES: [&str; 7] = ["C89", "C", "C99", "C11", "C17", "C23", "ObjC"];
const FORTRAN_LANGUAGES: [&str; 5] = [
    "Fortran77",
    "Fortran90",
    "Fortran95",
    "Fortran03",
    "Fortran08",
];
const UNSIGNED_ENCODINGS: [&str; 6] = [
    "unsigned",
    "unsigned_char",
    "boolean",
    "UTF",
    "UCS",
    "ASCII",
];
const UNSIZED_POINTERS: [&str; 4] = [
    "pointer_type",
    "ptr_to_member_type",
    "reference_type",
    "rvalue_reference_type",
];
const ZERO_LOWER_BOUND: [&str; 16] = [
    "C_plus_plus",
    "C_plus_plus_03",
    "C_plus_plus_11",
    "C_plus_plus_14",
    "C_plus_plus_17",
    "C_plus_plus_20",
    "C_plus_plus_23",
    "ObjC_plus_plus",
    "D",
    "Rust",
    "Swift",
    "Go",
    "Python",
    "Java",
    "OpenCL",
    "Zig",
];

fn in_table(table: &super::dwarf::Constants, names: &[&str], number: u32) -> bool {
    names.iter().any(|name| table.get(name) == number)
}

/// The tag of a node, or the default of a kind whose `tag:` field may be left out.
fn tag_of(module: &Module, node: MetadataId) -> Option<u32> {
    let view = DI::new(module, node);
    match view.keyword("tag") {
        None => match view.kind {
            Some(K::BasicType) => Some(TAG.get("base_type")),
            Some(K::StringType) => Some(TAG.get("string_type")),
            Some(K::SubroutineType) => Some(TAG.get("subroutine_type")),
            Some(K::TemplateTypeParameter) => Some(TAG.get("template_type_parameter")),
            Some(K::TemplateValueParameter) => Some(TAG.get("template_value_parameter")),
            _ => None,
        },
        Some(word) => TAG.number(&word),
    }
}

fn node_value(value: &MetadataValue) -> Option<MetadataId> {
    match value {
        MetadataValue::Node(id) => Some(*id),
        _ => None,
    }
}

pub struct UnitBuilder<'m, 't> {
    pub module: &'m Module,
    pub unit: MetadataId,
    pub version: i128,
    files: &'t RefCell<FileTable>,
    target: &'t dyn DebugTarget,
    pub language: u32,
    pub minimal: bool,
    /// `debugInfoForProfiling` of the unit.
    profiling: bool,
    nodes: HashMap<MetadataId, DieId>,
    /// The unit's functions, and the subprograms inlined into them with the argument variables
    /// that records name.
    emitted: HashSet<MetadataId>,
    inlined: HashMap<MetadataId, Vec<MetadataId>>,
    /// The abstract DIEs of subprograms and of their parameters.
    abstract_dies: HashMap<MetadataId, DieId>,
    parameters: HashMap<MetadataId, DieId>,
    completed: HashSet<MetadataId>,
    /// Imports and static variables of functions, for the unit's end.
    pub local_entities: Vec<MetadataId>,
    /// DIEs of virtual functions whose class has no DIE yet.
    containing_types: Vec<(DieId, MetadataId)>,
    index_type: Option<DieId>,
    pub tree: Dies,
    /// The DW_TAG_compile_unit.
    pub die: DieId,
    pub ranges: Vec<(String, String, crate::bytes::ByteString)>,
}

impl<'m, 't> UnitBuilder<'m, 't> {
    pub fn new(
        module: &'m Module,
        unit: MetadataId,
        version: i128,
        files: &'t RefCell<FileTable>,
        target: &'t dyn DebugTarget,
        functions: &[DebugFunction],
    ) -> Self {
        let view = DI::new(module, unit);
        let profiling = view.boolean("debugInfoForProfiling");
        let language = view
            .keyword("language")
            .map_or(0, |word| LANG.number(&word).expect("a known language"));
        let minimal = view.keyword("emissionKind").as_deref() == Some("LineTablesOnly");
        let mut tree = Dies::default();
        let die = tree.new_die(TAG.get("compile_unit"), None);
        Self {
            module,
            unit,
            version,
            files,
            target,
            language,
            minimal,
            profiling,
            nodes: HashMap::default(),
            emitted: functions.iter().map(|f| f.subprogram).collect(),
            inlined: inlined_arguments(module, functions),
            abstract_dies: HashMap::default(),
            parameters: HashMap::default(),
            completed: HashSet::default(),
            local_entities: Vec::new(),
            containing_types: Vec::new(),
            index_type: None,
            tree,
            die,
            ranges: Vec::new(),
        }
    }

    fn di(&self, node: MetadataId) -> DI<'m> {
        DI::new(self.module, node)
    }

    fn file_index(&self, file: Option<MetadataId>) -> Option<u32> {
        self.files.borrow_mut().file_index(self.module, file)
    }

    // ------------------------------------------------------------ helpers

    fn string(&mut self, die: DieId, attribute: &str, value: &[u8]) {
        if !value.is_empty() {
            self.tree
                .add(die, AT.get(attribute), Value::String(value.to_vec()));
        }
    }

    /// Without the `\1` that keeps LLVM from mangling a name.
    fn linkage_name(&mut self, die: DieId, name: &[u8]) {
        self.string(
            die,
            "linkage_name",
            name.strip_prefix(b"\x01").unwrap_or(name),
        );
    }

    /// Whether the vector type `node` is larger than its elements, as three floats in 16 bytes:
    /// only then does its size say anything.
    fn is_padded_vector(&self, node: MetadataId) -> bool {
        let view = self.di(node);
        let ranges = view.nodes("elements");
        let (Some(element), Some(&range)) = (view.node("baseType"), ranges.first()) else {
            return false;
        };
        if !is_kind(self.module, Some(range), K::Subrange) {
            return false;
        }
        let count = self.di(range).integer("count");
        view.integer("size") != count * self.di(element).integer("size")
    }

    fn add(&mut self, die: DieId, attribute: &str, value: Value) {
        self.tree.add(die, AT.get(attribute), value);
    }

    /// `DW_AT_decl_file` and `DW_AT_decl_line`, for a nonzero line.
    fn source_line(&mut self, die: DieId, node: MetadataId) {
        let view = self.di(node);
        let line = view.integer("line");
        if line == 0 {
            return;
        }
        if let Some(index) = self.file_index(view.node("file")) {
            self.add(die, "decl_file", Value::constant(i128::from(index)));
        }
        self.add(die, "decl_line", Value::constant(line));
    }

    fn access(&mut self, die: DieId, node: MetadataId) {
        let flags = self.di(node).words("flags");
        let has = |word: &str| flags.iter().any(|f| f == word);
        let access = if has("DIFlagPublic") {
            "public"
        } else if has("DIFlagProtected") {
            "protected"
        } else if has("DIFlagPrivate") {
            "private"
        } else {
            return;
        };
        self.add(
            die,
            "accessibility",
            Value::constant_form(i128::from(ACCESS.get(access)), "data1"),
        );
    }

    fn type_attribute(&mut self, die: DieId, node: Option<MetadataId>, attribute: &str) {
        if let Some(type_die) = self.type_die(node) {
            self.add(die, attribute, Value::Reference(type_die));
        }
    }

    fn is_c(&self) -> bool {
        in_table(&LANG, &C_LANGUAGES, self.language)
    }

    /// llc's isUnsignedDIType().
    fn unsigned(&self, mut node: Option<MetadataId>) -> bool {
        for _ in 0..64 {
            let Some(id) = node else {
                return false;
            };
            let view = self.di(id);
            match view.kind {
                Some(K::StringType) => return true,
                Some(K::CompositeType) => {
                    if tag_of(self.module, id) != Some(TAG.get("enumeration_type")) {
                        return true;
                    }
                    node = view.node("baseType");
                }
                Some(K::DerivedType) => {
                    if tag_of(self.module, id)
                        .is_some_and(|tag| in_table(&TAG, &UNSIZED_POINTERS, tag))
                    {
                        return true;
                    }
                    node = view.node("baseType");
                }
                Some(K::BasicType) => {
                    if let Some(encoding) = view.keyword("encoding")
                        && ATE
                            .number(&encoding)
                            .is_some_and(|number| in_table(&ATE, &UNSIGNED_ENCODINGS, number))
                    {
                        return true;
                    }
                    return tag_of(self.module, id) == Some(TAG.get("unspecified_type"))
                        && view.string("name") == b"decltype(nullptr)";
                }
                _ => return false,
            }
        }
        false
    }

    // ------------------------------------------------------------ scopes

    /// The DIE that the entities of `scope` go under.
    pub fn context_die(&mut self, scope: Option<MetadataId>) -> DieId {
        let Some(scope) = scope else {
            return self.die;
        };
        let view = self.di(scope);
        match view.kind {
            None | Some(K::File | K::CompileUnit) => self.die,
            Some(K::Namespace) => self.namespace_die(scope),
            Some(K::Subprogram) => self.subprogram_die(scope),
            // Lexical blocks come with milestone 4; their entities go to the enclosing scope
            // until then.
            Some(K::LexicalBlock | K::LexicalBlockFile) => self.context_die(view.node("scope")),
            Some(K::BasicType | K::DerivedType | K::CompositeType | K::SubroutineType) => {
                self.type_die(Some(scope)).unwrap_or(self.die)
            }
            _ => self.die,
        }
    }

    fn namespace_die(&mut self, node: MetadataId) -> DieId {
        let view = self.di(node);
        let context = self.context_die(view.node("scope"));
        if let Some(&die) = self.nodes.get(&node) {
            return die;
        }
        let die = self.tree.child(context, TAG.get("namespace"));
        self.nodes.insert(node, die);
        self.string(die, "name", view.string("name"));
        if view.boolean("exportSymbols") {
            self.add(die, "export_symbols", Value::Flag);
        }
        die
    }

    // ------------------------------------------------------------ types

    pub fn type_die(&mut self, node: Option<MetadataId>) -> Option<DieId> {
        let node = node?;
        if let Some(&known) = self.nodes.get(&node) {
            return Some(known);
        }
        let view = self.di(node);
        view.kind?;
        let mut tag = tag_of(self.module, node);
        if view.is(K::SubroutineType) {
            tag = Some(TAG.get("subroutine_type"));
        }
        let tag = tag?;
        if tag == TAG.get("atomic_type") && self.version < 5 {
            return self.type_die(view.node("baseType"));
        }
        let context = self.context_die(view.node("scope"));
        if let Some(&die) = self.nodes.get(&node) {
            return Some(die);
        }
        let die = self.tree.child(context, tag);
        self.nodes.insert(node, die);
        match view.kind {
            Some(K::BasicType) => self.basic_type(die, node),
            Some(K::SubroutineType) => self.subroutine_type(die, node),
            Some(K::CompositeType) => self.composite_type(die, node),
            Some(K::DerivedType) => self.derived_type(die, node),
            _ => {}
        }
        Some(die)
    }

    fn basic_type(&mut self, die: DieId, node: MetadataId) {
        let view = self.di(node);
        self.string(die, "name", view.string("name"));
        if self.tree.dies[die].tag != TAG.get("unspecified_type") {
            if let Some(encoding) = view.keyword("encoding") {
                let number = ATE.number(&encoding).expect("a known encoding");
                self.add(
                    die,
                    "encoding",
                    Value::constant_form(i128::from(number), "data1"),
                );
            }
            let size = (view.integer("size") + 7) >> 3;
            self.add(die, "byte_size", Value::constant(size));
            let bits = view.integer("dataSize");
            if bits != 0 && bits != 8 * size && self.tree.dies[die].tag == TAG.get("base_type") {
                // `_BitInt(13)` is in two bytes.
                self.add(die, "bit_size", Value::constant(bits));
            }
        }
        if view.has_word("flags", "DIFlagBigEndian") {
            self.add(die, "endianity", Value::constant_form(1, "data1"));
        } else if view.has_word("flags", "DIFlagLittleEndian") {
            self.add(die, "endianity", Value::constant_form(2, "data1"));
        }
    }

    fn derived_type(&mut self, die: DieId, node: MetadataId) {
        let view = self.di(node);
        self.type_attribute(die, view.node("baseType"), "type");
        self.string(die, "name", view.string("name"));
        let tag = self.tree.dies[die].tag;
        let align = view.integer("align") >> 3;
        if tag == TAG.get("typedef") && self.version >= 5 && align != 0 {
            self.add(die, "alignment", Value::constant_form(align, "udata"));
        }
        let size = view.integer("size") >> 3;
        if size != 0 && !in_table(&TAG, &UNSIZED_POINTERS, tag) {
            self.add(die, "byte_size", Value::constant(size));
        }
        if tag == TAG.get("ptr_to_member_type") {
            self.type_attribute(die, view.node("extraData"), "containing_type");
        }
        self.access(die, node);
        if !view.has_word("flags", "DIFlagFwdDecl") {
            self.source_line(die, node);
        }
        if tag == TAG.get("template_alias") {
            self.template_parameters(die, view.nodes("extraData"));
        }
    }

    fn subroutine_type(&mut self, die: DieId, node: MetadataId) {
        let view = self.di(node);
        let types = view.operands("types");
        if let Some(first) = types.first().and_then(node_value) {
            self.type_attribute(die, Some(first), "type");
        }
        let prototyped = !(types.len() == 2 && types[1] == MetadataValue::Null);
        self.arguments(die, types);
        if prototyped && self.is_c() {
            self.add(die, "prototyped", Value::Flag);
        }
        if let Some(cc) = view.keyword("cc")
            && cc != "DW_CC_normal"
        {
            let number = CC.number(&cc).expect("a known calling convention");
            self.add(
                die,
                "calling_convention",
                Value::constant_form(i128::from(number), "data1"),
            );
        }
        if view.has_word("flags", "DIFlagLValueReference") {
            self.add(die, "reference", Value::Flag);
        }
        if view.has_word("flags", "DIFlagRValueReference") {
            self.add(die, "rvalue_reference", Value::Flag);
        }
    }

    /// llc's constructSubprogramArguments(): the parameter types after the return type, `...`
    /// for a trailing null.
    fn arguments(&mut self, die: DieId, types: &[MetadataValue]) {
        for argument in types.iter().skip(1) {
            let Some(argument) = node_value(argument) else {
                self.tree.child(die, TAG.get("unspecified_parameters"));
                continue;
            };
            let parameter = self.tree.child(die, TAG.get("formal_parameter"));
            self.type_attribute(parameter, Some(argument), "type");
            if self.di(argument).has_word("flags", "DIFlagArtificial") {
                self.add(parameter, "artificial", Value::Flag);
            }
        }
    }

    fn index_type(&mut self) -> DieId {
        if let Some(die) = self.index_type {
            return die;
        }
        let die = self.tree.child(self.die, TAG.get("base_type"));
        self.add(die, "name", Value::String(b"__ARRAY_SIZE_TYPE__".to_vec()));
        self.add(die, "byte_size", Value::constant(8));
        self.add(
            die,
            "encoding",
            Value::constant_form(i128::from(ATE.get("unsigned")), "data1"),
        );
        self.index_type = Some(die);
        die
    }

    fn default_lower_bound(&self) -> i128 {
        if in_table(&LANG, &FORTRAN_LANGUAGES, self.language) {
            return 1;
        }
        if self.is_c() || in_table(&LANG, &ZERO_LOWER_BOUND, self.language) {
            0
        } else {
            -1
        }
    }

    fn subrange(&mut self, array: DieId, node: MetadataId) {
        let view = self.di(node);
        let die = self.tree.child(array, TAG.get("subrange_type"));
        let index = self.index_type();
        self.add(die, "type", Value::Reference(index));
        if let Some(lower) = view.plain_integer("lowerBound") {
            let default = self.default_lower_bound();
            if default == -1 || lower != default {
                self.add(die, "lower_bound", Value::constant_form(lower, "sdata"));
            }
        }
        if let Some(count) = view.plain_integer("count")
            && count != -1
        {
            self.add(die, "count", Value::constant(count));
        }
        if let Some(upper) = view.plain_integer("upperBound") {
            self.add(die, "upper_bound", Value::constant_form(upper, "sdata"));
        }
        if let Some(stride) = view.plain_integer("stride") {
            self.add(die, "byte_stride", Value::constant_form(stride, "sdata"));
        }
    }

    fn composite_type(&mut self, die: DieId, node: MetadataId) {
        let view = self.di(node);
        let tag = self.tree.dies[die].tag;
        let flag = |word: &str| view.has_word("flags", word);
        if tag == TAG.get("array_type") {
            if flag("DIFlagVector") {
                self.add(die, "GNU_vector", Value::Flag);
                if self.is_padded_vector(node) {
                    let size = view.integer("size") >> 3;
                    self.add(die, "byte_size", Value::constant(size));
                }
            }
            self.type_attribute(die, view.node("baseType"), "type");
            for element in view.nodes("elements") {
                if is_kind(self.module, Some(element), K::Subrange) {
                    self.subrange(die, element);
                }
            }
        } else if tag == TAG.get("enumeration_type") {
            let base = view.node("baseType");
            let unsigned = base.is_some() && self.unsigned(base);
            if base.is_some() {
                self.type_attribute(die, base, "type");
                if flag("DIFlagEnumClass") {
                    self.add(die, "enum_class", Value::Flag);
                }
            }
            for element in view.nodes("elements") {
                if !is_kind(self.module, Some(element), K::Enumerator) {
                    continue;
                }
                let enumerator = self.tree.child(die, TAG.get("enumerator"));
                let element_view = self.di(element);
                self.add(
                    enumerator,
                    "name",
                    Value::String(element_view.string("name").to_vec()),
                );
                let value = enumerator_value(
                    &element_view.wide_integer("value"),
                    unsigned,
                    view.integer("size"),
                );
                self.add(enumerator, "const_value", value);
            }
        } else if [
            "structure_type",
            "class_type",
            "union_type",
            "interface_type",
        ]
        .iter()
        .any(|name| TAG.get(name) == tag)
        {
            if tag != TAG.get("interface_type") {
                self.template_parameters(die, view.nodes("templateParams"));
            }
            for element in view.nodes("elements") {
                self.element(die, element);
            }
            if flag("DIFlagExportSymbols") {
                self.add(die, "export_symbols", Value::Flag);
            }
            if let Some(holder) = view.node("vtableHolder") {
                self.type_attribute(die, Some(holder), "containing_type");
            }
            if flag("DIFlagTypePassByValue") {
                self.add(
                    die,
                    "calling_convention",
                    Value::constant_form(i128::from(CC.get("pass_by_value")), "data1"),
                );
            } else if flag("DIFlagTypePassByReference") {
                self.add(
                    die,
                    "calling_convention",
                    Value::constant_form(i128::from(CC.get("pass_by_reference")), "data1"),
                );
            }
        }
        self.string(die, "name", view.string("name"));
        if [
            "enumeration_type",
            "class_type",
            "structure_type",
            "union_type",
        ]
        .iter()
        .any(|name| TAG.get(name) == tag)
        {
            let forward = flag("DIFlagFwdDecl");
            let size = view.integer("size") >> 3;
            if size != 0 && (!forward || tag == TAG.get("enumeration_type")) {
                self.add(die, "byte_size", Value::constant(size));
            } else if !forward {
                self.add(die, "byte_size", Value::constant(0));
            }
            if forward {
                self.add(die, "declaration", Value::Flag);
            }
            self.access(die, node);
            if !forward {
                self.source_line(die, node);
            }
            let align = view.integer("align") >> 3;
            if align != 0 {
                self.add(die, "alignment", Value::constant_form(align, "udata"));
            }
        }
    }

    fn element(&mut self, die: DieId, element: MetadataId) {
        let view = self.di(element);
        match view.kind {
            Some(K::Subprogram) => {
                self.subprogram_die(element);
            }
            Some(K::DerivedType) => {
                let tag = tag_of(self.module, element);
                if tag == Some(TAG.get("friend")) {
                    let friend = self.tree.child(die, TAG.get("friend"));
                    self.type_attribute(friend, view.node("baseType"), "friend");
                } else if view.has_word("flags", "DIFlagStaticMember") {
                    self.static_member_die(element);
                } else {
                    self.member(die, element);
                }
            }
            _ => {}
        }
    }

    fn member(&mut self, parent: DieId, node: MetadataId) {
        let view = self.di(node);
        let tag = tag_of(self.module, node).expect("a member's tag");
        let die = self.tree.child(parent, tag);
        self.nodes.insert(node, die);
        self.string(die, "name", view.string("name"));
        self.type_attribute(die, view.node("baseType"), "type");
        self.source_line(die, node);
        let offset = view.integer("offset");
        if tag == TAG.get("inheritance") && view.has_word("flags", "DIFlagVirtual") {
            // A virtual base is at no fixed offset: `offset` is where the vtable has it, before
            // the address point. BaseAddr = ObAddr + *((*ObAddr) - Offset)
            let operation = |name: &str| OP.get(name) as u8;
            let mut bytes = vec![operation("dup"), operation("deref"), operation("constu")];
            bytes.extend(uleb128(offset as u64 as u128));
            bytes.extend([operation("minus"), operation("deref"), operation("plus")]);
            let location = Value::Expression(vec![Part::Bytes(bytes)]);
            self.add(die, "data_member_location", location);
        } else if view.has_word("flags", "DIFlagBitField") {
            self.add(die, "bit_size", Value::constant(view.integer("size")));
            self.add(die, "data_bit_offset", Value::constant(offset));
        } else {
            let align = view.integer("align") >> 3;
            if align != 0 {
                self.add(die, "alignment", Value::constant_form(align, "udata"));
            }
            self.add(die, "data_member_location", Value::constant(offset >> 3));
        }
        self.access(die, node);
        if view.has_word("flags", "DIFlagVirtual") {
            self.add(
                die,
                "virtuality",
                Value::constant_form(i128::from(VIRTUALITY.get("virtual")), "data1"),
            );
        }
        if view.has_word("flags", "DIFlagArtificial") {
            self.add(die, "artificial", Value::Flag);
        }
    }

    fn static_member_die(&mut self, node: MetadataId) -> DieId {
        let view = self.di(node);
        let context = self.context_die(view.node("scope"));
        if let Some(&die) = self.nodes.get(&node) {
            return die;
        }
        let tag = tag_of(self.module, node).expect("a static member's tag");
        let die = self.tree.child(context, tag);
        self.nodes.insert(node, die);
        self.string(die, "name", view.string("name"));
        self.type_attribute(die, view.node("baseType"), "type");
        self.source_line(die, node);
        self.add(die, "external", Value::Flag);
        self.add(die, "declaration", Value::Flag);
        self.access(die, node);
        if view.has_word("flags", "DIFlagArtificial") {
            self.add(die, "artificial", Value::Flag);
        }
        if let Some(&MetadataValue::TypedValue { ty, operand }) = view.field("extraData") {
            if let Some(constant) = self.constant(ty, operand, view.node("baseType")) {
                self.add(die, "const_value", constant);
            }
            if let Some(array) = self.integer_array_bytes(ty, operand) {
                self.add(die, "const_value", Value::Block(array));
            }
        }
        let align = view.integer("align") >> 3;
        if align != 0 {
            self.add(die, "alignment", Value::constant_form(align, "udata"));
        }
        die
    }

    // ------------------------------------------------------------ subprograms

    /// The DIE that stands for `node` where something refers to it or is declared in it: a
    /// declaration complete with its attributes; of a definition the abstract one if it was
    /// inlined or has no code here, else the one `add_function()` completes.
    pub fn subprogram_die(&mut self, node: MetadataId) -> DieId {
        let emitted = self.emitted.contains(&node) && !self.inlined.contains_key(&node);
        if emitted || self.minimal || !is_definition(self.module, node) {
            return self.subprogram_die_in(node, false);
        }
        self.abstract_die(node)
    }

    /// The DIE of `node` among the abstract DIEs or the others; a definition's is only created.
    fn subprogram_die_in(&mut self, node: MetadataId, abstract_die: bool) -> DieId {
        let known = |builder: &Self| {
            let dies = if abstract_die {
                &builder.abstract_dies
            } else {
                &builder.nodes
            };
            dies.get(&node).copied()
        };
        if let Some(die) = known(self) {
            return die;
        }
        let view = self.di(node);
        let declaration = view.node("declaration");
        let context = if self.minimal || declaration.is_some() {
            self.die
        } else {
            self.context_die(view.node("scope"))
        };
        if let Some(declaration) = declaration
            && !self.minimal
        {
            self.subprogram_die(declaration);
        }
        // Either may have created it.
        if let Some(die) = known(self) {
            return die;
        }
        let die = self.tree.child(context, TAG.get("subprogram"));
        if abstract_die {
            self.abstract_dies.insert(node, die);
        } else {
            self.nodes.insert(node, die);
        }
        if !is_definition(self.module, node) {
            self.subprogram_attributes(die, node);
        }
        die
    }

    /// llc's abstract subprogram: what all the code of a function that was inlined has in
    /// common, its name, type and arguments. Its code and its inlined copies refer to it, and it
    /// is the scope of what the function declares.
    pub fn abstract_die(&mut self, node: MetadataId) -> DieId {
        if let Some(&die) = self.abstract_dies.get(&node) {
            return die;
        }
        let die = self.subprogram_die_in(node, true);
        if !self.tree.dies[die].attributes.is_empty() {
            // Made, with all it has, while its context was.
            return die;
        }
        self.subprogram_attributes(die, node);
        let view = self.di(node);
        if !self.minimal || view.has_word("flags", "DIFlagNameIsSimplified") {
            self.template_parameters(die, view.nodes("templateParams"));
        }
        let form = if self.version >= 5 {
            "implicit_const"
        } else {
            "data1"
        };
        let inlined = i128::from(INL.get("inlined"));
        self.add(die, "inline", Value::constant_form(inlined, form));
        die
    }

    /// The parameters of an inlined subprogram's abstract DIE and what it declares, made once:
    /// llc makes them after the DIE, when the first function into which it was inlined is done,
    /// so that what was declared in it in between comes first. One made only as a scope gets
    /// none.
    fn abstract_children(&mut self, node: MetadataId) {
        let die = self.abstract_die(node);
        if !self.completed.insert(node) {
            return;
        }
        let mut object_pointer = None;
        let variables = self.inlined.get(&node).cloned().unwrap_or_default();
        for variable in self.arguments_of(node, &variables) {
            let parameter = self.tree.child(die, TAG.get("formal_parameter"));
            self.parameters.insert(variable, parameter);
            self.variable(parameter, variable);
            if self.di(variable).has_word("flags", "DIFlagObjectPointer") {
                object_pointer = Some(parameter);
            }
        }
        if let Some(object_pointer) = object_pointer {
            self.add(die, "object_pointer", Value::Reference(object_pointer));
        }
        self.retained(node);
    }

    /// The argument variables of `node` by number: those of `variables` and, as a parameter
    /// optimized out has no record left, of its retainedNodes, from which llc takes it too.
    fn arguments_of(&self, node: MetadataId, variables: &[MetadataId]) -> Vec<MetadataId> {
        let retained = self.di(node).nodes("retainedNodes");
        let mut candidates: Vec<MetadataId> = Vec::new();
        for &variable in variables.iter().chain(&retained) {
            if !candidates.contains(&variable) {
                candidates.push(variable);
            }
        }
        let mut arguments: Vec<(i128, MetadataId)> = Vec::new();
        for variable in candidates {
            if !is_kind(self.module, Some(variable), K::LocalVariable) {
                continue;
            }
            let view = self.di(variable);
            let argument = view.integer("arg");
            if argument != 0 && view.node("scope") == Some(node) {
                arguments.push((argument, variable));
            }
        }
        arguments.sort_by_key(|&(argument, _)| argument);
        arguments
            .into_iter()
            .map(|(_, variable)| variable)
            .collect()
    }

    /// What the retainedNodes of `node` declare besides its arguments: types, the types of
    /// local variables, whose own DIEs come with milestone 3, and for `finish()` imported names
    /// and static variables.
    fn retained(&mut self, node: MetadataId) {
        for retained in self.di(node).nodes("retainedNodes") {
            let view = self.di(retained);
            match view.kind {
                Some(K::LocalVariable) => {
                    self.type_die(view.node("type"));
                }
                Some(kind) if TYPE_KINDS.contains(&kind) => {
                    self.type_die(Some(retained));
                }
                Some(K::ImportedEntity | K::GlobalVariableExpression) => {
                    self.local_entities.push(retained);
                }
                _ => {}
            }
        }
    }

    /// llc's applySubprogramDefinitionAttributes(): what a definition with a declaration
    /// adds, true when it refers to the declaration.
    fn subprogram_definition_attributes(&mut self, die: DieId, node: MetadataId) -> bool {
        let view = self.di(node);
        let declaration = view.node("declaration");
        let mut declaration_linkage: &[u8] = b"";
        if let Some(declaration) = declaration
            && !self.minimal
        {
            let declaration_view = self.di(declaration);
            let types = self.types(node);
            let declaration_types = self.types(declaration);
            if let (Some(first), Some(declared)) = (types.first(), declaration_types.first())
                && let Some(first) = node_value(first)
                && node_value(declared) != Some(first)
            {
                self.type_attribute(die, Some(first), "type");
            }
            declaration_linkage = declaration_view.string("linkageName");
            if self.file_index(declaration_view.node("file")) != self.file_index(view.node("file"))
                && let Some(index) = self.file_index(view.node("file"))
            {
                self.add(die, "decl_file", Value::constant(i128::from(index)));
            }
            if view.integer("line") != declaration_view.integer("line") {
                self.add(die, "decl_line", Value::constant(view.integer("line")));
            }
        }
        if !view.has_word("spFlags", "DISPFlagDefinition") {
            self.template_parameters(die, view.nodes("templateParams"));
        }
        let linkage = view.string("linkageName");
        if !linkage.is_empty() && linkage != declaration_linkage {
            self.linkage_name(die, linkage);
        }
        let Some(declaration) = declaration.filter(|_| !self.minimal) else {
            return false;
        };
        let specification = self.subprogram_die(declaration);
        self.add(die, "specification", Value::Reference(specification));
        true
    }

    fn types(&self, node: MetadataId) -> &'m [MetadataValue] {
        match self.di(node).node("type") {
            Some(subroutine) => self.di(subroutine).operands("types"),
            None => &[],
        }
    }

    /// llc's applySubprogramAttributes(): with line tables only, just the name, and the source
    /// line for profiling.
    fn subprogram_attributes(&mut self, die: DieId, node: MetadataId) {
        // With line tables only, just the name, and the source line for profiling.
        let located = !self.minimal || self.profiling;
        if located && self.subprogram_definition_attributes(die, node) {
            return;
        }
        let view = self.di(node);
        self.string(die, "name", view.string("name"));
        if located {
            self.source_line(die, node);
        }
        if self.minimal {
            return;
        }
        let flags = view.words("flags");
        let sp_flags = view.words("spFlags");
        let flag = |word: &str| flags.iter().any(|f| f == word);
        let sp_flag = |word: &str| sp_flags.iter().any(|f| f == word);
        if flag("DIFlagPrototyped") && self.is_c() {
            self.add(die, "prototyped", Value::Flag);
        }
        let subroutine = view.node("type");
        let types = self.types(node);
        if let Some(cc) = subroutine.and_then(|s| self.di(s).keyword("cc"))
            && cc != "DW_CC_normal"
        {
            let number = CC.number(&cc).expect("a known calling convention");
            self.add(
                die,
                "calling_convention",
                Value::constant_form(i128::from(number), "data1"),
            );
        }
        if let Some(first) = types.first().and_then(node_value) {
            self.type_attribute(die, Some(first), "type");
        }
        let virtuality = if sp_flag("DISPFlagPureVirtual") {
            VIRTUALITY.get("pure_virtual")
        } else if sp_flag("DISPFlagVirtual") {
            VIRTUALITY.get("virtual")
        } else {
            0
        };
        if virtuality != 0 {
            self.add(
                die,
                "virtuality",
                Value::constant_form(i128::from(virtuality), "data1"),
            );
            // -1: not known.
            if let Some(index) = view.plain_integer("virtualIndex")
                && index != -1
                && index != 0xFFFF_FFFF
            {
                let mut bytes = vec![OP.get("constu") as u8];
                bytes.extend(uleb128(index as u128));
                self.add(
                    die,
                    "vtable_elem_location",
                    Value::Expression(vec![Part::Bytes(bytes)]),
                );
            }
            if let Some(containing) = view.node("containingType") {
                // It gets no DIE for this alone, as with llc.
                match self.nodes.get(&containing) {
                    Some(&type_die) => {
                        self.add(die, "containing_type", Value::Reference(type_die));
                    }
                    None => self.containing_types.push((die, containing)),
                }
            }
        }
        if !sp_flag("DISPFlagDefinition") {
            self.add(die, "declaration", Value::Flag);
            self.arguments(die, types);
        }
        if flag("DIFlagArtificial") {
            self.add(die, "artificial", Value::Flag);
        }
        if !sp_flag("DISPFlagLocalToUnit") {
            self.add(die, "external", Value::Flag);
        }
        self.access(die, node);
        for (word, attribute) in [
            ("DIFlagExplicit", "explicit"),
            ("DIFlagLValueReference", "reference"),
            ("DIFlagRValueReference", "rvalue_reference"),
            ("DIFlagNoReturn", "noreturn"),
        ] {
            if flag(word) {
                self.add(die, attribute, Value::Flag);
            }
        }
        for (word, attribute) in [
            ("DISPFlagPure", "pure"),
            ("DISPFlagElemental", "elemental"),
            ("DISPFlagRecursive", "recursive"),
        ] {
            if sp_flag(word) {
                self.add(die, attribute, Value::Flag);
            }
        }
        if self.version >= 5 && sp_flag("DISPFlagDeleted") {
            self.add(die, "deleted", Value::Flag);
        }
    }

    /// The DIEs a function's code needs: its own, with its range, and what the subprograms
    /// inlined into it and called by it declare.
    pub fn add_function(&mut self, function: &DebugFunction) {
        let node = function.subprogram;
        self.ranges.push((
            function.begin.clone(),
            function.end.clone(),
            function.section.clone(),
        ));
        if self.minimal {
            // llc describes a function in a unit of line tables only where something was
            // inlined into it, and the inlined ones by name.
            if function.inlined.is_empty() && !self.profiling {
                return;
            }
            for &subprogram in &function.inlined {
                self.abstract_die(subprogram);
            }
        } else {
            for &subprogram in &function.inlined {
                self.abstract_children(subprogram);
            }
        }
        let die = self.subprogram_die_in(node, false);
        self.add(
            die,
            "low_pc",
            Value::Address(function.begin.as_str().into()),
        );
        self.add(
            die,
            "high_pc",
            Value::Length {
                end: function.end.clone(),
                begin: function.begin.clone(),
            },
        );
        if self.minimal {
            if self.inlined.contains_key(&node) {
                let origin = self.abstract_die(node);
                self.add(die, "abstract_origin", Value::Reference(origin));
                return;
            }
            self.subprogram_attributes(die, node);
            let view = self.di(node);
            if view.has_word("flags", "DIFlagNameIsSimplified") {
                self.template_parameters(die, view.nodes("templateParams"));
            }
            return;
        }
        let mut origin = None;
        if self.inlined.contains_key(&node) {
            // Its parameters refer to the abstract ones, also when it is inlined only into a
            // later function.
            self.abstract_children(node);
            origin = Some(self.abstract_die(node));
        }
        match origin {
            Some(origin) => self.add(die, "abstract_origin", Value::Reference(origin)),
            None => self.subprogram_attributes(die, node),
        }
        let mut object_pointer = None;
        for variable in self.arguments_of(node, &function.variables) {
            let parameter = self.tree.child(die, TAG.get("formal_parameter"));
            match self.parameters.get(&variable) {
                Some(&abstract_parameter) => {
                    self.add(
                        parameter,
                        "abstract_origin",
                        Value::Reference(abstract_parameter),
                    );
                }
                None => self.variable(parameter, variable),
            }
            if self.di(variable).has_word("flags", "DIFlagObjectPointer") {
                object_pointer = Some(parameter);
            }
        }
        let types = self.types(node);
        if types.len() > 1 && types.last() == Some(&MetadataValue::Null) {
            self.tree.child(die, TAG.get("unspecified_parameters"));
        }
        if origin.is_none() {
            // llc gives a definition its attributes, and these with them, after its scope's
            // children.
            self.template_parameters(die, self.di(node).nodes("templateParams"));
            self.retained(node);
        }
        // Only optimized code retains its variables.
        for &variable in &function.variables {
            self.type_die(self.di(variable).node("type"));
        }
        for &subprogram in &function.called {
            self.subprogram_die(subprogram);
        }
        if let Some(object_pointer) = object_pointer {
            // llc adds it with the code's attributes, before the rest.
            self.tree.dies[die].attributes.insert(
                2,
                (AT.get("object_pointer"), Value::Reference(object_pointer)),
            );
        }
    }

    /// What waits until every type that gets a DIE has one.
    pub fn finish(&mut self) {
        for (die, node) in std::mem::take(&mut self.containing_types) {
            if let Some(&type_die) = self.nodes.get(&node) {
                self.add(die, "containing_type", Value::Reference(type_die));
            }
        }
    }

    /// llc's getOrCreateImportedEntityDIE(): a using-declaration or directive, None for an
    /// entity we write no DIE for.
    pub fn imported_die(&mut self, node: MetadataId) -> Option<DieId> {
        if let Some(&die) = self.nodes.get(&node) {
            return Some(die);
        }
        let context = self.context_die(self.di(node).node("scope"));
        self.imported_die_in(context, node)
    }

    fn imported_die_in(&mut self, context: DieId, node: MetadataId) -> Option<DieId> {
        let view = self.di(node);
        let tag = tag_of(self.module, node)?;
        let entity = view.node("entity")?;
        let target = match self.di(entity).kind {
            Some(K::Namespace) => Some(self.namespace_die(entity)),
            Some(K::Subprogram) => Some(self.subprogram_die(entity)),
            Some(kind) if TYPE_KINDS.contains(&kind) => self.type_die(Some(entity)),
            Some(K::GlobalVariable) => Some(self.global_die(entity, &[])),
            Some(K::ImportedEntity) => self.imported_die(entity),
            _ => self.nodes.get(&entity).copied(),
        }?;
        let die = self.tree.child(context, tag);
        self.nodes.insert(node, die);
        self.source_line(die, node);
        self.add(die, "import", Value::Reference(target));
        self.string(die, "name", view.string("name"));
        for element in view.nodes("elements") {
            if is_kind(self.module, Some(element), K::ImportedEntity) {
                self.imported_die_in(die, element);
            }
        }
        Some(die)
    }

    fn variable(&mut self, die: DieId, node: MetadataId) {
        let view = self.di(node);
        self.string(die, "name", view.string("name"));
        let align = view.integer("align") >> 3;
        if align != 0 {
            self.add(die, "alignment", Value::constant_form(align, "udata"));
        }
        self.source_line(die, node);
        self.type_attribute(die, view.node("type"), "type");
        if view.has_word("flags", "DIFlagArtificial") {
            self.add(die, "artificial", Value::Flag);
        }
    }

    // ------------------------------------------------------------ templates

    /// llc's addTemplateParams(): a DIE for each template parameter, under `die`.
    fn template_parameters(&mut self, die: DieId, parameters: Vec<MetadataId>) {
        for parameter in parameters {
            let view = self.di(parameter);
            if !view.is(K::TemplateTypeParameter) && !view.is(K::TemplateValueParameter) {
                continue;
            }
            let Some(tag) = tag_of(self.module, parameter) else {
                continue;
            };
            let child = self.tree.child(die, tag);
            if view.is(K::TemplateTypeParameter) || tag == TAG.get("template_value_parameter") {
                self.type_attribute(child, view.node("type"), "type");
            }
            self.string(child, "name", view.string("name"));
            if view.boolean("defaulted") {
                self.add(child, "default_value", Value::Flag);
            }
            if view.is(K::TemplateValueParameter) {
                self.template_value(child, tag, parameter);
            }
        }
    }

    /// The `DW_AT_const_value` of the integer or floating-point constant `operand`, a value of the
    /// debug type `node`; None for anything else.
    fn constant(&self, ty: TypeRef, operand: OperandId, node: Option<MetadataId>) -> Option<Value> {
        let value = self.module.operand(operand).ok()?.value?;
        let ty = self.module.ty(ty);
        Some(match self.module.value(value).ok()?.constant()? {
            Constant::Integer(number) => {
                let Type::Integer(bits) = *ty else {
                    return None;
                };
                constant_value(&number.to_bigint(), self.unsigned(node), bits)
            }
            &Constant::Bool(flag) => {
                constant_value(&i32::from(flag).into(), self.unsigned(node), 1)
            }
            // llc writes the bits of a floating-point constant as an unsigned integer.
            &Constant::Floating(pattern) => {
                let bits = match ty {
                    Type::Half | Type::BFloat => 16,
                    Type::Float => 32,
                    Type::Double => 64,
                    Type::X86Fp80 => 80,
                    _ => 128,
                };
                constant_value(&pattern.into(), true, bits)
            }
            _ => return None,
        })
    }

    /// The bytes of a constant array of integers of whole bytes, each in little-endian order, as
    /// llc writes a static member's array; None for anything else and for more than a one-byte
    /// length's worth.
    fn integer_array_bytes(&self, ty: TypeRef, operand: OperandId) -> Option<Vec<u8>> {
        let value = self.module.operand(operand).ok()?.value?;
        let data = match self.module.value(value).ok()?.constant()? {
            Constant::ByteString(bytes) => bytes.clone(),
            Constant::Aggregate(elements) if !elements.is_empty() => {
                let Type::Array { element, .. } = self.module.ty(ty) else {
                    return None;
                };
                let Type::Integer(bits) = *self.module.ty(*element) else {
                    return None;
                };
                if bits % 8 != 0 {
                    return None;
                }
                let modulus = num_bigint::BigInt::from(1) << bits;
                let mut data = Vec::new();
                for &element in elements {
                    let value = self.module.operand(element).ok()?.value?;
                    let Constant::Integer(number) = self.module.value(value).ok()?.constant()?
                    else {
                        return None;
                    };
                    let number = ((number.to_bigint() % &modulus) + &modulus) % &modulus;
                    let (_, mut bytes) = number.to_bytes_le();
                    bytes.resize((bits / 8) as usize, 0);
                    data.extend(bytes);
                }
                data
            }
            _ => return None,
        };
        (data.len() <= 0xFF).then_some(data)
    }

    /// The value of a template value parameter, as llc's constructTemplateValueParameterDIE():
    /// a constant, the address of a global, a template's name or the parameters of a pack.
    fn template_value(&mut self, die: DieId, tag: u32, parameter: MetadataId) {
        let view = self.di(parameter);
        match view.field("value") {
            Some(&MetadataValue::TypedValue { ty, operand }) => {
                let module = self.module;
                let Some(value) = module.operand(operand).ok().and_then(|o| o.value) else {
                    return;
                };
                let Ok(data) = module.value(value) else {
                    return;
                };
                if let Some(constant) = self.constant(ty, operand, view.node("type")) {
                    self.add(die, "const_value", constant);
                    return;
                }
                if !matches!(
                    data.kind,
                    ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_)
                ) {
                    return;
                }
                let name = module.name(value).ok().flatten().unwrap_or_default();
                let symbol = self.target.symbol(name);
                let stack_value = Part::Bytes(vec![OP.get("stack_value") as u8]);
                self.add(
                    die,
                    "location",
                    Value::Expression(vec![Part::AddressOperation(symbol), stack_value]),
                );
            }
            Some(MetadataValue::String(name)) if tag == TAG.get("GNU_template_template_param") => {
                self.add(die, "GNU_template_name", Value::String(name.to_vec()));
            }
            Some(&MetadataValue::Node(pack)) if tag == TAG.get("GNU_template_parameter_pack") => {
                let parameters = super::metadata::tuple_operands(self.module, pack)
                    .iter()
                    .filter_map(node_value)
                    .collect();
                self.template_parameters(die, parameters);
            }
            _ => {}
        }
    }

    // ------------------------------------------------------------ globals

    /// llc's getOrCreateGlobalVariableDIE(): `variable` with the globals that hold it and
    /// their expressions.
    pub fn global_die(
        &mut self,
        variable: MetadataId,
        locations: &[(Option<GlobalId>, Option<MetadataId>)],
    ) -> DieId {
        if let Some(&known) = self.nodes.get(&variable) {
            return known;
        }
        let view = self.di(variable);
        let context = self.context_die(view.node("scope"));
        let die = self.tree.child(context, TAG.get("variable"));
        self.nodes.insert(variable, die);
        if let Some(declaration) = view.node("declaration") {
            let specification = self.static_member_die(declaration);
            self.add(die, "specification", Value::Reference(specification));
            if view.node("type") != self.di(declaration).node("baseType") {
                self.type_attribute(die, view.node("type"), "type");
            }
        } else {
            self.string(die, "name", view.string("name"));
            self.type_attribute(die, view.node("type"), "type");
            if !view.boolean("isLocal") {
                self.add(die, "external", Value::Flag);
            }
            self.source_line(die, variable);
        }
        if !view.boolean("isDefinition") {
            self.add(die, "declaration", Value::Flag);
        }
        let align = view.integer("align") >> 3;
        if align != 0 {
            self.add(die, "alignment", Value::constant_form(align, "udata"));
        }
        self.template_parameters(die, view.nodes("templateParams"));
        self.global_location(die, locations);
        self.linkage_name(die, view.string("linkageName"));
        die
    }

    fn global_location(
        &mut self,
        die: DieId,
        locations: &[(Option<GlobalId>, Option<MetadataId>)],
    ) {
        let mut parts: Vec<Part> = Vec::new();
        for &(global, expression) in locations {
            let Some(operations) = expression_operations(self.module, expression) else {
                continue;
            };
            if locations.len() == 1 && is_constant(&operations) {
                let (opcode, value) = &operations[0];
                let form = if opcode == "DW_OP_constu" {
                    "udata"
                } else {
                    "sdata"
                };
                self.add(die, "const_value", Value::constant_form(*value, form));
                return;
            }
            let Some(global) = global else {
                continue;
            };
            let Ok(data) = self.module.global(global) else {
                continue;
            };
            let name = self
                .module
                .name(data.value)
                .ok()
                .flatten()
                .unwrap_or_default();
            let symbol = self.target.symbol(name);
            if data.properties().thread_local.is_some() {
                let Some(offset) = self.target.thread_local_offset(&symbol) else {
                    continue;
                };
                parts.push(Part::ConstantOperation(offset));
                parts.push(Part::Bytes(vec![OP.get("GNU_push_tls_address") as u8]));
            } else {
                parts.push(Part::AddressOperation(symbol));
            }
            let Some(encoded) = encode_operations(&operations) else {
                return;
            };
            parts.push(Part::Bytes(encoded));
        }
        if !parts.is_empty() {
            parts.retain(|part| *part != Part::Bytes(Vec::new()));
            self.add(die, "location", Value::Expression(parts));
        }
    }
}

/// The signed 64-bit number with the bits of `value`.
fn signed64(value: i128) -> i128 {
    i128::from(value as i64)
}

/// A constant of `bits` bits, any extension of which is `number`, as llc's addConstantValue():
/// a number up to 64 bits, else a block of the constant's bytes. (llc drops the bits of an
/// incomplete last byte, of a `_BitInt(100)`.)
fn constant_value(number: &num_bigint::BigInt, unsigned: bool, bits: u32) -> Value {
    let modulus = num_bigint::BigInt::from(1) << bits;
    let mut number = ((number % &modulus) + &modulus) % &modulus;
    if bits > 64 {
        let (_, mut bytes) = number.to_bytes_le();
        bytes.resize(bits.div_ceil(8) as usize, 0);
        return Value::Block(bytes);
    }
    if !unsigned && number.bit(u64::from(bits) - 1) {
        number -= modulus;
    }
    let number = num_traits::ToPrimitive::to_i128(&number).expect("at most 64 bits");
    Value::constant_form(number, if unsigned { "udata" } else { "sdata" })
}

/// `value` of an enumeration type of `bits` bits. All enumerators of a type wider than 64 bits
/// are blocks of the type's size, as clang writes them. (llc, reading text, takes the width from
/// the digits and drops the bits of an incomplete last byte.)
fn enumerator_value(value: &IntegerValue, unsigned: bool, bits: i128) -> Value {
    if bits <= 64
        && let Some(value) = num_traits::ToPrimitive::to_i128(value)
        && (-(1i128 << 63)..1 << 64).contains(&value)
    {
        return if unsigned {
            Value::constant_form(value.rem_euclid(1 << 64), "udata")
        } else {
            Value::constant_form(signed64(value), "sdata")
        };
    }
    let value = value.to_bigint();
    // A negative number needs as many bits as its complement, and the sign.
    let magnitude = if value.sign() == num_bigint::Sign::Minus {
        -&value - 1
    } else {
        value.clone()
    };
    let width = i128::from(magnitude.bits()) + i128::from(!unsigned);
    let size = (bits.max(width) + 7) / 8;
    let size = usize::try_from(size).expect("the size of an enumerator");
    // Two's complement, extended to the size.
    let mut bytes = value.to_signed_bytes_le();
    let fill = if value.sign() == num_bigint::Sign::Minus {
        0xff
    } else {
        0
    };
    bytes.resize(size, fill);
    Value::Block(bytes)
}

/// The subprograms inlined into `functions`, each with the argument variables that the functions'
/// records name.
fn inlined_arguments(
    module: &Module,
    functions: &[DebugFunction],
) -> HashMap<MetadataId, Vec<MetadataId>> {
    let mut result: HashMap<MetadataId, Vec<MetadataId>> = HashMap::default();
    for function in functions {
        for &subprogram in &function.inlined {
            result.entry(subprogram).or_default();
        }
    }
    if !result.is_empty() {
        for function in functions {
            for &variable in &function.variables {
                let view = DI::new(module, variable);
                if let Some(scope) = view.node("scope")
                    && view.integer("arg") != 0
                    && let Some(arguments) = result.get_mut(&scope)
                    && !arguments.contains(&variable)
                {
                    arguments.push(variable);
                }
            }
        }
    }
    result
}

/// The operations of a `DIExpression` as (DW_OP name, operand) pairs, the operand 0 for those
/// that take none and signed for `DW_OP_consts`; None when it is not one.
pub fn expression_operations(
    module: &Module,
    expression: Option<MetadataId>,
) -> Option<Vec<(String, i128)>> {
    let Some(expression) = expression else {
        return Some(Vec::new());
    };
    let view = DI::new(module, expression);
    if !view.is(K::Expression) {
        return None;
    }
    let mut result = Vec::new();
    let mut pending: Option<String> = None;
    for (_, value) in view.fields() {
        let words = super::metadata::words(value);
        if !words.is_empty() {
            if let Some(name) = pending.take() {
                result.push((name, 0));
            }
            pending = words.into_iter().next();
        } else if let (MetadataValue::Integer(number), Some(name)) = (value, pending.as_ref()) {
            let mut number = num_traits::ToPrimitive::to_i128(number).unwrap_or(0);
            // LLVM prints every operand as an unsigned 64-bit number.
            if name == "DW_OP_consts" {
                number = signed64(number);
            }
            result.push((name.clone(), number));
            pending = None;
        } else {
            return None;
        }
    }
    if let Some(name) = pending {
        result.push((name, 0));
    }
    Some(result)
}

pub fn is_constant(operations: &[(String, i128)]) -> bool {
    operations.len() == 2
        && matches!(operations[0].0.as_str(), "DW_OP_constu" | "DW_OP_consts")
        && operations[1].0 == "DW_OP_stack_value"
}

/// The bytes of the operations after a global's address, None for one milestone 1 does not
/// translate.
fn encode_operations(operations: &[(String, i128)]) -> Option<Vec<u8>> {
    let mut out = Vec::new();
    enum Operand {
        Unsigned,
        Signed,
        Byte,
        None,
    }
    for (name, operand) in operations {
        let kind = match name.as_str() {
            "DW_OP_plus_uconst" | "DW_OP_constu" => Operand::Unsigned,
            "DW_OP_consts" => Operand::Signed,
            "DW_OP_deref_size" => Operand::Byte,
            "DW_OP_plus" | "DW_OP_minus" | "DW_OP_mul" | "DW_OP_div" | "DW_OP_mod"
            | "DW_OP_and" | "DW_OP_or" | "DW_OP_xor" | "DW_OP_shl" | "DW_OP_shr" | "DW_OP_shra"
            | "DW_OP_neg" | "DW_OP_not" | "DW_OP_dup" | "DW_OP_over" | "DW_OP_deref"
            | "DW_OP_stack_value" => Operand::None,
            _ => return None,
        };
        if name == "DW_OP_constu" && (0..32).contains(operand) {
            out.push(OP.get("lit0") as u8 + *operand as u8);
            continue;
        }
        out.push(OP.number(name).expect("a known operation") as u8);
        match kind {
            Operand::Unsigned => out.extend(uleb128(*operand as u128)),
            Operand::Signed => out.extend(sleb128(*operand)),
            Operand::Byte => out.push(*operand as u8),
            Operand::None => {}
        }
    }
    Some(out)
}
