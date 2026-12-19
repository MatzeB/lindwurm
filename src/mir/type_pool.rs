//! Types of MIR values, shared across the functions of a module.
use super::Type;
use crate::hash::HashSet;
use crate::ir::{self, ValueType};
use std::cell::RefCell;
use std::hash::{Hash, Hasher};
use std::rc::Rc;

#[derive(Debug, Default)]
pub(crate) struct TypePool(RefCell<HashSet<Rc<ValueType<Type>>>>);

// Fixed slots for exact, unannotated types. Rc handles are local to the
// compiler thread. Fill each slot once on demand across all its modules.
thread_local! {
    static COMMON: [std::cell::OnceCell<Rc<ValueType<Type>>>; 34] =
        const { [const { std::cell::OnceCell::new() }; 34] };
}

fn common_slot(ty: &Type) -> Option<usize> {
    use crate::x86::registers::{CLS_GR8, CLS_GR16, CLS_GR32, CLS_GR64};
    Some(match ty {
        Type::State => 0,
        Type::AntiDependency => 1,
        Type::StackAddress => 2,
        Type::Llvm(text) => match text.as_str() {
            "ptr" => 3,
            "i32" => 4,
            "i64" => 5,
            "i1" => 6,
            "i8" => 7,
            "i16" => 8,
            "i128" => 9,
            "half" => 10,
            "bfloat" => 11,
            "float" => 12,
            "double" => 13,
            "x86_fp80" => 14,
            "fp128" => 15,
            "<8 x i32>" => 16,
            "<16 x i32>" => 17,
            "<16 x ptr>" => 18,
            "<4 x i32>" => 19,
            "<8 x ptr>" => 20,
            "<4 x double>" => 21,
            "<4 x i64>" => 22,
            "<8 x i64>" => 23,
            _ => return None,
        },
        Type::Scalar {
            bits,
            source: None,
            extension: None,
        } => match bits {
            1 => 24,
            8 => 25,
            16 => 26,
            32 => 27,
            64 => 28,
            128 => 29,
            _ => return None,
        },
        Type::Class(c) if *c == super::ClassConstraint::new(c.class) => match c.class {
            CLS_GR8 => 30,
            CLS_GR16 => 31,
            CLS_GR32 => 32,
            CLS_GR64 => 33,
            _ => return None,
        },
        _ => return None,
    })
}

impl ir::TypePool<Type> for TypePool {
    fn intern(&self, ty: Type) -> Rc<ValueType<Type>> {
        let Some(slot) = common_slot(&ty) else {
            return self.hashed(ty);
        };
        #[cfg(debug_assertions)]
        let expected = self.hashed(ty.clone());
        let result = COMMON.with(|table| {
            table[slot]
                .get_or_init(|| Rc::new(ValueType { ty }))
                .clone()
        });
        #[cfg(debug_assertions)]
        assert_eq!(result, expected);
        result
    }
}

impl TypePool {
    fn hashed(&self, ty: Type) -> Rc<ValueType<Type>> {
        let key = ValueType { ty };
        let mut types = self.0.borrow_mut();
        if let Some(known) = types.get(&key) {
            return known.clone();
        }
        let new = Rc::new(key);
        types.insert(new.clone());
        new
    }
}

// MIR equality ignores extension promises. Interning must preserve them,
// including on both the constraint and the type inside a fixed register.
impl PartialEq for ValueType<Type> {
    fn eq(&self, other: &Self) -> bool {
        fn identical(a: &Type, b: &Type) -> bool {
            match (a, b) {
                (Type::Scalar { extension: x, .. }, Type::Scalar { extension: y, .. }) => {
                    x == y && a == b
                }
                (Type::Fixed(a, x), Type::Fixed(b, y)) => {
                    x.extension == y.extension && x == y && identical(a, b)
                }
                _ => a == b,
            }
        }
        identical(&self.ty, &other.ty)
    }
}
impl Eq for ValueType<Type> {}
impl Hash for ValueType<Type> {
    fn hash<H: Hasher>(&self, state: &mut H) {
        self.ty.hash(state);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mir::{Constraint, Extension, ExtensionKind, MIRTarget, Module};

    #[test]
    fn common_slots_are_shared_across_modules() {
        use crate::ir::TypePool as _;
        let a = TypePool::default();
        let b = TypePool::default();
        for ty in [
            Type::State,
            Type::int(32),
            Type::Llvm("i32".into()),
            Type::Llvm("<16 x i32>".into()),
        ] {
            assert!(Rc::ptr_eq(&a.intern(ty.clone()), &b.intern(ty)));
        }
        assert!(common_slot(&Type::Llvm("i032".into())).is_none());
        assert!(
            common_slot(&Type::Scalar {
                bits: 32,
                source: Some("i8".into()),
                extension: None
            })
            .is_none()
        );
    }

    #[test]
    fn value_types_share_storage_but_preserve_promises_and_spelling() {
        let module = Module::new(MIRTarget {
            triple: String::new(),
            data_layout: String::new(),
        });
        let mut a = module.new_context();
        let mut b = module.new_context();
        let ra = a.create_region(None);
        let rb = b.create_region(None);
        let ba = a.add_block(ra, "a", Default::default());
        let bb = b.add_block(rb, "b", Default::default());
        let x = a.add_argument(ba, Type::Llvm("i64".into()));
        let y = b.add_argument(bb, Type::Llvm("i64".into()));
        assert!(std::ptr::eq(&a.value(x).ty, &b.value(y).ty));
        a.set_value_type(x, Type::Llvm("i064".into()));
        assert_eq!(a.value(x).ty.to_string(), "llvm<i064>");
        assert_eq!(b.value(y).ty.to_string(), "llvm<i64>");

        let ext = Some(Extension {
            kind: ExtensionKind::Zero,
            source_bits: 8,
            extent_bits: 32,
        });
        let fixed = |inner, outer| {
            Type::Fixed(
                Box::new(Type::Scalar {
                    bits: 32,
                    source: None,
                    extension: inner,
                }),
                Constraint {
                    register: "eax".into(),
                    extension: outer,
                },
            )
        };
        a.set_value_type(x, fixed(None, None));
        for ty in [fixed(ext, None), fixed(None, ext)] {
            b.set_value_type(y, ty);
            assert_eq!(a.value(x).ty, b.value(y).ty);
            assert!(!std::ptr::eq(&a.value(x).ty, &b.value(y).ty));
        }
    }
}
