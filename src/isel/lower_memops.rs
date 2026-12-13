//! Recognize ordinary memory intrinsics and expand bounded constant sizes (Python's
//! `isel/lower_memops.py`).
//!
//! The policy supplies scalar/vector access types and required alignments. Memcpy uses parallel
//! load-to-store chains, joined at the end; memset uses parallel stores. Memmove joins all reads
//! before a serial store chain because the ranges may overlap. Disabling parallel loads also
//! serializes reads and memcpy/memset chunks.
use super::constant_bytes::constant_global_bytes;
use super::rewrite::builder::Const;
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_build::{ResultType, build_values};
use crate::mir::Type;
use crate::mir::generic::TailCallKind;
use crate::mir::state::{input_state, join_states};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use std::rc::Rc;

/// A legal, profitable type at or above `minimum_alignment`: an integer scalar or fixed integer
/// vector without padding, with widths in powers of two bytes.
#[derive(Clone, Debug, PartialEq)]
pub struct MemOpAccess {
    pub ty: LlvmType,
    pub minimum_alignment: u64,
}

impl MemOpAccess {
    pub fn size(&self) -> u64 {
        match &self.ty {
            LlvmType::Integer(bits) => u64::from(*bits) / 8,
            LlvmType::Vector { count, element, .. } => match **element {
                LlvmType::Integer(bits) => count * u64::from(bits) / 8,
                _ => unreachable!("an integer vector"),
            },
            _ => unreachable!("an integer or integer vector"),
        }
    }
    fn is_vector(&self) -> bool {
        matches!(self.ty, LlvmType::Vector { .. })
    }
}

pub fn scalar_accesses() -> Vec<MemOpAccess> {
    [64, 32, 16, 8]
        .into_iter()
        .map(|bits| MemOpAccess {
            ty: LlvmType::Integer(bits),
            minimum_alignment: 1,
        })
        .collect()
}

/// Byte/store budgets and descending access types; zero bytes disables. With `allow_overlap`
/// the target promises that accesses at the supplied minimum alignments are fast enough to
/// repeat bytes in the final chunk.
#[derive(Clone, Debug)]
pub struct MemoryLoweringPolicy {
    pub max_bytes: u64,
    pub accesses: Vec<MemOpAccess>,
    pub max_copy_stores: usize,
    pub max_set_stores: usize,
    pub allow_overlap: bool,
    /// Splits a copy's reads at the edges of the stores before it in its block
    /// (`split_at_stores()`); None reads in the planned chunks.
    pub disambiguation: Option<crate::isel::memory_disambiguate::DisambiguationPolicy>,
}

fn gcd(a: u64, b: u64) -> u64 {
    if b == 0 { a } else { gcd(b, a % b) }
}

fn aligned(access: &MemOpAccess, at: u64, source: u64, destination: u64) -> bool {
    gcd(source, at).min(gcd(destination, at)) >= access.minimum_alignment
}

/// Plan every access before mutation, including any overlapping last chunk: one that replaces
/// several smaller accesses, or a vector whose rest no integer access covers, as LLVM's
/// findOptimalMemOpLowering does (a memset then needs no second splat). A pure planner shared with
/// late ABI copies (Python `plan_memory_accesses`): it enforces the alignments and store limit,
/// with all accesses inside the byte range. `allow_overlap` permits repeated bytes in the final
/// chunk, not aliasing between source and destination.
pub fn plan_memory_accesses(
    size: u64,
    source_alignment: u64,
    destination_alignment: u64,
    policy: &MemoryLoweringPolicy,
    limit: u64,
) -> Option<Vec<(u64, MemOpAccess)>> {
    let mut chunks: Vec<(u64, MemOpAccess)> = Vec::new();
    let mut offset = 0;
    let mut first = 0;
    let widest_integer = policy
        .accesses
        .iter()
        .filter(|a| !a.is_vector())
        .map(MemOpAccess::size)
        .max()
        .unwrap_or(1);
    while offset < size {
        let remaining = size - offset;
        let mut planned = false;
        // The loop breaks right after moving `first`.
        #[allow(clippy::mut_range_bound)]
        for index in first..policy.accesses.len() {
            let access = &policy.accesses[index];
            let width = access.size();
            if width <= remaining
                && aligned(access, offset, source_alignment, destination_alignment)
            {
                chunks.push((offset, access.clone()));
                offset += width;
                first = index;
                planned = true;
                break;
            }
            if policy.allow_overlap
                && !chunks.is_empty()
                && width > remaining
                && index + 1 < policy.accesses.len()
                && (policy.accesses[index + 1].size() < remaining
                    || (access.is_vector() && remaining > widest_integer))
                && aligned(
                    access,
                    size - width,
                    source_alignment,
                    destination_alignment,
                )
            {
                chunks.push((size - width, access.clone()));
                offset = size;
                planned = true;
                break;
            }
        }
        assert!(planned, "Policy must provide an unaligned byte access");
        if chunks.len() as u64 > limit {
            return None;
        }
    }
    Some(chunks)
}

