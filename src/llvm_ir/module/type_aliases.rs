//! Bind nominal structs while expanding transparent reader type aliases.
use super::{IrError, NamedTypeDefinition, NamedTypeId, Type, TypeName, TypeRef, TypeTable};
use crate::hash::{HashMap, HashSet};

pub(super) struct AliasResolver<'a> {
    module: u64,
    definitions: &'a [NamedTypeDefinition],
    names: &'a HashMap<TypeName, usize>,
    allow_unknown: bool,
    keep_names: bool,
    active: HashSet<usize>,
    resolved: HashMap<usize, TypeRef>,
    /// The result of `walk` for each type walked whole.
    walked: HashMap<TypeRef, TypeRef>,
}

impl<'a> AliasResolver<'a> {
    pub(super) fn new(
        module: u64,
        definitions: &'a [NamedTypeDefinition],
        names: &'a HashMap<TypeName, usize>,
        allow_unknown: bool,
        keep_names: bool,
    ) -> Self {
        Self {
            module,
            definitions,
            names,
            allow_unknown,
            keep_names,
            active: HashSet::default(),
            resolved: HashMap::default(),
            walked: HashMap::default(),
        }
    }

    pub(super) fn normalize(
        &mut self,
        types: &mut TypeTable,
        ty: TypeRef,
    ) -> Result<TypeRef, IrError> {
        match self.walk(types, ty) {
            // Invalid alias cycles may be staged in declarations for later
            // diagnostics. Never partially expand such a cycle or grow it each
            // time another declaration is registered.
            Err(IrError::InvalidType) if self.allow_unknown => super::type_binding::bind(
                types,
                ty,
                self.module,
                self.definitions.len(),
                self.names,
                true,
            ),
            result => result,
        }
    }

    fn reference(&mut self, types: &mut TypeTable, slot: usize) -> Result<TypeRef, IrError> {
        let definitions = self.definitions;
        let definition = definitions.get(slot).ok_or(IrError::InvalidHandle)?;
        if definition
            .body
            .is_none_or(|body| matches!(types[body], Type::Struct { .. }))
        {
            return Ok(types.intern(if self.keep_names {
                Type::Named(definition.name.clone())
            } else {
                Type::Identified(NamedTypeId {
                    module: self.module,
                    slot,
                })
            }));
        }
        if let Some(&ty) = self.resolved.get(&slot) {
            return Ok(ty);
        }
        if !self.active.insert(slot) {
            return Err(IrError::InvalidType);
        }
        let result = self.walk(types, definition.body.unwrap());
        self.active.remove(&slot);
        let ty = result?;
        self.resolved.insert(slot, ty);
        Ok(ty)
    }

    fn walk(&mut self, types: &mut TypeTable, ty: TypeRef) -> Result<TypeRef, IrError> {
        if let Some(&walked) = self.walked.get(&ty) {
            return Ok(walked);
        }
        let result = match &types[ty] {
            Type::Named(name) => match self.names.get(name) {
                Some(&slot) => return self.reference(types, slot),
                None if self.allow_unknown => ty,
                None => return Err(IrError::InvalidType),
            },
            Type::Identified(id) => {
                if id.module != self.module {
                    return Err(IrError::ForeignHandle);
                }
                let slot = id.slot;
                return self.reference(types, slot);
            }
            other if other.any_child(|_| true) => {
                let other = other.clone();
                let mapped = other.map_children(|child| self.walk(types, child))?;
                if mapped == other {
                    ty
                } else {
                    types.intern(mapped)
                }
            }
            _ => ty,
        };
        self.walked.insert(ty, result);
        Ok(result)
    }
}
