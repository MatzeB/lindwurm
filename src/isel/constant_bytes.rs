//! Read the bytes of a constant global's initializer at a constant offset (Python's
//! `llvm_ir/constant_bytes.py`).
//!
//! [`constant_global_bytes`] answers what a load from a constant global sees, so that code
//! generation can use immediates instead of reading memory. It returns `None` whenever the
//! answer is not a plain number: the global may be replaced at link time or initialized behind
//! the program's back, or the bytes hold an address, which only the linker knows. Undefined and
//! padding bytes read as zero, as the emitted data has them.
use crate::llvm_ir::{
    Constant, DataLayout, GlobalId, LayoutError, Linkage, Module, OperandId, Type, TypeTable,
    ValueKind,
};
use num_bigint::{BigInt, Sign};

/// Whether loads from the global always see its initializer. A weak or linkonce definition may
/// lose to another module's, and `common` and `extern_weak` have none of their own.
pub fn has_definitive_constant_initializer(data: &Module, global: GlobalId) -> bool {
    let Ok(global) = data.global(global) else {
        return false;
    };
    let properties = global.properties();
    global.constant
        && global.initializer.is_some()
        && matches!(
            properties.linkage,
            Linkage::Private
                | Linkage::Internal
                | Linkage::External
                | Linkage::WeakOdr
                | Linkage::LinkOnceOdr
                | Linkage::AvailableExternally
        )
        && !properties.externally_initialized
        && properties.thread_local.is_none()
}

/// The `size` bytes at `offset` in the global's initializer, or none.
pub fn constant_global_bytes(
    data: &Module,
    layout: &DataLayout,
    global: GlobalId,
    offset: i128,
    size: u64,
) -> Option<Vec<u8>> {
    if !layout.little_endian() || !has_definitive_constant_initializer(data, global) {
        return None;
    }
    let global = data.global(global).ok()?;
    let initializer = global.initializer?;
    let start = u64::try_from(offset).ok()?;
    let end = start.checked_add(size)?;
    let value_type = data.ty(global.value_type);
    if end > layout.alloc_size(data.types(), value_type).ok()? {
        return None;
    }
    let mut reader = Reader {
        data,
        layout,
        start,
        end,
        bytes: vec![0; size as usize],
    };
    reader
        .constant(initializer, data.types(), value_type, 0)
        .ok()?
        .then_some(reader.bytes)
}

/// Fills the window `[start, end)` of an object; subtrees outside of it are not looked at.
struct Reader<'a> {
    data: &'a Module,
    layout: &'a DataLayout,
    start: u64,
    end: u64,
    bytes: Vec<u8>,
}

/// `value` as `size` little-endian bytes of two's complement.
fn integer_bytes(value: &BigInt, size: usize) -> Vec<u8> {
    let mut bytes = value.to_signed_bytes_le();
    let fill = if value.sign() == Sign::Minus { 0xff } else { 0 };
    bytes.resize(size, fill);
    bytes
}

impl<'a> Reader<'a> {
    fn integer(&mut self, value: &BigInt, at: u64, size: u64) {
        let encoded = integer_bytes(value, size as usize);
        for index in at.max(self.start)..(at + size).min(self.end) {
            self.bytes[(index - self.start) as usize] = encoded[(index - at) as usize];
        }
    }

    /// Whether the constant, of type `ty` at offset `at`, is a plain number in its window.
    /// `ty` is of `types`, the module's or the layout's for the body of a named type.
    fn constant(
        &mut self,
        operand: OperandId,
        types: &'a TypeTable,
        ty: &'a Type,
        at: u64,
    ) -> Result<bool, LayoutError> {
        let layout = self.layout;
        let size = layout.alloc_size(types, ty)?;
        if at >= self.end || at + size <= self.start {
            return Ok(true);
        }
        let Some(value) = self.data.operand(operand).ok().and_then(|o| o.value) else {
            return Ok(false);
        };
        let Ok(value) = self.data.value(value) else {
            return Ok(false);
        };
        if matches!(value.kind, ValueKind::Global(_) | ValueKind::Function(_)) {
            return Ok(false);
        }
        let (types, ty) = layout.resolve_named(types, ty)?;
        match value.constant.as_ref() {
            Some(
                Constant::Undef | Constant::Poison | Constant::ZeroInitializer | Constant::Null,
            ) => Ok(true),
            Some(Constant::Integer(integer)) => {
                self.integer(integer.as_bigint(), at, layout.store_size(types, ty)?);
                Ok(true)
            }
            Some(Constant::Bool(flag)) => {
                self.integer(
                    &BigInt::from(u8::from(*flag)),
                    at,
                    layout.store_size(types, ty)?,
                );
                Ok(true)
            }
            Some(Constant::Floating(bits)) => {
                self.integer(&BigInt::from(*bits), at, layout.store_size(types, ty)?);
                Ok(true)
            }
            Some(Constant::ByteString(data)) => {
                let range = at.max(self.start)..(at + data.len() as u64).min(self.end);
                for index in range {
                    self.bytes[(index - self.start) as usize] = data[(index - at) as usize];
                }
                Ok(true)
            }
            Some(Constant::Aggregate(elements)) => {
                let elements = elements.clone();
                match ty {
                    Type::Array { element, .. } => {
                        let element = &types[*element];
                        let stride = layout.alloc_size(types, element)?;
                        for (index, &item) in elements.iter().enumerate() {
                            if !self.constant(item, types, element, at + index as u64 * stride)? {
                                return Ok(false);
                            }
                        }
                        Ok(true)
                    }
                    Type::Struct { fields, .. } => {
                        let offsets = layout.struct_layout(types, ty)?.field_offsets;
                        for ((&item, field), offset) in elements.iter().zip(fields).zip(offsets) {
                            if !self.constant(item, types, &types[*field], at + offset)? {
                                return Ok(false);
                            }
                        }
                        Ok(true)
                    }
                    Type::Vector { element, .. } => {
                        let element = &types[*element];
                        let stride = layout.store_size(types, element)?;
                        if layout.size_in_bits(types, element)? != 8 * stride {
                            return Ok(false);
                        }
                        for (index, &item) in elements.iter().enumerate() {
                            if !self.constant(item, types, element, at + index as u64 * stride)? {
                                return Ok(false);
                            }
                        }
                        Ok(true)
                    }
                    _ => Ok(false),
                }
            }
            // Addresses and constant expressions are left to the linker.
            _ => Ok(false),
        }
    }
}