/// Match nonvolatile address-space-zero calls with lengths <= `size_bits`: the routine
/// (`memcpy`, `memmove`, `memset`) the intrinsic is, or none. `inline` asks for the `.inline`
/// variants (memcpy and memset), which must not call the library. Unsupported overloads, bundles
/// and calling conventions need their own lowering; malformed types on a recognized overload are
/// errors.
pub fn memory_intrinsic(
    cx: &RewriteContext<'_, impl Sized>,
    call: OperationId,
    size_bits: u64,
    inline: bool,
) -> Result<Option<&'static str>, String> {
    memory_intrinsic_of(cx.context, call, size_bits, inline, false)
}

/// An ordinary or inline volatile copy the target can lower directly.
pub fn is_volatile_memcpy(
    context: &crate::mir::Context,
    call: OperationId,
    size_bits: u64,
) -> Result<bool, String> {
    let name = matchers::callee_name(context, call).unwrap_or_default();
    if !name.starts_with("llvm.memcpy.") {
        return Ok(false);
    }
    let inline = name.starts_with("llvm.memcpy.inline.");
    Ok(memory_intrinsic_of(context, call, size_bits, inline, true)? == Some("memcpy"))
}

fn memory_intrinsic_of(
    context: &crate::mir::Context,
    call: OperationId,
    size_bits: u64,
    inline: bool,
    is_volatile: bool,
) -> Result<Option<&'static str>, String> {
    if context.opcode(call) != GenericOp::BuiltinCall.id() {
        return Ok(None);
    }
    let arguments = matchers::call_arguments(context, call);
    let types: Vec<LlvmType> = arguments
        .iter()
        .map(|&a| matchers::value_type(context, a))
        .collect();
    let volatile = arguments
        .last()
        .and_then(|&a| matchers::int_constant(context, a));
    let view = matchers::call_view(context, call).ok_or("a call")?;
    let crate::mir::Type::Llvm(text) = view.function_type else {
        return Err("a function type".into());
    };
    let function_type = LlvmType::from_mir_text(text);
    let name = matchers::callee_name(context, call).ok_or("an intrinsic name")?;
    let parts: Vec<&str> = name.split('.').collect();
    if parts.len() < 3 || parts[0] != "llvm" {
        return Ok(None);
    }
    let routines: &[&'static str] = if inline {
        &["memcpy", "memset"]
    } else {
        &["memcpy", "memmove", "memset"]
    };
    let Some(&routine) = routines.iter().find(|&&r| r == parts[1]) else {
        return Ok(None);
    };
    let pointers = if routine == "memset" { "p0" } else { "p0.p0" };
    let variant = if inline {
        format!("{routine}.inline")
    } else {
        routine.to_string()
    };
    let prefix = format!("llvm.{variant}.{pointers}.i");
    let Some(digits) = name.strip_prefix(&prefix) else {
        return Ok(None);
    };
    let Ok(length_bits) = digits.parse::<u32>() else {
        return Ok(None);
    };
    let pointer = LlvmType::Pointer { address_space: 0 };
    let expected = [
        pointer.clone(),
        if routine == "memset" {
            LlvmType::Integer(8)
        } else {
            pointer
        },
        LlvmType::Integer(length_bits),
        LlvmType::Integer(1),
    ];
    let LlvmType::Function {
        result, variadic, ..
    } = &function_type
    else {
        return Err("a function type".into());
    };
    if **result != LlvmType::Void || types != expected || *variadic || volatile.is_none() {
        return Err(format!("Invalid memory intrinsic {name}"));
    }
    if (*volatile.unwrap() != BigInt::from(0)) != is_volatile
        || u64::from(length_bits) > size_bits
        || !view.bundles.is_empty()
        || view.calling_convention != 0
        || view.tail_kind == TailCallKind::Musttail
    {
        return Ok(None);
    }
    Ok(Some(routine))
}

