//! Share only the ordered attribute lists. The callee, bundles, probes and
//! other properties still belong to the individual call.
use super::{Attributes, BuiltinCall, Call, CallAttributes, GenericProps, InlineAsmCall, Record};
use crate::hash::HashSet;
use std::ops::{Deref, DerefMut};
use std::sync::{Arc, LazyLock};

#[derive(Clone, Debug, Default)]
pub struct SharedCallAttributes(pub(super) Option<Arc<CallAttributes>>);

static EMPTY: LazyLock<CallAttributes> = LazyLock::new(CallAttributes::default);

impl SharedCallAttributes {
    pub(super) fn read(a: &mut Attributes) -> Result<Self, String> {
        let attrs = CallAttributes::from_attributes(a)?;
        Ok(Self((attrs != *EMPTY).then(|| Arc::new(attrs))))
    }
    fn get(&self) -> &CallAttributes {
        self.0.as_deref().unwrap_or(&EMPTY)
    }
}
impl PartialEq for SharedCallAttributes {
    fn eq(&self, other: &Self) -> bool {
        self.get() == other.get()
    }
}

macro_rules! call {
    ($name:ident) => {
        impl Deref for $name {
            type Target = CallAttributes;
            fn deref(&self) -> &Self::Target {
                self.call_attributes.get()
            }
        }
        impl DerefMut for $name {
            fn deref_mut(&mut self) -> &mut Self::Target {
                Arc::make_mut(self.call_attributes.0.get_or_insert_default())
            }
        }
    };
}
call!(Call);
call!(BuiltinCall);
call!(InlineAsmCall);

impl Eq for CallAttributes {}
impl std::hash::Hash for CallAttributes {
    fn hash<H: std::hash::Hasher>(&self, state: &mut H) {
        let Self {
            attributes,
            argument_attributes,
            return_attributes,
            callee_return_attributes,
            callee_argument_attributes,
        } = self;
        (
            attributes,
            argument_attributes,
            return_attributes,
            callee_return_attributes,
            callee_argument_attributes,
        )
            .hash(state)
    }
}

#[derive(Debug, Default)]
pub struct CallAttributePool(HashSet<Arc<CallAttributes>>);

impl CallAttributePool {
    pub(crate) fn intern_record(&mut self, record: &mut GenericProps) {
        let attrs = match record {
            GenericProps::Call(c) => &mut c.call_attributes,
            GenericProps::BuiltinCall(c) => &mut c.call_attributes,
            GenericProps::InlineAsmCall(c) => &mut c.call_attributes,
            _ => return,
        };
        if let Some(a) = &mut attrs.0 {
            if let Some(existing) = self.0.get(a) {
                *a = existing.clone();
            } else {
                self.0.insert(a.clone());
            }
        }
    }
}

#[cfg(target_pointer_width = "64")]
const _: () = {
    assert!(size_of::<CallAttributes>() == 120);
    assert!(size_of::<SharedCallAttributes>() == 8);
    assert!(size_of::<Call>() == 144);
    assert!(size_of::<BuiltinCall>() == 168);
    assert!(size_of::<InlineAsmCall>() == 192);
};

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mir::{DataValue, Type};
    #[test]
    fn ordered_lists_are_shared_until_edited() {
        let mut pool = CallAttributePool::default();
        let mut make = |values: &[i32]| {
            let mut call = Call::new(Type::Llvm("i32 ()".into()));
            call.argument_attributes =
                vec![vec![], values.iter().map(DataValue::integer).collect()];
            let mut record = call.into();
            pool.intern_record(&mut record);
            let GenericProps::Call(call) = record else {
                unreachable!()
            };
            call
        };
        let mut first = make(&[1, 2, 1]);
        let second = make(&[1, 2, 1]);
        assert!(std::ptr::eq(
            first.call_attributes.get(),
            second.call_attributes.get()
        ));
        assert_ne!(first, make(&[1, 1, 2]));
        assert_ne!(first, make(&[1, 2]));
        first.argument_attributes[1].clear();
        assert_eq!(second.argument_attributes[1].len(), 3);
        assert_eq!(pool.0.len(), 3);
    }
}
