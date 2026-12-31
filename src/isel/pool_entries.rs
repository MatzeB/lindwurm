//! Function-local constant pools and floating-point materialization (Python's
//! `isel/pool_entries.py`).
use super::legalize::{ScalarLegalizationContext, set_generic};
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::bytes::ByteString;
use crate::ir::OperationId;
use crate::mir::generic::{Fields, GenericProps};
use crate::mir::{GenericOp, LlvmType, MIFunction, OperationProperties, Type};

type Scx<'a, 'b> = &'a mut RewriteContext<'b, ScalarLegalizationContext>;

/// The name of a constant-pool entry of `function` (Python `pool_name_prefix` and the
/// pool entries): `const.FUNCTION.KIND`, with a suffix that steps around the symbols `taken`
/// of the source module. The name keeps the bytes of the function's.
fn pool_entry_name(
    function: &[u8],
    kind: &str,
    taken: impl Fn(&[u8]) -> bool,
) -> crate::bytes::ByteString {
    let base = pool_name_prefix(function);
    let mut name = base.clone();
    name.push_str(kind);
    let mut suffix = 0;
    while taken(&name) {
        suffix += 1;
        name = base.clone();
        name.push_str(&format!("{kind}.{suffix}"));
    }
    name
}

/// The definition of a pool entry of `width` (32 or 64) floating-point `bits`.
fn float_pool_line(spelled: &str, width: u32, bits: u128) -> String {
    let (ty, text) = if width == 32 {
        (LlvmType::Float, "float")
    } else {
        (LlvmType::Double, "double")
    };
    let llvm = ty.to_llvm().expect("a float type");
    let literal = crate::llvm_text::floating::format_floating_bits(llvm.get(), bits)
        .expect("a float literal");
    format!(
        "@{spelled} = private unnamed_addr constant {text} {literal}, align {}",
        width / 8
    )
}

/// The definition of a pool entry of the 64-bit `words`, low first, aligned to its size.
fn vector_pool_line(spelled: &str, words: &[u64]) -> String {
    let lanes: Vec<String> = words.iter().map(|&w| format!("i64 {}", w as i64)).collect();
    format!(
        "@{spelled} = private unnamed_addr constant <{} x i64> <{}>, align {}",
        words.len(),
        lanes.join(", "),
        8 * words.len()
    )
}

/// The start of every constant-pool name of `function` (Python `pool_name_prefix`).
pub(crate) fn pool_name_prefix(function: &[u8]) -> crate::bytes::ByteString {
    let mut prefix = crate::bytes::ByteString::from("const.");
    prefix.push_bytes(function);
    prefix.push('.');
    prefix
}

/// Selection and rewriting buffer new entries while the source function is borrowed.
/// A pass with exclusive access can append to the function's pool directly.
pub(crate) enum PoolEntries<'a> {
    Pending(&'a MIFunction, &'a mut Vec<String>),
    Direct(&'a mut MIFunction),
}

impl PoolEntries<'_> {
    fn intern(
        self,
        data: Option<&crate::llvm_ir::Module>,
        kind: &str,
        line: impl FnOnce(&str) -> String,
    ) -> ByteString {
        let (function, pending) = match &self {
            Self::Pending(f, entries) => (*f, entries.as_slice()),
            Self::Direct(f) => (&**f, &[][..]),
        };
        let name = pool_entry_name(&function.name, kind, |name| {
            data.is_some_and(|d| d.named_global(name).is_some())
        });
        let spelled = crate::mir_print::format_name(&name);
        let prefix = format!("@{spelled} =");
        if pending
            .iter()
            .map(String::as_str)
            .chain(function.constant_pool.iter().flat_map(|p| p.lines()))
            .any(|l| l.trim_start().starts_with(&prefix))
        {
            return name;
        }
        let definition = line(&spelled);
        match self {
            Self::Pending(_, entries) => entries.push(definition),
            Self::Direct(f) => {
                let pool = f.constant_pool.get_or_insert_with(String::new);
                if !pool.is_empty() {
                    pool.push('\n');
                }
                pool.push_str(&definition);
            }
        }
        name
    }

    /// Intern the exact bits of a float or double.
    pub(crate) fn float_pool_entry(
        self,
        data: Option<&crate::llvm_ir::Module>,
        width: u32,
        bits: u128,
    ) -> ByteString {
        assert!(matches!(width, 32 | 64) && bits < (1u128 << width));
        self.intern(
            data,
            &format!("f{width}.{bits:0w$x}", w = (width / 4) as usize),
            |spelled| float_pool_line(spelled, width, bits),
        )
    }

    /// Intern a vector from low to high halves. Its name uses the high half first.
    pub(crate) fn vector_pool_entry(
        self,
        data: Option<&crate::llvm_ir::Module>,
        words: &[u128],
        size: u32,
    ) -> ByteString {
        assert!(matches!(size, 64 | 128 | 256 | 512));
        let words = &words[..size.div_ceil(128) as usize];
        let hex = if size == 64 {
            assert!(words[0] <= u64::MAX as u128);
            format!("{:016x}", words[0])
        } else {
            words.iter().rev().map(|w| format!("{w:032x}")).collect()
        };
        self.intern(data, &format!("v{size}.{hex}"), |spelled| {
            let lanes: Vec<u64> = words
                .iter()
                .flat_map(|half| [*half as u64, (*half >> 64) as u64])
                .take((size / 64) as usize)
                .collect();
            vector_pool_line(spelled, &lanes)
        })
    }
}