struct Fills {
    anchor: OperationId,
    index_type: LlvmType,
    fills: Vec<(LlvmType, ValueId)>,
}

struct Emitter<'a, 'b, X> {
    cx: &'a mut RewriteContext<'b, X>,
    fills: Fills,
}

impl<X> Emitter<'_, '_, X> {
    fn constant(&mut self, constant: Const) -> ValueId {
        crate::isel::generic_build::build_constant(self.cx.context, self.cx.function, &constant)
    }

    fn address(&mut self, base: ValueId, offset: u64) -> ValueId {
        if offset == 0 {
            return base;
        }
        let index = self.constant(Const::Int(
            self.fills.index_type.clone(),
            BigInt::from(offset),
        ));
        let ty = self.cx.value_type(base);
        {
            let at = self.cx.block_of(self.fills.anchor);
            self.cx.build_value(
                at,
                GenericOp::PtrAdd,
                &ty,
                &[base, index],
                crate::mir::generic::Plain,
            )
        }
    }

    fn fill(&mut self, source: ValueId, ty: &LlvmType) -> ValueId {
        if let Some((_, value)) = self.fills.fills.iter().find(|(t, _)| t == ty) {
            return *value;
        }
        let value = match ty {
            LlvmType::Vector { count, element, .. } => {
                let LlvmType::Integer(_) = **element else {
                    unreachable!("an integer vector")
                };
                let scalar = self.fill(source, element);
                if let Some(constant) = matchers::int_constant(self.cx.context, scalar).cloned() {
                    let lane = format!("{element} {constant}");
                    let lanes = vec![lane; *count as usize].join(", ");
                    self.constant(Const::Text(ty.clone(), format!("<{lanes}>")))
                } else {
                    let undefined = self.constant(Const::Undef(ty.clone()));
                    let i32_type = LlvmType::Integer(32);
                    let zero = self.constant(Const::Int(i32_type.clone(), BigInt::from(0)));
                    let inserted = {
                        let at = self.cx.block_of(self.fills.anchor);
                        self.cx.build_value(
                            at,
                            GenericOp::InsertElement,
                            ty,
                            &[undefined, scalar, zero],
                            crate::mir::generic::Plain,
                        )
                    };
                    let mask_type = LlvmType::Vector {
                        count: *count,
                        scalable: false,
                        element: Box::new(i32_type),
                    };
                    let mask = self.constant(Const::Text(mask_type, "zeroinitializer".into()));
                    {
                        let at = self.cx.block_of(self.fills.anchor);
                        self.cx.build_value(
                            at,
                            GenericOp::ShuffleVector,
                            ty,
                            &[inserted, undefined, mask],
                            crate::mir::generic::Plain,
                        )
                    }
                }
            }
            LlvmType::Integer(bits) => {
                if let Some(constant) = matchers::int_constant(self.cx.context, source).cloned() {
                    let modulus = BigInt::from(1) << bits;
                    let mut value = (constant & BigInt::from(255)) * (&modulus - 1) / 255;
                    if value >= &modulus >> 1 {
                        value -= modulus;
                    }
                    self.constant(Const::Int(ty.clone(), value))
                } else if let Some((_, larger)) = self
                    .fills
                    .fills
                    .iter()
                    .find(|(t, _)| matches!(t, LlvmType::Integer(b) if b > bits))
                    .cloned()
                {
                    {
                        let at = self.cx.block_of(self.fills.anchor);
                        self.cx.build_value(
                            at,
                            GenericOp::Trunc,
                            ty,
                            &[larger],
                            crate::mir::generic::Cast::new(),
                        )
                    }
                } else {
                    let byte = {
                        let at = self.cx.block_of(self.fills.anchor);
                        self.cx.build_value(
                            at,
                            GenericOp::Zext,
                            ty,
                            &[source],
                            crate::mir::generic::Cast::new(),
                        )
                    };
                    let multiplier = ((BigInt::from(1) << bits) - 1) / 255;
                    let multiplier = self.constant(Const::Int(ty.clone(), multiplier));
                    {
                        let at = self.cx.block_of(self.fills.anchor);
                        self.cx.build_value(
                            at,
                            GenericOp::Mul,
                            ty,
                            &[byte, multiplier],
                            crate::mir::generic::BinOp::new(),
                        )
                    }
                }
            }
            _ => unreachable!("an integer or integer vector"),
        };
        self.fills.fills.push((ty.clone(), value));
        value
    }
}

