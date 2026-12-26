//! Parallel operation and property rows. Most visits only need the operation.
use super::{Operation, OperationId};
use std::{any::Any, fmt};

/// The dialect picks the common payload. A context can still hold a mix of
/// concrete types, with only the exceptional types requiring a box.
pub(crate) enum Properties<O> {
    Inline(O),
    Other(Box<dyn Any>),
}

impl<O: Any> Properties<O> {
    fn new<P: Any>(properties: P) -> Self {
        // Downcast an Option so we can move out of the reference without
        // allocating even a temporary box for the common case.
        let mut source = Some(properties);
        if let Some(slot) = (&mut source as &mut dyn Any).downcast_mut::<Option<O>>() {
            Self::Inline(slot.take().unwrap())
        } else {
            Self::Other(Box::new(source.unwrap()))
        }
    }

    fn get<P: Any>(&self) -> Option<&P> {
        match self {
            Self::Inline(p) => (p as &dyn Any).downcast_ref(),
            Self::Other(p) => p.downcast_ref(),
        }
    }

    fn get_mut<P: Any>(&mut self) -> Option<&mut P> {
        match self {
            Self::Inline(p) => (p as &mut dyn Any).downcast_mut(),
            Self::Other(p) => p.downcast_mut(),
        }
    }
}

pub(super) struct Operations<O> {
    rows: Vec<Option<Operation>>,
    properties: Vec<Option<Properties<O>>>,
}

impl<O> fmt::Debug for Operations<O> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        self.rows.fmt(f)
    }
}

impl<O> Operations<O> {
    pub(super) fn new() -> Self {
        Self {
            rows: Vec::new(),
            properties: Vec::new(),
        }
    }

    pub(super) fn len(&self) -> usize {
        self.rows.len()
    }

    pub(super) fn try_get(&self, id: OperationId) -> Option<&Operation> {
        self.rows[id.index()].as_ref()
    }

    pub(super) fn get_mut(&mut self, id: OperationId) -> &mut Operation {
        self.rows[id.index()].as_mut().expect("deleted operation")
    }

    pub(super) fn erase(&mut self, id: OperationId) {
        let row = self.rows[id.index()].take().expect("deleted operation");
        let properties = self.properties[id.index()]
            .take()
            .expect("deleted operation");
        drop(properties);
        drop(row);
    }
}

impl<O: Any> Operations<O> {
    pub(super) fn push<P: Any>(&mut self, row: Operation, properties: P) -> OperationId {
        let id = OperationId::new(self.len());
        debug_assert_eq!(self.len(), self.properties.len());
        self.properties.push(Some(Properties::new(properties)));
        self.rows.push(Some(row));
        id
    }

    pub(super) fn properties<P: Any>(&self, id: OperationId) -> Option<&P> {
        self.properties[id.index()]
            .as_ref()
            .expect("deleted operation")
            .get()
    }

    pub(super) fn properties_mut<P: Any>(&mut self, id: OperationId) -> Option<&mut P> {
        self.properties[id.index()]
            .as_mut()
            .expect("deleted operation")
            .get_mut()
    }

    pub(super) fn set_properties<P: Any>(&mut self, id: OperationId, properties: P) {
        *self.properties[id.index()]
            .as_mut()
            .expect("deleted operation") = Properties::new(properties);
    }
}