/// Load a floating constant if the target cannot select it directly.
fn legalize_float_constant(cx: Scx<'_, '_>, operation: OperationId) -> bool {
    let result = cx.result(operation);
    let ty = cx.value_type(result);
    if !matches!(ty, LlvmType::Float | LlvmType::Double) {
        return false;
    }
    let Some(text) = matchers::float_constant(cx.context, result).map(str::to_string) else {
        return false;
    };
    let llvm = ty.to_llvm().expect("a float type");
    let bits = crate::llvm_text::floating::parse_value_literal(llvm.get(), &text)
        .unwrap_or_else(|| panic!("a float literal: {text}"));
    if cx.extra.policy.float_immediate(&ty, bits) {
        return false;
    }
    let width = if ty == LlvmType::Float { 32 } else { 64 };
    let name = PoolEntries::Pending(cx.function, &mut cx.new_pool_entries).float_pool_entry(
        cx.data.as_ref(),
        width,
        bits,
    );
    pooled_load(cx, operation, &name, width as usize)
}

/// The constant `operation` stands for becomes a load of the pooled global `name`.
fn pooled_load(cx: Scx<'_, '_>, operation: OperationId, name: &[u8], width: usize) -> bool {
    let block = cx.block_of(operation);
    let address = cx.context.add_operation(
        block,
        GenericOp::Global.id(),
        OperationProperties::new(GenericProps::from(crate::mir::generic::LlvmSource {
            payload: crate::mir::DataValue::Symbol(name.into()),
            attributes: Default::default(),
        })),
    );
    crate::isel::rewrite::builder::append_operation(cx.context, address);
    let pointer = cx.context.add_result(
        address,
        Type::Scalar {
            bits: 64,
            source: Some("ptr".into()),
            extension: None,
        },
    );
    let arbitrary = cx.context.add_operation(
        block,
        GenericOp::ArbitraryState.id(),
        OperationProperties::new(GenericProps::Plain(crate::mir::generic::Plain)),
    );
    crate::isel::rewrite::builder::append_operation(cx.context, arbitrary);
    let state = cx.context.add_result(arbitrary, Type::State);
    // Keep the data result identity, including its current type and uses.
    cx.context
        .set_operation_name(operation, GenericOp::Load.id());
    let load = GenericProps::from_attributes(
        GenericOp::Load.info().props,
        Fields::new().align((width / 8) as i64).0,
    )
    .unwrap();
    set_generic(cx, operation, load);
    crate::mir::add_mi_operand(cx.context, operation, Some(pointer), None);
    crate::mir::add_mi_operand(cx.context, operation, Some(state), None);
    // Unused: nothing can modify the pool.
    cx.context.add_result(operation, Type::State);
    true
}

pub(crate) fn rule_pool_float_constants() -> RewriteRule<ScalarLegalizationContext> {
    RewriteRule::new("R_POOL_FLOAT_CONSTANTS", legalize_float_constant)
        .on_operations(&[GenericOp::Fconst])
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::asm_emit::data::emit_constant_pool;
    use crate::x86::{emit::assembly_format, policy::ObjectFormat};

    #[test]
    fn vector_entries_are_interned_aligned_and_emitted_low_word_first() {
        for (size, bits, expected) in [
            (64, 0x0102030405060708u128, "\t.quad\t72623859790382856"),
            (128, (5u128 << 64) | 7, "\t.quad\t7\n\t.quad\t5"),
        ] {
            let mut cx = crate::mir::new_context();
            let mut f = MIFunction::new(&mut cx, "f");
            let name = PoolEntries::Direct(&mut f).vector_pool_entry(None, &[bits], size);
            assert_eq!(
                name,
                format!("const.f.v{size}.{bits:0w$x}", w = (size / 4) as usize)
            );
            let mut pending = Vec::new();
            assert_eq!(
                name,
                PoolEntries::Pending(&f, &mut pending).vector_pool_entry(None, &[bits], size)
            );
            assert!(pending.is_empty());
            assert_ne!(
                name,
                PoolEntries::Direct(&mut f).float_pool_entry(None, 64, 1)
            );
            let pool = f.constant_pool.as_deref().unwrap();
            assert_eq!(pool.lines().count(), 2);
            let mut data = ByteString::default();
            emit_constant_pool(
                &mut data,
                pool,
                &mut Default::default(),
                assembly_format(ObjectFormat::Elf).unwrap(),
                &Default::default(),
                None,
                None,
            )
            .unwrap();
            let text = std::str::from_utf8(&data).unwrap();
            assert!(
                text.contains(&format!(".p2align\t{}", (size / 8).ilog2())),
                "{text}"
            );
            assert!(
                text.contains(&format!(
                    ".L{}:\n{expected}",
                    std::str::from_utf8(&name).unwrap()
                )),
                "{text}"
            );
        }
    }
}