/// Chunks whose bytes come from a constant initializer, by index. Integer chunks become
/// immediates. A vector chunk would have to be loaded from a constant pool instead, which is no
/// better than reading the source, so only zeros replace a vector load, as in LLVM's
/// getMemcpyLoadsAndStores.
fn source_constants<X>(
    cx: &RewriteContext<'_, X>,
    source: ValueId,
    chunks: &[(u64, MemOpAccess)],
) -> Vec<Option<Const>> {
    let none = || vec![None; chunks.len()];
    let Some((global, base)) =
        matchers::constant_source(cx.context, cx.data.as_ref(), &cx.layout, source, 0)
    else {
        return none();
    };
    let Some(data) = cx.data.as_ref() else {
        return none();
    };
    let mut constants = Vec::new();
    for (offset, access) in chunks {
        let Some(bytes) = constant_global_bytes(
            data,
            &cx.layout,
            global,
            base + i128::from(*offset),
            access.size(),
        ) else {
            return none();
        };
        constants.push(match &access.ty {
            LlvmType::Integer(_) => Some(Const::Int(
                access.ty.clone(),
                BigInt::from_signed_bytes_le(&bytes),
            )),
            ty if bytes.iter().all(|&b| b == 0) => {
                Some(Const::Text(ty.clone(), "zeroinitializer".into()))
            }
            _ => None,
        });
    }
    constants
}

