//! Python's view of the named types while it reads the text. Python's parser builds the module
//! as it goes: a struct named before its definition is an opaque struct until the definition
//! fills it in, and a constant or a global is checked against the types as far as the text has
//! defined them. Rust resolves constants once the module is complete, so the reader remembers
//! how far the text had come (the number of named types defined then, as the module's slots
//! count them) and where each name was first mentioned (Python's `_undefined_types`).
use std::cell::{Cell, RefCell};

use super::{ParseError, error};
use crate::hash::HashMap;
use crate::llvm_ir::{Module, Type, TypeName};

/// Python's messages of the checks made in text order, which come ahead of the module's
/// "Use of undefined type" ([`first_undefined_type`]).
pub(super) const WRONG_ELEMENT_COUNT: &str = "Initializer with struct type has wrong # elements";
pub(super) const INVALID_NULL: &str = "Invalid type for null constant";
pub(super) const PACKEDNESS: &str = "Packed'ness of initializer and type don't match";
pub(super) const UNSIZED_GLOBAL: &str = "Global variable definition must have a sized type";

/// Whether `error` is one of the checks above, which Python reports while reading the text.
pub(super) fn is_text_order_error(error: &ParseError) -> bool {
    [
        WRONG_ELEMENT_COUNT,
        INVALID_NULL,
        PACKEDNESS,
        UNSIZED_GLOBAL,
    ]
    .contains(&error.message.as_str())
        || matches!(
            error.message.as_str(),
            "Invalid type for undef constant" | "Invalid type for poison constant"
        )
}

/// A type name as Python's messages spell it: the key, without quotes.
pub(super) fn display_name(name: &TypeName) -> String {
    match name {
        TypeName::Named(bytes) => crate::bytes::ByteStrExt::to_text(bytes.as_slice()),
        TypeName::Number(number) => number.to_string(),
    }
}

struct References {
    /// The line that mentions without a line of their own are placed at.
    line: usize,
    /// Each name's first mention: its line, and how many mentions came before it.
    first: HashMap<TypeName, (usize, usize)>,
    count: usize,
}

thread_local! {
    static REFERENCES: RefCell<Option<References>> = const { RefCell::new(None) };
    /// The named types the constant being resolved may see as defined, as module slots.
    static VISIBLE_TYPES: Cell<usize> = const { Cell::new(usize::MAX) };
}

/// Records the mentions of named types while it lives (one module being read).
pub(super) struct Recording(Option<References>);

impl Recording {
    pub(super) fn start() -> Self {
        let previous = REFERENCES.with(|references| {
            references.replace(Some(References {
                line: 1,
                first: HashMap::default(),
                count: 0,
            }))
        });
        Recording(previous)
    }
}

impl Drop for Recording {
    fn drop(&mut self) {
        let previous = self.0.take();
        REFERENCES.with(|references| *references.borrow_mut() = previous);
        VISIBLE_TYPES.with(|visible| visible.set(usize::MAX));
    }
}

/// The line of what is read now, for the mentions found in its spelling.
pub(super) fn set_line(line: usize) {
    REFERENCES.with(|references| {
        if let Some(references) = references.borrow_mut().as_mut() {
            references.line = line;
        }
    });
}

/// A mention of the type `%name`, on `line` or else on the line of what is read now.
pub(super) fn record(name: &TypeName, line: Option<usize>) {
    REFERENCES.with(|references| {
        if let Some(references) = references.borrow_mut().as_mut() {
            let line = line.unwrap_or(references.line);
            let seen = references.count;
            references.count += 1;
            if let Some(first) = references.first.get_mut(name) {
                *first = (*first).min((line, seen));
            } else {
                references.first.insert(name.clone(), (line, seen));
            }
        }
    });
}

/// Python's `_finish_module`: the first type mentioned but never defined, where it was
/// first mentioned.
pub(super) fn first_undefined_type(graph: &Module) -> Option<ParseError> {
    REFERENCES.with(|references| {
        let references = references.borrow();
        let (name, &(line, _)) = references
            .as_ref()?
            .first
            .iter()
            .filter(|(name, _)| graph.type_definition(*name).is_none())
            .min_by_key(|(_, first)| **first)?;
        Some(error(
            line,
            format!("Use of undefined type named '%{}'", display_name(name)),
        ))
    })
}

/// The constants resolved from now on were read when the module had `count` named types.
pub(super) fn set_visible_types(count: usize) {
    VISIBLE_TYPES.with(|visible| visible.set(count));
}

/// Whether `ty`, a type the module prepared, was an opaque struct where the text used it: one
/// never defined, one defined further down, or one declared `opaque`.
pub(super) fn is_opaque_struct(graph: &Module, ty: &Type) -> bool {
    match ty {
        Type::Named(_) => true,
        Type::Identified(id) => {
            id.definition_index() >= VISIBLE_TYPES.with(Cell::get)
                || graph
                    .named_type(*id)
                    .is_ok_and(|definition| definition.body.is_none())
        }
        _ => false,
    }
}

/// Python's `is_sized_type` of a global's type, with the structs the text had not defined
/// yet opaque: None if the type cannot be a global's at all, which another message reports.
pub(super) fn is_sized_global_type(graph: &Module, ty: &Type) -> Option<bool> {
    if !is_valid_element_type(ty) {
        return None;
    }
    Some(is_sized(graph, ty, &mut Vec::new()))
}

fn is_valid_element_type(ty: &Type) -> bool {
    !matches!(
        ty,
        Type::Function { .. }
            | Type::Void
            | Type::Label
            | Type::Metadata
            | Type::Token
            | Type::X86Amx
    )
}

fn is_sized(graph: &Module, ty: &Type, visiting: &mut Vec<usize>) -> bool {
    if !is_valid_element_type(ty) {
        return false;
    }
    match ty {
        Type::Vector {
            scalable, element, ..
        } => !scalable && is_sized(graph, graph.ty(*element), visiting),
        Type::Array { element, .. } => is_sized(graph, graph.ty(*element), visiting),
        Type::Struct { fields, .. } => fields
            .iter()
            .all(|field| is_sized(graph, graph.ty(*field), visiting)),
        Type::Named(_) => false,
        Type::Identified(id) => {
            if is_opaque_struct(graph, ty) || visiting.contains(&id.definition_index()) {
                return false;
            }
            let Some(body) = graph
                .named_type(*id)
                .ok()
                .and_then(|definition| definition.body)
            else {
                return false;
            };
            visiting.push(id.definition_index());
            let sized = is_sized(graph, graph.ty(body), visiting);
            visiting.pop();
            sized
        }
        _ => true,
    }
}
