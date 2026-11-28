//! Bind nominal structs while expanding transparent reader type aliases.
use super::{IrError, NamedTypeDefinition, NamedTypeId, Type, TypeName};
use crate::hash::{HashMap, HashSet};

pub(super) struct AliasResolver<'a> {
    module: u64,
    definitions: &'a [NamedTypeDefinition],
    names: &'a HashMap<TypeName, usize>,
    allow_unknown: bool,
    keep_names: bool,
    active: HashSet<usize>,
    resolved: HashMap<usize, Type>,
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
        }
    }

    pub(super) fn normalize(&mut self, ty: &Type) -> Result<Type, IrError> {
        match self.walk(ty) {
            // Invalid alias cycles may be staged in declarations for later
            // diagnostics. Never partially expand such a cycle or grow it each
            // time another declaration is registered.
            Err(IrError::InvalidType) if self.allow_unknown => {
                let mut bound = ty.clone();
                super::type_binding::bind(
                    &mut bound,
                    self.module,
                    self.definitions.len(),
                    self.names,
                    true,
                )?;
                Ok(bound)
            }
            result => result,
        }
    }

    fn reference(&mut self, slot: usize) -> Result<Type, IrError> {
        let definitions = self.definitions;
        let definition = definitions.get(slot).ok_or(IrError::InvalidHandle)?;
        if definition.body.is_none() || matches!(definition.body, Some(Type::Struct { .. })) {
            return Ok(if self.keep_names {
                Type::Named(definition.name.clone())
            } else {
                Type::Identified(NamedTypeId {
                    module: self.module,
                    slot,
                })
            });
        }
        if let Some(ty) = self.resolved.get(&slot) {
            return Ok(ty.clone());
        }
        if !self.active.insert(slot) {
            return Err(IrError::InvalidType);
        }
        let result = self.walk(definition.body.as_ref().unwrap());
        self.active.remove(&slot);
        let ty = result?;
        self.resolved.insert(slot, ty.clone());
        Ok(ty)
    }

    fn walk(&mut self, ty: &Type) -> Result<Type, IrError> {
        Ok(match ty {
            Type::Named(name) => match self.names.get(name) {
                Some(&slot) => return self.reference(slot),
                None if self.allow_unknown => ty.clone(),
                None => return Err(IrError::InvalidType),
            },
            Type::Identified(id) => {
                if id.module != self.module {
                    return Err(IrError::ForeignHandle);
                }
                return self.reference(id.slot);
            }
            Type::Array { count, element } => Type::Array {
                count: *count,
                element: Box::new(self.walk(element)?),
            },
            Type::Vector {
                count,
                scalable,
                element,
            } => Type::Vector {
                count: *count,
                scalable: *scalable,
                element: Box::new(self.walk(element)?),
            },
            Type::TypedPointer {
                pointee,
                address_space,
            } => Type::TypedPointer {
                pointee: Box::new(self.walk(pointee)?),
                address_space: *address_space,
            },
            Type::Struct { fields, packed } => Type::Struct {
                fields: fields
                    .iter()
                    .map(|ty| self.walk(ty))
                    .collect::<Result<_, _>>()?,
                packed: *packed,
            },
            Type::Function {
                result,
                parameters,
                variadic,
            } => Type::Function {
                result: Box::new(self.walk(result)?),
                parameters: parameters
                    .iter()
                    .map(|ty| self.walk(ty))
                    .collect::<Result<_, _>>()?,
                variadic: *variadic,
            },
            Type::TargetExt {
                name,
                type_parameters,
                int_parameters,
            } => Type::TargetExt {
                name: name.clone(),
                type_parameters: type_parameters
                    .iter()
                    .map(|ty| self.walk(ty))
                    .collect::<Result<_, _>>()?,
                int_parameters: int_parameters.clone(),
            },
            _ => ty.clone(),
        })
    }
}