fn expand<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    routine: &str,
    chunks: &[(u64, MemOpAccess)],
    parallel_loads: bool,
) {
    let arguments = cx.call_arguments(call);
    let (destination, source) = (arguments[0], arguments[1]);
    let index_type = LlvmType::Integer(cx.layout.index_size_bits(0).unwrap_or(64) as u32);
    let constants = if routine == "memset" {
        vec![None; chunks.len()]
    } else {
        source_constants(cx, source, chunks)
    };
    assert_eq!(cx.context.operation(call).results().len(), 1);
    let incoming = input_state(cx.context, call);
    let mut state = incoming;
    let source_alignment = matchers::argument_alignment(cx.context, call, 1) as u64;
    let destination_alignment = matchers::argument_alignment(cx.context, call, 0) as u64;
    let block = cx.block_of(call);
    let mut emitter = Emitter {
        cx,
        fills: Fills {
            anchor: call,
            index_type,
            fills: vec![(LlvmType::Integer(8), source)],
        },
    };
    let mut values: Vec<ValueId> = Vec::new();
    let mut reads: Vec<ValueId> = Vec::new();
    if routine == "memmove" {
        // Unknown overlap requires a snapshot of the complete source range.
        for (index, (offset, access)) in chunks.iter().enumerate() {
            if let Some(constant) = constants[index].clone() {
                values.push(emitter.constant(constant));
                continue;
            }
            let address = emitter.address(source, *offset);
            let at = emitter.cx.block_of(emitter.fills.anchor);
            let [value, after] = build_values(
                emitter.cx.context,
                at,
                GenericOp::Load,
                [(&access.ty).result_type(), Type::State],
                &[address, if parallel_loads { incoming } else { state }],
                crate::mir::generic::Load {
                    align: gcd(source_alignment, *offset) as i64,
                    ..crate::mir::generic::Load::new()
                },
            )[..] else {
                unreachable!("a load's value and state")
            };
            values.push(value);
            state = after;
            reads.push(state);
        }
        if parallel_loads {
            state = join_states(emitter.cx.context, block, &reads, Some(incoming));
        }
    }
    let mut writes: Vec<ValueId> = Vec::new();
    let parallel_stores = parallel_loads && routine != "memmove";
    for (index, (offset, access)) in chunks.iter().enumerate() {
        if parallel_stores {
            state = incoming;
        }
        let value = if routine == "memcpy" && constants[index].is_some() {
            emitter.constant(constants[index].clone().unwrap())
        } else if routine == "memcpy" {
            let address = emitter.address(source, *offset);
            let at = emitter.cx.block_of(emitter.fills.anchor);
            let [value, after] = build_values(
                emitter.cx.context,
                at,
                GenericOp::Load,
                [(&access.ty).result_type(), Type::State],
                &[address, state],
                crate::mir::generic::Load {
                    align: gcd(source_alignment, *offset) as i64,
                    ..crate::mir::generic::Load::new()
                },
            )[..] else {
                unreachable!("a load's value and state")
            };
            state = after;
            value
        } else if routine == "memset" {
            emitter.fill(source, &access.ty)
        } else {
            values[index]
        };
        let address = emitter.address(destination, *offset);
        let at = emitter.cx.block_of(emitter.fills.anchor);
        state = build_values(
            emitter.cx.context,
            at,
            GenericOp::Store,
            [Type::State],
            &[value, address, state],
            crate::mir::generic::Store {
                align: gcd(destination_alignment, *offset) as i64,
                ..crate::mir::generic::Store::new()
            },
        )[0];
        writes.push(state);
    }
    if parallel_stores {
        state = join_states(emitter.cx.context, block, &writes, Some(incoming));
    }
    let result = emitter.cx.context.operation(call).results()[0];
    emitter.cx.context.replace_uses_with(result, Some(state));
    emitter.cx.context.invalidate_operation(call);
}

/// Re-plan each chunk that a store before the copy writes only part of in pieces that end at the
/// store's edges, so that every read is one the store can forward to, or none writes (Python
/// `split_at_stores`).
///
/// A read of bytes that several earlier stores wrote, or one store only in part, waits until
/// those stores retire instead of taking their data from the store buffer, on every x86 core
/// since the Pentium Pro, as LLVM's X86AvoidStoreForwardingBlocks says. Reads one store covers
/// completely stay as they are. The pieces of a split chunk come from the policy's accesses,
/// planned as for a copy of their own; the store budget does not bound them.
pub fn split_at_stores(
    chunks: Vec<(u64, MemOpAccess)>,
    stored: &[(u64, u64)],
    source_alignment: u64,
    destination_alignment: u64,
    policy: &MemoryLoweringPolicy,
) -> Vec<(u64, MemOpAccess)> {
    let mut edges: Vec<u64> = stored.iter().flat_map(|&(a, b)| [a, b]).collect();
    edges.sort_unstable();
    edges.dedup();
    let mut split = Vec::new();
    for (offset, access) in chunks {
        let end = offset + access.size();
        let inner: Vec<u64> = edges
            .iter()
            .copied()
            .filter(|&edge| offset < edge && edge < end)
            .collect();
        if inner.is_empty() {
            split.push((offset, access));
            continue;
        }
        let bounds: Vec<u64> = std::iter::once(offset)
            .chain(inner)
            .chain(std::iter::once(end))
            .collect();
        for pair in bounds.windows(2) {
            let (start, stop) = (pair[0], pair[1]);
            let pieces = plan_memory_accesses(
                stop - start,
                gcd(source_alignment, start),
                gcd(destination_alignment, start),
                policy,
                stop - start,
            )
            .expect("pieces of a split chunk");
            split.extend(pieces.into_iter().map(|(at, piece)| (start + at, piece)));
        }
    }
    split
}

/// The memory intrinsics [`memory_intrinsic_rule`] is for.
pub const MEMORY_INTRINSICS: [&str; 3] = ["llvm.memcpy.", "llvm.memmove.", "llvm.memset."];

/// Plan and expand one bounded memory call; leave unsupported calls alone. Inline variants
/// ignore store budgets, zero bytes only forward state, and non-integral-pointer modules retain
/// copies to preserve external state.
pub fn rewrite_memory_intrinsic<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    policy: &MemoryLoweringPolicy,
    parallel_loads: bool,
) -> bool {
    let pointer_bits = cx.layout.pointer_size_bits(0).unwrap_or(64);
    let mut inline = false;
    let mut routine = memory_intrinsic(cx, call, pointer_bits, false).expect("a valid intrinsic");
    if routine.is_none() {
        inline = true;
        routine = memory_intrinsic(cx, call, pointer_bits, true).expect("a valid intrinsic");
    }
    let Some(routine) = routine else {
        return false;
    };
    let length = cx.call_arguments(call)[2];
    let LlvmType::Integer(length_bits) = cx.value_type(length) else {
        panic!("an integer length");
    };
    let Some(constant) = matchers::int_constant(cx.context, length) else {
        return false;
    };
    let size = u64::try_from(constant & ((BigInt::from(1) << length_bits) - 1)).expect("a size");
    let index_bits = cx.layout.index_size_bits(0).unwrap_or(64);
    if size >= 1 << (index_bits - 1)
        || (!inline && (policy.max_bytes == 0 || size > policy.max_bytes))
    {
        return false;
    }
    if !cx.layout.non_integral_address_spaces().is_empty() && routine != "memset" {
        return false;
    }
    let destination_alignment = matchers::argument_alignment(cx.context, call, 0) as u64;
    let source_alignment = if routine == "memset" {
        destination_alignment
    } else {
        matchers::argument_alignment(cx.context, call, 1) as u64
    };
    let limit = if inline {
        size
    } else if routine == "memset" {
        policy.max_set_stores as u64
    } else {
        policy.max_copy_stores as u64
    };
    let Some(planned) =
        plan_memory_accesses(size, source_alignment, destination_alignment, policy, limit)
    else {
        return false;
    };
    let planned = match policy.disambiguation {
        Some(disambiguation) if routine != "memset" => {
            let view = crate::isel::memory_disambiguate::MemoryView {
                context: cx.context,
                function: cx.function,
                data: crate::isel::memory_disambiguate::MemoryCx::data(cx),
                layout: &cx.layout,
                policy: disambiguation,
            };
            let stored = crate::isel::memory_disambiguate::stored_ranges(
                &view,
                cx.call_arguments(call)[1],
                size,
                crate::mir::state::input_state(cx.context, call),
            );
            split_at_stores(
                planned,
                &stored,
                source_alignment,
                destination_alignment,
                policy,
            )
        }
        _ => planned,
    };
    expand(cx, call, routine, &planned, parallel_loads);
    true
}

/// The rule for ordinary and inline memory intrinsics under `policy`.
pub fn memory_intrinsic_rule<X: 'static>(
    policy: MemoryLoweringPolicy,
    parallel_loads: bool,
) -> RewriteRule<X> {
    let policy = Rc::new(policy);
    RewriteRule::new("rewrite_memory_intrinsic", move |cx, call| {
        rewrite_memory_intrinsic(cx, call, &policy, parallel_loads)
    })
    .on_callee_prefixes(&MEMORY_INTRINSICS)
}
