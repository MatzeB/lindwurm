//! `legalize_x86_vectors` (Python's `x86/isel/vector_legalize.py`), as far as it is ported:
//! vector masks as integer lanes.
use super::features::{FeatureAVX512, FeatureDQI, FeatureSSE41, FeatureVLX, Features};
use super::integer_minmax::{expands_abs, expands_minmax, packed_minmax};
use super::policy::X86Policy;
use super::vector_actions::X86VectorLegalization;
use super::vector_masks::X86MaskTarget;
use super::vector_policy::{TypeAction, X86VectorPolicy, element_bits, lane_only, legal_bits};
use crate::hash::HashSet;
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::calls::build_call_properties;
use crate::isel::generic_build::{ResultType, build};
use crate::isel::generic_build::{build_constant, build_iconst, build_poison};
use crate::isel::generic_rewrite::signed_low_bits;
use crate::isel::rewrite::builder::{Const, replace_pure};
use crate::isel::rewrite::{RewriteContext, module_layout};
use crate::isel::rewrite::{RewriteRule, apply_rewrites, matchers, rewrites_of};
use crate::isel::vector_components::is_constant_operation;
use crate::isel::vector_legalize::{Legalizer, OperationAction, VectorPolicy};
use crate::isel::vector_masks::{extend_mask_arguments, lower_vector_masks};
use crate::mir::generic::Fields;
use crate::mir::generic::Plain;
use crate::mir::generic::{BinOp, Branch, Cast, Select};
use crate::mir::{GenericOp, LlvmType, Module};
use num_bigint::BigInt;

/// Recover a scalar word from its bytes before wide vector legalization (Python
/// `_serialized_scalar_bytes`).
///
/// `bitcast (icmp ne a, b) to iN` as `xor (bitcast (icmp eq a, b)), -1` where nothing else reads
/// the compare: the lanes' `pcmpeq` and `movmsk`, then one `xor` of the bits, where the mask would
/// need an inversion of the whole vector first (x86 has no lane-wise `pcmpne` without AVX-512's
/// mask registers, which selection does not use). The `xor` also sets the flags a test of the bits
/// reads, as llc's code has it. For example, a search for the first byte outside a set
/// (`find_first_not_of`) tests and counts the bits of one compare:
///
/// ```text
/// %ne = icmp ne <16 x i8> %a, %b         %eq = icmp eq <16 x i8> %a, %b
/// %m = bitcast <16 x i1> %ne to i16  ->  %e = bitcast <16 x i1> %eq to i16
///                                        %m = xor i16 %e, -1
/// ```
fn inverted_mask_bits(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    use crate::mir::generic::{Compare, GenericProps, Predicate};
    let source = matchers::data_inputs(cx.context, operation)[0];
    let result = cx.result(operation);
    let LlvmType::Integer(result_bits) = cx.value_type(result) else {
        return false;
    };
    if !matchers::matches(cx.context, source, &[GenericOp::Icmp])
        || cx.context.value(source).uses().len() != 1
    {
        return false;
    }
    let compare = matchers::defining_op(cx.context, source).expect("a compare");
    if !matches!(matchers::generic(cx.context, compare), GenericProps::Compare(c) if c.pred == Predicate::Ne)
    {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, compare);
    let (a, b) = (inputs[0], inputs[1]);
    let LlvmType::Vector {
        count,
        scalable,
        element,
    } = cx.value_type(a)
    else {
        return false;
    };
    let LlvmType::Integer(element_bits) = *element else {
        return false;
    };
    if scalable
        || ![8, 16, 32, 64].contains(&element_bits)
        || count != u64::from(result_bits)
        || (u64::from(element_bits) * count) % 128 != 0
    {
        return false;
    }
    let block = cx.block_of(operation);
    let compare_type = cx.context.value(source).ty.clone();
    let equal = cx.build_value(
        block,
        GenericOp::Icmp,
        compare_type,
        &[a, b],
        Compare::new(Predicate::Eq),
    );
    let carrier = cx.context.value(result).ty.clone();
    let bits = cx.build_value(
        block,
        GenericOp::Bitcast,
        carrier.clone(),
        &[equal],
        Cast::new(),
    );
    // An equality test of the bits with a constant tests the compare's bits with the constant's
    // inversion: `cmp` and a branch in the loop, the `xor` only where the bits are counted.
    for use_ in cx.context.value(result).uses().to_vec() {
        let crate::ir::OperandOwner::Operation(user) = cx.context.operand(use_).owner else {
            continue;
        };
        if cx.context.operation(user).block.is_none() {
            continue;
        }
        let predicate = match matchers::generic(cx.context, user) {
            GenericProps::Compare(c)
                if cx.context.opcode(user) == GenericOp::Icmp.id()
                    && matches!(c.pred, Predicate::Eq | Predicate::Ne) =>
            {
                c.pred
            }
            _ => continue,
        };
        let user_inputs = matchers::data_inputs(cx.context, user);
        let (lhs, rhs) = (user_inputs[0], user_inputs[1]);
        let other = if lhs == result { rhs } else { lhs };
        let Some(constant) = matchers::int_constant(cx.context, other).cloned() else {
            continue;
        };
        let user_block = cx.block_of(user);
        let user_type = cx.context.value(cx.result(user)).ty.clone();
        let inverted = build_iconst(cx.context, cx.function, carrier.clone(), -1 - constant);
        let test = cx.build_value(
            user_block,
            GenericOp::Icmp,
            user_type,
            &[bits, inverted],
            Compare::new(predicate),
        );
        replace_pure(cx.context, user, test);
    }
    if cx.context.value(result).uses().is_empty() {
        cx.context.invalidate_operation(operation);
    } else {
        let all_ones = build_iconst(cx.context, cx.function, carrier.clone(), -1);
        let inverted = cx.build_value(
            block,
            GenericOp::Xor,
            carrier,
            &[bits, all_ones],
            BinOp::new(),
        );
        replace_pure(cx.context, operation, inverted);
    }
    cx.context.invalidate_operation(compare);
    true
}

/// A splat shifted by consecutive byte positions and truncated to bytes is a bitcast of the
/// scalar, byte-swapped for the reverse of native order. The function's DataLayout fixes which
/// order needs the swap. The original splat and shifts stay for any other readers.
fn serialized_scalar_bytes(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let ty = cx.value_type(cx.result(operation));
    let LlvmType::Vector {
        count,
        scalable: false,
        element,
    } = &ty
    else {
        return false;
    };
    let count = *count;
    if **element != LlvmType::Integer(8) || !matches!(count, 2 | 4 | 8) {
        return false;
    }
    let shifted = matchers::data_inputs(cx.context, operation)[0];
    if !matchers::matches(cx.context, shifted, &[GenericOp::Lshr]) {
        return false;
    }
    let shift = matchers::defining_op(cx.context, shifted).expect("a shift");
    let parts = matchers::data_inputs(cx.context, shift);
    let (splat, counts) = (parts[0], parts[1]);
    let bits = 8 * count as u32;
    let wide = LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(LlvmType::Integer(bits)),
    };
    if cx.value_type(splat) != wide {
        return false;
    }
    let mut amounts = Vec::new();
    for lane in 0..count as usize {
        let Some((lane_type, text)) = matchers::vector_constant_lane(cx.context, counts, lane)
        else {
            return false;
        };
        let Ok(amount) = text.parse::<u64>() else {
            return false;
        };
        if lane_type != format!("i{bits}") {
            return false;
        }
        amounts.push(amount);
    }
    let increasing: Vec<u64> = (0..count).map(|i| 8 * i).collect();
    let decreasing: Vec<u64> = increasing.iter().rev().copied().collect();
    if amounts != increasing && amounts != decreasing {
        return false;
    }
    if !matchers::matches(cx.context, splat, &[GenericOp::ShuffleVector]) {
        return false;
    }
    match matchers::vector_mask(cx.context, splat) {
        Some(mask) if mask.iter().all(Option::is_some) => {}
        _ => return false,
    }
    let Some(scalar) = super::vector_actions::scalar_splat(cx, splat) else {
        return false;
    };
    let scalar_type = LlvmType::Integer(bits);
    if cx.value_type(scalar) != scalar_type {
        return false;
    }
    let mut replacement = scalar;
    let native = if cx.layout.little_endian() {
        &increasing
    } else {
        &decreasing
    };
    if &amounts != native {
        let block = cx.block_of(operation);
        replacement = cx.build_value(block, GenericOp::Bswap, &scalar_type, &[scalar], Plain);
    }
    let cast = cx.build_value(
        cx.block_of(operation),
        GenericOp::Bitcast,
        &ty,
        &[replacement],
        Cast::new(),
    );
    replace_pure(cx.context, operation, cast);
    true
}

/// Add a zero-extended mask by subtracting its all-ones form (Python `_add_vector_mask`).
fn add_vector_mask(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let result = cx.result(operation);
    let ty = cx.value_type(result);
    let LlvmType::Vector { element, .. } = &ty else {
        return false;
    };
    if !matches!(**element, LlvmType::Integer(_)) {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let (mut a, mut b) = (inputs[0], inputs[1]);
    if matchers::matches(cx.context, a, &[GenericOp::Zext]) {
        (a, b) = (b, a);
    }
    if !matchers::matches(cx.context, b, &[GenericOp::Zext])
        || cx.context.value(b).uses().len() != 1
    {
        return false;
    }
    let extend = matchers::defining_op(cx.context, b).expect("an extension");
    let mask = matchers::data_inputs(cx.context, extend)[0];
    let LlvmType::Vector { element, .. } = cx.value_type(mask) else {
        return false;
    };
    if *element != LlvmType::Integer(1) {
        return false;
    }
    let block = cx.block_of(operation);
    let signed_mask = cx.build_value(block, GenericOp::Sext, &ty, &[mask], Cast::new());
    let result = cx.build_value(block, GenericOp::Sub, &ty, &[a, signed_mask], BinOp::new());
    replace_pure(cx.context, operation, result);
    replace_pure(cx.context, extend, result);
    true
}

/// The vector `value` crosses a function boundary in if it is not its own: a mask `<N x i1>` as
/// `promoted_mask()`, of which 64 lanes do only with AVX-512BW, without which LLVM passes 64
/// scalars; a vector of up to 128 bits that no register holds as it is, as `<2 x i8>` or
/// `<3 x float>`, as the low lanes of one that fills an XMM register, as LLVM widens it.
fn boundary_type(
    cx: &RewriteContext<'_, ()>,
    value: ValueId,
    policy: &X86Policy,
) -> Result<Option<LlvmType>, String> {
    if cx.context.value(value).ty == crate::mir::Type::State {
        return Ok(None);
    }
    let ty = cx.value_type(value);
    let Some(promoted) = super::abi::promoted_mask(&ty) else {
        let LlvmType::Vector { count, element, .. } = &ty else {
            return Ok(None);
        };
        if **element == LlvmType::Integer(1) || lane_only(&ty) {
            return Ok(None);
        }
        let bits = element_bits(&ty);
        let size = u64::from(bits) * count;
        // One lane is refused: LLVM passes it as its scalar.
        if size > 128 || legal_bits(size as u32, false, false) || *count == 1 {
            return Ok(None);
        }
        // A call is planned by the types of its operands, widened by then.
        super::abi::check_boundary_lanes(&ty)?;
        return Ok(Some(LlvmType::Vector {
            count: u64::from(128 / bits),
            scalable: false,
            element: element.clone(),
        }));
    };
    if matches!(promoted, LlvmType::Vector { count: 64, .. })
        && !(policy.features.contains(super::features::FeatureBWI)
            && super::vector_policy::zmm_registers(policy))
    {
        return Err(
            "Unsupported argument or result type <64 x i1>: without avx512bw it takes 64 scalars"
                .into(),
        );
    }
    Ok(Some(promoted))
}

/// The low `lanes` lanes of `value` in a vector of `count`.
fn low_lanes(
    cx: &mut RewriteContext<'_, ()>,
    block: BlockId,
    value: ValueId,
    lanes: u64,
    count: u64,
) -> ValueId {
    let ty = cx.value_type(value);
    let LlvmType::Vector { element, .. } = &ty else {
        panic!("a vector")
    };
    let vector = |element: LlvmType| LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(element),
    };
    let result_type = vector((**element).clone());
    let indices: Vec<String> = (0..count)
        .map(|i| {
            if i < lanes {
                format!("i32 {i}")
            } else {
                "i32 poison".into()
            }
        })
        .collect();
    let poison = build_poison(cx.context, cx.function, &ty);
    let mask = build_constant(
        cx.context,
        cx.function,
        &Const::Text(
            vector(LlvmType::Integer(32)),
            format!("<{}>", indices.join(", ")),
        ),
    );
    cx.build_value(
        block,
        GenericOp::ShuffleVector,
        &result_type,
        &[value, poison, mask],
        Plain,
    )
}

fn is_mask(ty: &LlvmType) -> bool {
    matches!(ty, LlvmType::Vector { element, .. } if **element == LlvmType::Integer(1))
}

fn lanes_of(ty: &LlvmType) -> u64 {
    let LlvmType::Vector { count, .. } = ty else {
        panic!("a vector type")
    };
    *count
}

/// `value` as the vector it crosses a boundary in.
fn send_vector(
    cx: &mut RewriteContext<'_, ()>,
    block: BlockId,
    value: ValueId,
    boundary: &LlvmType,
) -> ValueId {
    let ty = cx.value_type(value);
    if is_mask(&ty) {
        return cx.build_value(block, GenericOp::Sext, boundary, &[value], Cast::new());
    }
    low_lanes(cx, block, value, lanes_of(&ty), lanes_of(boundary))
}

/// Retype `value`, an argument or the result of a call in `block`, to the vector it arrives in, of
/// which its users read the low lanes, and of a mask the lowest bits.
fn receive_vector(
    cx: &mut RewriteContext<'_, ()>,
    block: BlockId,
    value: ValueId,
    boundary: &LlvmType,
) {
    let ty = cx.value_type(value);
    let uses = cx.context.value(value).uses().to_vec();
    cx.context.set_value_type(value, boundary.result_type());
    let own = if is_mask(&ty) {
        cx.build_value(block, GenericOp::Trunc, &ty, &[value], Cast::new())
    } else {
        low_lanes(cx, block, value, lanes_of(&ty), lanes_of(&ty))
    };
    for use_ in uses {
        cx.context.set_operand(use_, Some(own));
    }
}

/// `bitcast <16 x i1> %m to <2 x i8>`, or back, through the integer of the bits, which `pmovmskb`
/// and its kin make.
fn mask_bits_as_lanes(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let source = matchers::data_inputs(cx.context, operation)[0];
    let ty = cx.value_type(source);
    let result = cx.value_type(cx.result(operation));
    if !matches!(ty, LlvmType::Vector { .. }) || !matches!(result, LlvmType::Vector { .. }) {
        return false;
    }
    let (mask, lanes) = if is_mask(&ty) {
        (&ty, &result)
    } else {
        (&result, &ty)
    };
    let count = lanes_of(mask);
    if !is_mask(mask) || is_mask(lanes) || lane_only(lanes) || ![8, 16, 32, 64].contains(&count) {
        return false;
    }
    let block = cx.block_of(operation);
    let bits = cx.build_value(
        block,
        GenericOp::Bitcast,
        LlvmType::Integer(count as u32),
        &[source],
        Cast::new(),
    );
    let replacement = cx.build_value(block, GenericOp::Bitcast, &result, &[bits], Cast::new());
    replace_pure(cx.context, operation, replacement);
    true
}

/// Masks `<N x i1>` and short vectors as arguments and results, of the function and of its calls, in
/// the lanes the calling convention gives them (`boundary_type()`). A sent mask is sign-extended,
/// which is the comparison that makes most of them. What the function returns is on the edges into
/// its exit block.
fn promote_boundary_vectors(
    cx: &mut RewriteContext<'_, ()>,
    policy: &X86Policy,
) -> Result<bool, String> {
    let mut changed = false;
    let exit = cx.function.exit(cx.context).expect("an exit block");
    for result in cx.context.block(exit).arguments().to_vec() {
        if let Some(promoted) = boundary_type(cx, result, policy)? {
            cx.context.set_value_type(result, promoted.result_type());
            changed = true;
        }
    }
    let entry = cx.function.entry(cx.context).expect("an entry block");
    for argument in cx.context.block(entry).arguments().to_vec() {
        if let Some(promoted) = boundary_type(cx, argument, policy)? {
            receive_vector(cx, entry, argument, &promoted);
            changed = true;
        }
    }
    for block in cx.blocks() {
        for operation in cx.context.block(block).operations().to_vec() {
            let opcode = cx.context.opcode(operation);
            let invoke = opcode == GenericOp::Invoke.id();
            let sent = if opcode == GenericOp::Return.id() {
                let &[edge] = cx.context.block(block).outgoing() else {
                    return Err("a return without its edge".into());
                };
                cx.context.edge(edge).operands().to_vec()
            } else if invoke || opcode == GenericOp::Call.id() {
                cx.context.operation(operation).operands()[1..].to_vec()
            } else {
                continue;
            };
            for operand in sent {
                let value = matchers::operand_value(cx.context, operand);
                if let Some(promoted) = boundary_type(cx, value, policy)? {
                    let sent = send_vector(cx, block, value, &promoted);
                    cx.context.set_operand(operand, Some(sent));
                    changed = true;
                }
            }
            // The results of an invoke exist past the normal edge only.
            let normal = invoke.then(|| cx.context.block(block).outgoing()[0]);
            let mut receiver = normal.map_or(block, |edge| cx.context.edge(edge).dest);
            for result in cx.context.operation(operation).results().to_vec() {
                if let Some(promoted) = boundary_type(cx, result, policy)? {
                    if let Some(edge) = normal
                        && cx.context.block(receiver).incoming().len() > 1
                    {
                        receiver = super::passes::split_edge(cx.context, cx.function, edge);
                        build(cx.context, receiver, GenericOp::Br, &[], Branch::new());
                    }
                    receive_vector(cx, receiver, result, &promoted);
                    changed = true;
                }
            }
        }
    }
    Ok(changed)
}

pub fn legalize_x86_vectors(module: &mut Module, function: usize) -> Result<bool, String> {
    let Module {
        contexts,
        functions,
        data,
        target,
        ..
    } = module;
    let context = &mut contexts[function];
    let policy = X86Policy::for_function_parts(functions, function, target, data.as_ref())?;
    let layout = module_layout(target, data.as_ref());
    let mut cx = RewriteContext::new(context, &functions[function], data, ()).with_layout(layout);
    let target = X86MaskTarget {
        policy: policy.clone(),
    };
    cx.disambiguation = policy.disambiguation;
    let mut changed = promote_boundary_vectors(&mut cx, &policy)?;
    changed |= apply_rewrites(
        &rewrites_of(vec![
            crate::x86::lower_generic::rule_split_volatile_aggregate_store(),
        ]),
        &mut cx,
        false,
    )?;
    // `half` and `bfloat` as their bits, before the vectors of them are legalized; a comparison's
    // extensions convert in a later scan.
    changed |= apply_rewrites(
        &rewrites_of(crate::isel::half_promotion::half_promotion_rules(
            crate::x86::half_conversions::x86_half_conversions(&policy.features),
        )),
        &mut cx,
        true,
    )?;
    super::compress_expand::require_compress_expand(&cx, &policy)?;
    super::scatter_intrinsics::require_scatters(&cx, &policy)?;
    changed |= crate::isel::loaded_bytes::combine_loaded_bytes(&mut cx, 32);
    changed |= apply_rewrites(
        &rewrites_of(vec![
            crate::isel::extracted_lanes::rule_load_word_for_lanes(),
            crate::isel::truncated_lanes::rule_extract_truncated_lane(),
        ]),
        &mut cx,
        false,
    )?;
    let mut product_widths = if policy.features.contains(FeatureSSE41) {
        vec![16, 32]
    } else {
        vec![16]
    };
    if [
        super::features::FeatureAVX512,
        FeatureDQI,
        super::features::FeatureVLX,
    ]
    .iter()
    .all(|&f| policy.features.contains(f))
    {
        product_widths.push(64);
    }
    changed |= apply_rewrites(
        &rewrites_of(vec![
            crate::isel::divisibility::vector_divisibility_rule(product_widths),
            RewriteRule::new("R_ADD_VECTOR_MASK", add_vector_mask).on_operations(&[GenericOp::Add]),
        ]),
        &mut cx,
        false,
    )?;
    changed |= apply_rewrites(
        &rewrites_of(super::zero_tests::zero_test_rules(&policy.features)),
        &mut cx,
        false,
    )?;
    changed |= apply_rewrites(
        &rewrites_of(vec![
            RewriteRule::new("R_MASK_BITS_AS_LANES", mask_bits_as_lanes)
                .on_operations(&[GenericOp::Bitcast]),
        ]),
        &mut cx,
        false,
    )?;
    // After the zero tests, which take a mask's only test whole.
    changed |= apply_rewrites(
        &rewrites_of(vec![
            RewriteRule::new("R_INVERTED_MASK_BITS", inverted_mask_bits)
                .on_operations(&[GenericOp::Bitcast]),
        ]),
        &mut cx,
        false,
    )?;
    changed |= crate::isel::wide_integers::lower_wide_integer_bitcasts(&mut cx)?;
    let sse41 = policy.features.contains(FeatureSSE41);
    let mut scan_rules = vec![
        crate::isel::shuffle_chains::rule_compose_shuffle_chains(),
        RewriteRule::new("R_SERIALIZED_SCALAR_BYTES", serialized_scalar_bytes)
            .on_operations(&[GenericOp::Trunc]),
        super::integer_multiply::word_product_rule(&policy),
    ];
    scan_rules.extend(crate::isel::vector_intrinsics::vector_intrinsic_rules());
    scan_rules.push(crate::isel::permuted_reductions::rule_reduce_without_permutations());
    scan_rules.push(
        RewriteRule::new("rewrite_vector_round", move |cx, op| {
            matches!(cx.value_type(cx.result(op)), LlvmType::Vector { .. })
                && super::lower_generic::expand_round(cx, op, sse41)
        })
        .on_callee_prefixes(&["llvm.round."]),
    );
    changed |= apply_rewrites(&rewrites_of(scan_rules), &mut cx, false)?;
    // After the intrinsics: a vector umul/smul.with.overflow of words expands into the products of
    // dwords whose high halves this takes.
    changed |= apply_rewrites(
        &rewrites_of(vec![super::integer_multiply::word_high_product_rule(
            &policy.features,
        )]),
        &mut cx,
        false,
    )?;
    // Byte moves and masks after what the scans above compose and expand.
    changed |= apply_rewrites(
        &rewrites_of(vec![super::byte_shuffles::byte_shuffle_rule(
            &policy.features,
        )]),
        &mut cx,
        false,
    )?;
    for block in cx.blocks() {
        for operation in cx.context.block(block).operations().to_vec() {
            changed |= packed_memory(&mut cx, operation);
        }
    }
    changed |= expand_vector_operations(&mut cx, &policy.features);
    convert_through_dwords(&mut cx);
    step_casts(&mut cx, &policy.features);
    changed |= apply_rewrites(
        &rewrites_of(vec![narrow_truncated_arithmetic_rule(&policy.features)]),
        &mut cx,
        false,
    )?;
    changed |= apply_rewrites(
        &rewrites_of(vec![truncation_shuffle_rule(&policy.features)]),
        &mut cx,
        false,
    )?;
    let mut vectors = X86VectorLegalization::new(&policy.features, X86VectorPolicy::default());
    vectors.allow_zmm = super::vector_policy::zmm_registers(&policy);
    vectors.split_gather_lane_stores = policy.tune_cpu.starts_with("znver");
    let excluded = lane_bound_masks(&cx, &vectors);
    changed |= lower_vector_masks(&mut cx, &target, &excluded);
    changed |= extend_mask_arguments(&mut cx, &target);
    changed |= crate::isel::masked_memory::lower_masked_memory_masks(&mut cx)?;
    changed |= super::vector_zmm::narrow_target_intrinsics(&mut cx, &mut vectors)?;
    // `legalize_vectors()`: expansions again (masks may have made min/max), then each graph.
    changed |= expand_vector_operations(&mut cx, &policy.features);
    let operations: Vec<_> = cx
        .blocks()
        .into_iter()
        .flat_map(|b| cx.context.block(b).operations().to_vec())
        .collect();
    let components = crate::isel::vector_components::vector_components(&cx, &vectors.cuts.bridges);
    let loops = crate::isel::vector_legalize::SharedLoopFacts::default();
    for (component, arguments) in components {
        let chosen = vectors.component_policy(&cx, &component, &arguments);
        let mut legalizer = Legalizer::new(&chosen);
        legalizer.loops = loops.clone();
        legalizer.stacked = component
            .iter()
            .copied()
            .filter(|&op| {
                let opcode = cx.context.opcode(op);
                (opcode == GenericOp::ExtractElement.id()
                    || opcode == GenericOp::InsertElement.id())
                    && chosen.operation_action(&cx, op) == OperationAction::Stack
            })
            .collect();
        check_target_intrinsics(&cx, &chosen, &component)?;
        legalizer.decide(&cx, &component, &arguments);
        let outcome = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            legalizer.run(&mut cx, &component, &arguments)
        }));
        match outcome {
            Ok(did) => changed |= did,
            Err(payload) => {
                // A raised Python exception is no failure of the legalizer: it goes on.
                let payload = crate::raise::reraise(payload);
                let message = payload
                    .downcast_ref::<String>()
                    .cloned()
                    .or_else(|| payload.downcast_ref::<&str>().map(|s| s.to_string()))
                    .unwrap_or_default();
                return Err(message);
            }
        }
    }
    // What the pass leaves unused of the constants that were there.
    for operation in operations {
        if cx.context.is_live(operation)
            && is_constant_operation(cx.context.opcode(operation))
            && cx
                .context
                .operation(operation)
                .results()
                .iter()
                .all(|&r| cx.context.value(r).uses().is_empty())
        {
            cx.context.invalidate_operation(operation);
            changed = true;
        }
    }
    changed |= apply_rewrites(&rewrites_of(vec![rule_join_movmsk_pairs()]), &mut cx, false)?;
    Ok(changed)
}

const NARROWABLE: [GenericOp; 6] = [
    GenericOp::Add,
    GenericOp::Sub,
    GenericOp::Mul,
    GenericOp::And,
    GenericOp::Or,
    GenericOp::Xor,
];

/// The integer vector constant `value` truncated to `ty`, or none.
fn truncated_constant(
    cx: &RewriteContext<'_, ()>,
    value: crate::ir::ValueId,
    ty: &LlvmType,
) -> Option<Const> {
    if !matchers::matches(cx.context, value, &[GenericOp::Constant])
        || matchers::is_zeroinitializer(cx.context, value)
    {
        return None;
    }
    let LlvmType::Vector { count, element, .. } = ty else {
        return None;
    };
    let LlvmType::Integer(bits) = **element else {
        return None;
    };
    let mut lanes = Vec::new();
    for lane in 0..*count as usize {
        let (_, text) = matchers::vector_constant_lane(cx.context, value, lane)?;
        lanes.push(match text.as_str() {
            "undef" | "poison" => format!("{} undef", element.mir_text()),
            other => format!(
                "{} {}",
                element.mir_text(),
                signed_low_bits(&other.parse::<BigInt>().ok()?, bits)
            ),
        });
    }
    Some(Const::Text(ty.clone(), format!("<{}>", lanes.join(", "))))
}

/// Whether `operation`, a multiply of qword lanes truncated to `ty`, narrows whatever its
/// operands: without AVX-512DQ's VPMULLQ a qword product takes three PMULUDQ, two shifts and two
/// adds, and the dword or word one a single PMULLD or PMULLW, so truncating both operands first is
/// cheaper even where neither is a constant, as LLVM's `combineTruncatedArithmetic()` narrows it
/// (Python `_wide_product_narrows`).
fn wide_product_narrows(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    ty: &LlvmType,
    features: &Features,
) -> bool {
    let source = cx.value_type(cx.result(operation));
    let (
        LlvmType::Vector {
            element: source, ..
        },
        LlvmType::Vector { element, .. },
    ) = (&source, ty)
    else {
        return false;
    };
    cx.context.opcode(operation) == GenericOp::Mul.id()
        && !features.contains(FeatureDQI)
        && matches!(**source, LlvmType::Integer(64))
        && match **element {
            LlvmType::Integer(16) => true,
            LlvmType::Integer(32) => features.contains(FeatureSSE41),
            _ => false,
        }
}

/// Truncate before arithmetic with a constant, or a square, whose result is only truncated:
/// `trunc (add <8 x i64> %x, C)` to `<8 x i32>` becomes `add (trunc %x), (trunc C)`, as LLVM's
/// DAG combiner narrows a binary operation under a truncation when one operand is a constant.
fn narrow_truncated_arithmetic(
    cx: &mut RewriteContext<'_, ()>,
    operation: OperationId,
    features: &Features,
) -> bool {
    let Some(&result) = cx.context.operation(operation).results().first() else {
        return false;
    };
    let uses = cx.context.value(result).uses().to_vec();
    let users: Vec<OperationId> = uses
        .iter()
        .filter_map(|&u| match cx.context.operand(u).owner {
            crate::ir::OperandOwner::Operation(o) => Some(o),
            _ => None,
        })
        .collect();
    if users.is_empty()
        || users.len() != uses.len()
        || users
            .iter()
            .any(|&u| cx.context.opcode(u) != GenericOp::Trunc.id())
    {
        return false;
    }
    let ty = cx.value_type(cx.result(users[0]));
    if !matches!(ty, LlvmType::Vector { .. })
        || users.iter().any(|&u| cx.value_type(cx.result(u)) != ty)
    {
        return false;
    }
    let inputs: Vec<_> = matchers::data_inputs(cx.context, operation)
        .into_iter()
        .take(2)
        .collect();
    let constants: Vec<Option<Const>> = inputs
        .iter()
        .map(|&v| truncated_constant(cx, v, &ty))
        .collect();
    let square = cx.context.opcode(operation) == GenericOp::Mul.id() && inputs[0] == inputs[1];
    if constants[0].is_none()
        && constants[1].is_none()
        && !square
        && !wide_product_narrows(cx, operation, &ty, features)
    {
        return false;
    }
    let name = GenericOp::from_id(cx.context.opcode(operation)).expect("arithmetic");
    for user in users {
        let narrowed: Vec<ValueId> = if square {
            let operand = cx.build_value(
                cx.block_of(user),
                GenericOp::Trunc,
                &ty,
                &[inputs[0]],
                Cast::new(),
            );
            vec![operand, operand]
        } else {
            // The truncations first, then the constants, as the operation reads them.
            let mut narrowed = Vec::new();
            for (&value, constant) in inputs.iter().zip(&constants) {
                narrowed.push(match constant {
                    None => Ok(cx.build_value(
                        cx.block_of(user),
                        GenericOp::Trunc,
                        &ty,
                        &[value],
                        Cast::new(),
                    )),
                    Some(c) => Err(c.clone()),
                });
            }
            narrowed
                .into_iter()
                .map(|operand| match operand {
                    Ok(value) => value,
                    Err(constant) => build_constant(cx.context, cx.function, &constant),
                })
                .collect()
        };
        let block = cx.block_of(user);
        let made = cx.build_value(block, name, &ty, &narrowed, BinOp::new());
        replace_pure(cx.context, user, made);
    }
    cx.context.invalidate_operation(operation);
    true
}

/// `narrow_truncated_arithmetic` for `features` (Python `narrow_truncated_arithmetic_rule`).
fn narrow_truncated_arithmetic_rule(features: &Features) -> RewriteRule<()> {
    let features = features.clone();
    RewriteRule::new("narrow_truncated_arithmetic", move |cx, op| {
        narrow_truncated_arithmetic(cx, op, &features)
    })
    .on_operations(&NARROWABLE)
}

/// Truncate qword lanes to dwords by a shuffle of the low dwords, as LLVM's x86 lowering does
/// (`combineVectorTruncation()`): `trunc <8 x i64>` to `<8 x i32>` is the even lanes of the vector
/// as `<16 x i32>`. Not the qwords of one YMM register under AVX-512VL, which one `vpmovqd`
/// truncates (`truncates_natively()` of `x86/select/vectors.rs`).
fn truncation_as_shuffle(
    cx: &mut RewriteContext<'_, ()>,
    operation: OperationId,
    features: &Features,
) -> bool {
    let source = matchers::data_inputs(cx.context, operation)[0];
    let (source_type, ty) = (cx.value_type(source), cx.value_type(cx.result(operation)));
    let (
        LlvmType::Vector { element: from, .. },
        LlvmType::Vector {
            count: lanes,
            element: to,
            ..
        },
    ) = (&source_type, &ty)
    else {
        return false;
    };
    if **from != LlvmType::Integer(64)
        || **to != LlvmType::Integer(32)
        || *lanes < 4
        || lanes % 4 != 0
    {
        return false;
    }
    if *lanes == 4 && features.contains(FeatureAVX512) && features.contains(FeatureVLX) {
        return false;
    }
    let dwords = LlvmType::Vector {
        count: 2 * lanes,
        scalable: false,
        element: Box::new(LlvmType::Integer(32)),
    };
    let cast = cx.build_value(
        cx.block_of(operation),
        GenericOp::Bitcast,
        &dwords,
        &[source],
        Cast::new(),
    );
    let index_type = LlvmType::Vector {
        count: *lanes,
        scalable: false,
        element: Box::new(LlvmType::Integer(32)),
    };
    let indices: Vec<String> = (0..*lanes).map(|i| format!("i32 {}", 2 * i)).collect();
    let mask = Const::Text(index_type, format!("<{}>", indices.join(", ")));
    let poison = build_poison(cx.context, cx.function, &dwords);
    let mask = build_constant(cx.context, cx.function, &mask);
    let shuffle = cx.build_value(
        cx.block_of(operation),
        GenericOp::ShuffleVector,
        &ty,
        &[cast, poison, mask],
        Plain,
    );
    replace_pure(cx.context, operation, shuffle);
    true
}

fn truncation_shuffle_rule(features: &Features) -> RewriteRule<()> {
    let features = features.clone();
    RewriteRule::new("truncation_as_shuffle", move |cx, op| {
        truncation_as_shuffle(cx, op, &features)
    })
    .on_operations(&[GenericOp::Trunc])
}

/// Load or store a vector of lanes that are no whole bytes, `<4 x i2>`, as the integer of its
/// bits, which a bitcast takes apart or puts together: the data layout packs such lanes, lane 0 in
/// the low bits on a little-endian target. The access keeps its attributes and its state.
/// Element-wise accesses stay as they are.
fn packed_memory(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    use crate::mir::generic::GenericProps;
    let (value, loading, elementwise) = match matchers::generic(cx.context, operation) {
        GenericProps::Load(record) => (cx.result(operation), true, record.elementwise),
        GenericProps::Store(_) => (
            matchers::data_inputs(cx.context, operation)[0],
            false,
            false,
        ),
        _ => return false,
    };
    let ty = cx.value_type(value);
    let LlvmType::Vector { count, element, .. } = &ty else {
        return false;
    };
    let LlvmType::Integer(lane_bits) = **element else {
        return false;
    };
    if lane_bits % 8 == 0 || elementwise {
        return false;
    }
    let integer = LlvmType::Integer(lane_bits * *count as u32);
    if !loading {
        let packed = cx.build_value(
            cx.block_of(operation),
            GenericOp::Bitcast,
            &integer,
            &[value],
            Cast::new(),
        );
        let slot = cx.context.operation(operation).operands()[0];
        cx.context.set_operand(slot, Some(packed));
        return true;
    }
    let uses = cx.context.value(value).uses().to_vec();
    cx.context
        .set_value_type(value, crate::mir::Type::Llvm(integer.mir_text()));
    let block = cx.block_of(operation);
    let operations = cx.context.block(block).operations();
    let after = operations[operations.iter().position(|&o| o == operation).unwrap() + 1];
    let vector = cx.build_value(
        cx.block_of(after),
        GenericOp::Bitcast,
        &ty,
        &[value],
        Cast::new(),
    );
    for use_ in uses {
        cx.context.set_operand(use_, Some(vector));
    }
    true
}

/// What an operation on vectors the policy expands becomes (Python's `OperationAction.EXPAND`).
fn int_vector(cx: &RewriteContext<'_, ()>, ty: &LlvmType) -> Option<(u64, u32)> {
    let _ = cx;
    match ty {
        LlvmType::Vector { count, element, .. } => match **element {
            LlvmType::Integer(bits) => Some((*count, bits)),
            _ => None,
        },
        _ => None,
    }
}

fn call_return(cx: &RewriteContext<'_, ()>, operation: OperationId) -> Option<LlvmType> {
    let view = matchers::call_view(cx.context, operation)?;
    let crate::mir::Type::Llvm(text) = view.function_type else {
        return None;
    };
    match LlvmType::from_mir_text(text) {
        LlvmType::Function { result, .. } => Some(*result),
        _ => None,
    }
}

/// Whether a power-of-two integer reduction has a packed tree step.
fn shuffle_reduction_expands(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    features: &Features,
) -> bool {
    if cx.context.opcode(operation) != GenericOp::BuiltinCall.id() {
        return false;
    }
    let name = cx.callee_name(operation).unwrap_or_default();
    if !name.starts_with("llvm.vector.reduce.") {
        return false;
    }
    let arguments = cx.call_arguments(operation);
    if arguments.len() != 1 {
        return false;
    }
    let Some((lanes, bits)) = int_vector(cx, &cx.value_type(arguments[0])) else {
        return false;
    };
    let kind = name.split('.').nth(3).unwrap_or("");
    ((kind == "mul" && (bits == 16 || (bits == 32 && features.contains(FeatureSSE41))))
        || packed_minmax(kind, bits, features))
        && lanes > 1
        && lanes & (lanes - 1) == 0
}

fn minmax_expands(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    features: &Features,
) -> bool {
    if cx.context.opcode(operation) != GenericOp::BuiltinCall.id() {
        return false;
    }
    let Some((lanes, bits)) = call_return(cx, operation).and_then(|t| int_vector(cx, &t)) else {
        return false;
    };
    let name = cx.callee_name(operation).unwrap_or_default();
    let kind = name
        .strip_prefix("llvm.")
        .unwrap_or("")
        .split('.')
        .next()
        .unwrap_or("")
        .to_string();
    name == format!("llvm.{kind}.v{lanes}i{bits}")
        && u64::from(bits) * lanes >= 32
        && expands_minmax(&kind, bits, features)
        && !super::integer_minmax::folded_saturation_only(cx, operation, 0)
}

fn abs_expands(cx: &RewriteContext<'_, ()>, operation: OperationId, features: &Features) -> bool {
    if cx.context.opcode(operation) != GenericOp::BuiltinCall.id() {
        return false;
    }
    let Some((lanes, bits)) = call_return(cx, operation).and_then(|t| int_vector(cx, &t)) else {
        return false;
    };
    cx.callee_name(operation).unwrap_or_default() == format!("llvm.abs.v{lanes}i{bits}")
        && expands_abs(bits, features)
}

fn frozen_or_constant(
    cx: &mut RewriteContext<'_, ()>,
    anchor: OperationId,
    value: crate::ir::ValueId,
    ty: &LlvmType,
) -> crate::ir::ValueId {
    if matchers::matches(cx.context, value, &[GenericOp::Constant]) {
        return value;
    }
    let block = cx.block_of(anchor);
    cx.build_value(block, GenericOp::Freeze, ty, &[value], Plain)
}

/// Integer abs of vector `x` as `(x ^ s) - s`, s the sign of each lane in every bit.
fn shift_abs(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> ValueId {
    let ty = cx.value_type(cx.result(operation));
    let (lanes, bits) = int_vector(cx, &ty).expect("an integer vector");
    let argument = cx.call_arguments(operation)[0];
    let x = frozen_or_constant(cx, operation, argument, &ty);
    let element = LlvmType::Integer(bits).mir_text();
    let count = Const::Text(
        ty.clone(),
        format!(
            "<{}>",
            vec![format!("{element} {}", bits - 1); lanes as usize].join(", ")
        ),
    );
    let count = build_constant(cx.context, cx.function, &count);
    let sign = cx.build_value(
        cx.block_of(operation),
        GenericOp::Ashr,
        &ty,
        &[x, count],
        BinOp::new(),
    );
    let flipped = cx.build_value(
        cx.block_of(operation),
        GenericOp::Xor,
        &ty,
        &[x, sign],
        BinOp::new(),
    );
    cx.build_value(
        cx.block_of(operation),
        GenericOp::Sub,
        &ty,
        &[flipped, sign],
        BinOp::new(),
    )
}

/// Integer min/max of vectors `a` and `b` as `select(a < b, a, b)` and the like.
fn compare_select_minmax(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> ValueId {
    use crate::mir::generic::Predicate;
    let name = cx.callee_name(operation).unwrap_or_default();
    let kind = name.split('.').nth(1).unwrap_or("").to_string();
    let ty = cx.value_type(cx.result(operation));
    let mut inputs = Vec::new();
    for argument in cx.call_arguments(operation) {
        inputs.push(frozen_or_constant(cx, operation, argument, &ty));
    }
    let predicate = match kind.as_str() {
        "smin" => Predicate::Slt,
        "smax" => Predicate::Sgt,
        "umin" => Predicate::Ult,
        _ => Predicate::Ugt,
    };
    let LlvmType::Vector { count, .. } = &ty else {
        panic!("a vector")
    };
    let mask = LlvmType::Vector {
        count: *count,
        scalable: false,
        element: Box::new(LlvmType::Integer(1)),
    };
    let block = cx.block_of(operation);
    let condition = cx.build_value(
        block,
        GenericOp::Icmp,
        &mask,
        &inputs,
        crate::mir::generic::Compare::new(predicate),
    );
    cx.build_value(
        cx.block_of(operation),
        GenericOp::Select,
        &ty,
        &[condition, inputs[0], inputs[1]],
        Select::new(),
    )
}

/// An integer reduction of a power of two lanes as a tree of halves, as LLVM's
/// `getShuffleReduction()` builds it: the upper half shuffled onto the lower one and combined with
/// the reduction's operation, until lane 0 holds the result. A vector type that the policy splits
/// is first taken apart into its halves.
fn shuffle_reduction(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> ValueId {
    use crate::mir::generic::Fields;
    let name = cx.callee_name(operation).unwrap_or_default();
    let kind = name.split('.').nth(3).unwrap_or("").to_string();
    let vector = cx.call_arguments(operation)[0];
    let mut ty = cx.value_type(vector);
    let LlvmType::Vector { count, element, .. } = ty.clone() else {
        panic!("a vector")
    };
    let mut lanes = count;
    let policy = X86VectorPolicy::default();
    let vector_type = |count: u64| LlvmType::Vector {
        count,
        scalable: false,
        element: element.clone(),
    };
    let block = cx.block_of(operation);
    let mut value = vector;
    let mut width = lanes;
    while width > 1 {
        width /= 2;
        let upper;
        if width == lanes / 2 && policy.type_action(&ty) == TypeAction::Split {
            let half = vector_type(width);
            let mut halves = Vec::new();
            for start in [0, width] {
                let indices: Vec<String> =
                    (0..width).map(|i| format!("i32 {}", start + i)).collect();
                let mask = Const::Text(
                    LlvmType::Vector {
                        count: width,
                        scalable: false,
                        element: Box::new(LlvmType::Integer(32)),
                    },
                    format!("<{}>", indices.join(", ")),
                );
                let poison = build_poison(cx.context, cx.function, &ty);
                let mask = build_constant(cx.context, cx.function, &mask);
                halves.push(cx.build_value(
                    block,
                    GenericOp::ShuffleVector,
                    &half,
                    &[value, poison, mask],
                    Plain,
                ));
            }
            value = halves[0];
            upper = halves[1];
            ty = half;
            lanes = width;
        } else {
            let indices: Vec<String> = (0..lanes)
                .map(|i| {
                    if i < width {
                        format!("i32 {}", width + i)
                    } else {
                        "i32 undef".to_string()
                    }
                })
                .collect();
            let mask = Const::Text(
                LlvmType::Vector {
                    count: lanes,
                    scalable: false,
                    element: Box::new(LlvmType::Integer(32)),
                },
                format!("<{}>", indices.join(", ")),
            );
            let poison = build_poison(cx.context, cx.function, &ty);
            let mask = build_constant(cx.context, cx.function, &mask);
            upper = cx.build_value(
                block,
                GenericOp::ShuffleVector,
                &ty,
                &[value, poison, mask],
                Plain,
            );
        }
        if ["smax", "smin", "umax", "umin"].contains(&kind.as_str()) {
            let LlvmType::Integer(bits) = *element else {
                panic!("integer lanes")
            };
            let function_type = LlvmType::Function {
                result: Box::new(ty.clone()),
                parameters: vec![ty.clone(), ty.clone()],
                variadic: false,
            };
            let callee = format!("llvm.{kind}.v{lanes}i{bits}");
            cx.declare_function(&callee, &function_type);
            let mut fields = Fields::new().function_type(&function_type).num_arguments(2);
            // The callee's address, a definition nothing reads.
            build_constant(
                cx.context,
                cx.function,
                &Const::Global(LlvmType::Pointer { address_space: 0 }, callee.clone()),
            );
            fields.set("callee_name", callee);
            let properties = build_call_properties(GenericOp::BuiltinCall, fields, None)
                .expect("a builtin call");
            let call = build(
                cx.context,
                block,
                GenericOp::BuiltinCall,
                &[value, upper],
                properties,
            );
            value = cx.context.add_result(call, (&ty).result_type());
        } else {
            let op = match kind.as_str() {
                "add" => GenericOp::Add,
                "mul" => GenericOp::Mul,
                "and" => GenericOp::And,
                "or" => GenericOp::Or,
                _ => GenericOp::Xor,
            };
            value = cx.build_value(block, op, &ty, &[value, upper], BinOp::new());
        }
    }
    let index = build_iconst(cx.context, cx.function, LlvmType::Integer(64), 0);
    cx.build_value(
        block,
        GenericOp::ExtractElement,
        &*element,
        &[value, index],
        Plain,
    )
}

/// Replace the operations the policy expands by other vector operations; whether there were any.
/// Reductions go first, as their trees are made of the min/max that the second walk may expand,
/// along with abs. (The saturating arithmetic the policy expands is not ported.)
fn expand_vector_operations(cx: &mut RewriteContext<'_, ()>, features: &Features) -> bool {
    let mut changed = false;
    let all = |cx: &RewriteContext<'_, ()>| -> Vec<OperationId> {
        cx.blocks()
            .into_iter()
            .flat_map(|b| cx.context.block(b).operations().to_vec())
            .collect()
    };
    // Expansion does not choose pieces.
    let policy = X86VectorLegalization::new(features, X86VectorPolicy::default());
    changed |= super::vector_saturation::form_saturating_arithmetic(cx, &policy);
    for operation in all(cx) {
        if cx.context.is_live(operation)
            && cx
                .callee_name(operation)
                .is_some_and(|n| n.starts_with("llvm.vector.reduce."))
            && shuffle_reduction_expands(cx, operation, features)
        {
            let replacement = shuffle_reduction(cx, operation);
            replace_pure(cx.context, operation, replacement);
            changed = true;
        }
    }
    for operation in all(cx) {
        if cx.context.is_live(operation)
            && super::vector_actions::saturating_kind(cx, operation).is_some()
            && policy.expanded_saturation(cx, operation)
        {
            let replacement =
                super::vector_saturation::expand_saturating_arithmetic(cx, operation, &policy);
            replace_pure(cx.context, operation, replacement);
            changed = true;
        }
    }
    for operation in all(cx) {
        if !cx.context.is_live(operation)
            || cx.context.opcode(operation) != GenericOp::BuiltinCall.id()
        {
            continue;
        }
        let name = cx.callee_name(operation).unwrap_or_default();
        let vector_result = cx
            .context
            .operation(operation)
            .results()
            .first()
            .is_some_and(|&r| {
                cx.context.value(r).ty != crate::mir::Type::State
                    && matches!(cx.value_type(r), LlvmType::Vector { .. })
            });
        let is_minmax =
            ["smin", "smax", "umin", "umax"].contains(&name.split('.').nth(1).unwrap_or(""));
        if is_minmax && vector_result && minmax_expands(cx, operation, features) {
            let replacement = compare_select_minmax(cx, operation);
            replace_pure(cx.context, operation, replacement);
            changed = true;
        } else if name.starts_with("llvm.abs.")
            && vector_result
            && abs_expands(cx, operation, features)
        {
            let replacement = shift_abs(cx, operation);
            replace_pure(cx.context, operation, replacement);
            changed = true;
        }
    }
    changed
}

/// Conversions between byte or word lanes and floating lanes through dword lanes, which
/// `cvtdq2ps`/`cvtdq2pd` and `cvttps2dq`/`cvttpd2dq` convert, as LLVM's type legalization promotes
/// them: `sitofp` of the sign extension, `uitofp` as `sitofp` of the zero extension, and
/// `fptosi`/`fptoui` as `fptosi` to dwords and a truncation.
fn convert_through_dwords(cx: &mut RewriteContext<'_, ()>) {
    for block in cx.blocks() {
        for operation in cx.context.block(block).operations().to_vec() {
            let Some(name) = GenericOp::from_id(cx.context.opcode(operation)) else {
                continue;
            };
            if !matches!(
                name,
                GenericOp::Sitofp | GenericOp::Uitofp | GenericOp::Fptosi | GenericOp::Fptoui
            ) {
                continue;
            }
            let input = matchers::data_inputs(cx.context, operation)[0];
            let (source, ty) = (cx.value_type(input), cx.value_type(cx.result(operation)));
            let (LlvmType::Vector { .. }, LlvmType::Vector { count, .. }) = (&source, &ty) else {
                continue;
            };
            let integer = if matches!(name, GenericOp::Sitofp | GenericOp::Uitofp) {
                &source
            } else {
                &ty
            };
            let LlvmType::Vector { element, .. } = integer else {
                continue;
            };
            if !matches!(**element, LlvmType::Integer(8 | 16)) {
                continue;
            }
            let dwords = LlvmType::Vector {
                count: *count,
                scalable: false,
                element: Box::new(LlvmType::Integer(32)),
            };
            let replacement = if matches!(name, GenericOp::Sitofp | GenericOp::Uitofp) {
                let extension = if name == GenericOp::Sitofp {
                    GenericOp::Sext
                } else {
                    GenericOp::Zext
                };
                let block = cx.block_of(operation);
                let extension = cx.build_value(block, extension, &dwords, &[input], Cast::new());
                cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Sitofp,
                    &ty,
                    &[extension],
                    Cast::new(),
                )
            } else {
                let converted = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Fptosi,
                    &dwords,
                    &[input],
                    Cast::new(),
                );
                cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Trunc,
                    &ty,
                    &[converted],
                    Cast::new(),
                )
            };
            replace_pure(cx.context, operation, replacement);
        }
    }
}

/// Split integer vector casts whose chunks would be narrower than 32 bits into casts of half or
/// double the lane width: `trunc <8 x i64>` to `<8 x i8>` works on chunks of two lanes, `<2 x i8>`,
/// which no register holds; through `i32` and `i16` each step's chunk is legal.
fn step_casts(cx: &mut RewriteContext<'_, ()>, features: &Features) {
    let policy = X86VectorPolicy::default();
    let mut pending: Vec<OperationId> = cx
        .blocks()
        .into_iter()
        .flat_map(|b| cx.context.block(b).operations().to_vec())
        .collect();
    while let Some(operation) = pending.pop() {
        let Some(name) = GenericOp::from_id(cx.context.opcode(operation)) else {
            continue;
        };
        if !matches!(name, GenericOp::Trunc | GenericOp::Zext | GenericOp::Sext) {
            continue;
        }
        let input = matchers::data_inputs(cx.context, operation)[0];
        let (source, ty) = (cx.value_type(input), cx.value_type(cx.result(operation)));
        let (
            LlvmType::Vector { element: from, .. },
            LlvmType::Vector {
                count, element: to, ..
            },
        ) = (&source, &ty)
        else {
            continue;
        };
        let (LlvmType::Integer(from_bits), LlvmType::Integer(to_bits)) = (&**from, &**to) else {
            continue;
        };
        if ![8, 16, 32, 64].contains(from_bits) || ![8, 16, 32, 64].contains(to_bits) {
            continue;
        }
        let actions = [policy.type_action(&source), policy.type_action(&ty)];
        if actions.contains(&TypeAction::Scalarize)
            || (actions.contains(&TypeAction::Widen)
                && (name == GenericOp::Trunc
                    || matchers::matches(cx.context, input, &[GenericOp::Load])
                    || features.contains(FeatureSSE41)))
        {
            // Padded pieces: such a truncation goes lane by lane, as does an extension of a load;
            // another extension takes its chunks in the register.
            continue;
        }
        let (narrow, wide) = (*from_bits.min(to_bits), *from_bits.max(to_bits));
        let lanes = policy.chunk_lanes(&[source.clone(), ty.clone()]);
        if wide < 4 * narrow || u64::from(narrow) * lanes.min(*count) >= 32 {
            continue;
        }
        // One step of a factor two from the source, then the rest.
        let step = if name == GenericOp::Trunc {
            from_bits / 2
        } else {
            from_bits * 2
        };
        let middle_type = LlvmType::Vector {
            count: *count,
            scalable: false,
            element: Box::new(LlvmType::Integer(step)),
        };
        let block = cx.block_of(operation);
        let crate::mir::generic::GenericProps::Cast(record) =
            matchers::generic(cx.context, operation)
        else {
            unreachable!("a cast's record")
        };
        let properties = Cast {
            flags: crate::mir::generic::Flags(0),
            ..record.clone()
        };
        let middle = build(cx.context, block, name, &[input], properties);
        let result = cx.context.add_result(middle, (&middle_type).result_type());
        let slot = cx.context.operation(operation).operands()[0];
        cx.context.set_operand(slot, Some(result));
        pending.push(operation);
        pending.push(middle);
    }
}

/// The 256-bit `movmsk` for each 128-bit one, its vector type, and the lanes of the 128-bit operand.
fn wide_movmsk(name: &str) -> Option<(&'static str, LlvmType, u64)> {
    let vector = |count, element| LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(element),
    };
    match name {
        "llvm.x86.sse2.pmovmskb.128" => Some((
            "llvm.x86.avx2.pmovmskb",
            vector(32, LlvmType::Integer(8)),
            16,
        )),
        "llvm.x86.sse.movmsk.ps" => {
            Some(("llvm.x86.avx.movmsk.ps.256", vector(8, LlvmType::Float), 4))
        }
        "llvm.x86.sse2.movmsk.pd" => {
            Some(("llvm.x86.avx.movmsk.pd.256", vector(4, LlvmType::Double), 2))
        }
        _ => None,
    }
}

/// `value` without the shuffles that leave every lane of their first input in place, which
/// legalization leaves between pieces.
fn through_identities(cx: &RewriteContext<'_, ()>, mut value: ValueId) -> ValueId {
    while matchers::matches(cx.context, value, &[GenericOp::ShuffleVector]) {
        let source = matchers::data_inputs(
            cx.context,
            matchers::defining_op(cx.context, value).unwrap(),
        )[0];
        let ty = cx.value_type(value);
        let lanes = match &ty {
            LlvmType::Vector { count, .. } => *count as usize,
            _ => break,
        };
        let identity: Vec<Option<usize>> = (0..lanes).map(Some).collect();
        if cx.value_type(source) != ty
            || matchers::vector_mask(cx.context, value).as_ref() != Some(&identity)
        {
            break;
        }
        value = source;
    }
    value
}

/// The 256-bit vector whose halves `low` and `high << lanes` take the `movmsk` of, the name of its
/// 256-bit `movmsk` and the type that takes.
fn movmsk_pair(
    cx: &RewriteContext<'_, ()>,
    low: ValueId,
    high: ValueId,
) -> Option<(ValueId, &'static str, LlvmType)> {
    let shift = matchers::defining_op(cx.context, high)?;
    if cx.context.opcode(shift) != GenericOp::Shl.id() || cx.context.value(high).uses().len() != 1 {
        return None;
    }
    let shift_inputs = matchers::data_inputs(cx.context, shift);
    let (high, amount) = (shift_inputs[0], shift_inputs[1]);
    let mut halves = Vec::new();
    for value in [low, high] {
        let call = matchers::defining_op(cx.context, value)?;
        if cx.context.opcode(call) != GenericOp::BuiltinCall.id()
            || cx.context.value(value).uses().len() != 1
        {
            return None;
        }
        let name = cx.callee_name(call).unwrap_or_default();
        let arguments = cx.call_arguments(call);
        // Only a 128-bit movmsk, not another call with an `or` and a shift around it.
        if wide_movmsk(&name).is_none() || arguments.len() != 1 {
            return None;
        }
        let mut argument = arguments[0];
        if matchers::matches(cx.context, argument, &[GenericOp::Bitcast]) {
            argument = matchers::data_inputs(
                cx.context,
                matchers::defining_op(cx.context, argument).unwrap(),
            )[0];
        }
        argument = through_identities(cx, argument);
        if !matchers::matches(cx.context, argument, &[GenericOp::ShuffleVector]) {
            return None;
        }
        let shuffle = matchers::defining_op(cx.context, argument).unwrap();
        halves.push((
            name,
            matchers::data_inputs(cx.context, shuffle)[0],
            matchers::vector_mask(cx.context, argument),
        ));
    }
    let (name, vector_value, low_mask) = halves[0].clone();
    let (high_name, high_vector, high_mask) = halves[1].clone();
    let ty = cx.value_type(vector_value);
    let (wide_name, wide_type, amount_lanes) = wide_movmsk(&name)?;
    let LlvmType::Vector { count, .. } = &ty else {
        return None;
    };
    if high_name != name
        || high_vector != vector_value
        || u64::from(super::vector_policy::element_bits(&ty)) * count != 256
    {
        return None;
    }
    let lanes = (*count / 2) as usize;
    let low_expected: Vec<Option<usize>> = (0..lanes).map(Some).collect();
    let high_expected: Vec<Option<usize>> = (lanes..2 * lanes).map(Some).collect();
    if low_mask.as_ref() != Some(&low_expected)
        || high_mask.as_ref() != Some(&high_expected)
        || matchers::int_constant(cx.context, amount) != Some(&BigInt::from(amount_lanes))
    {
        return None;
    }
    Some((vector_value, wide_name, wide_type))
}

/// Make `movmsk(lo) | movmsk(hi) << lanes` of the two halves of a vector that stayed 256 bits one
/// `vmovmskps` and the like of the whole YMM register.
fn join_movmsk_pair(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let inputs = matchers::data_inputs(cx.context, operation);
    if inputs.len() != 2 {
        return false;
    }
    let Some((mut vector, name, ty)) = movmsk_pair(cx, inputs[0], inputs[1]) else {
        return false;
    };
    if cx.value_type(vector) != ty {
        let cast = cx.build_value(
            cx.block_of(operation),
            GenericOp::Bitcast,
            &ty,
            &[vector],
            Cast::new(),
        );
        vector = cast;
    }
    let result_type = LlvmType::Integer(32);
    let function_type = LlvmType::Function {
        result: Box::new(result_type.clone()),
        parameters: vec![ty.clone()],
        variadic: false,
    };
    cx.declare_function(name, &function_type);
    build_constant(
        cx.context,
        cx.function,
        &Const::Global(LlvmType::Pointer { address_space: 0 }, name.to_string()),
    );
    let mut fields = Fields::new().function_type(&function_type).num_arguments(1);
    fields.set("callee_name", name.to_string());
    fields.set(
        "attributes",
        crate::isel::call_state::unordered_attributes(),
    );
    let properties =
        build_call_properties(GenericOp::BuiltinCall, fields, None).expect("a builtin call");
    let block = cx.block_of(operation);
    let call = build(
        cx.context,
        block,
        GenericOp::BuiltinCall,
        &[vector],
        properties,
    );
    let result = cx.context.add_result(call, (&result_type).result_type());
    replace_pure(cx.context, operation, result);
    true
}

fn rule_join_movmsk_pairs() -> RewriteRule<()> {
    RewriteRule::new("R_JOIN_MOVMSK_PAIRS", join_movmsk_pair).on_operations(&[GenericOp::Or])
}

fn is_mask_vector(cx: &RewriteContext<'_, ()>, value: ValueId) -> bool {
    cx.context.value(value).ty != crate::mir::Type::State
        && matches!(cx.value_type(value), LlvmType::Vector { element, .. } if *element == LlvmType::Integer(1))
}

/// Keep a mask scalar only when all its readers feed operations that unroll and read no mask. A
/// select or extension with only such users costs less lane by lane, as the select for a
/// `cttz.elts` of more than 32 lanes does. Another reader, such as a bitcast testing whether any
/// lane matches, needs the packed compare even when the first-set-lane reader is cold. A
/// packed-capable compare is not a lane-only reader: its result mask has not been promoted yet, so
/// `rejects()` alone would mistake the pending mask legalization for forced unrolling.
fn lane_bound_masks(
    cx: &RewriteContext<'_, ()>,
    vectors: &X86VectorLegalization,
) -> HashSet<ValueId> {
    let zmm = vectors.allow_zmm.then(|| X86VectorLegalization {
        allow_zmm: vectors.allow_zmm,
        ..X86VectorLegalization::new(&vectors.features, X86VectorPolicy::ZMM)
    });
    let mut excluded: Vec<ValueId> = Vec::new();
    let mut lane_bound: HashSet<OperationId> = HashSet::default();
    for block in cx.blocks() {
        for &operation in cx.context.block(block).operations() {
            // The masks of target-legal masked loads stay: scalarizing their data users does not
            // need a branch per lane for the load itself.
            if crate::isel::masked_memory::masked_kind(cx, operation)
                == Some(crate::isel::masked_memory::MaskedKind::Load)
            {
                continue;
            }
            let masks: Vec<ValueId> = matchers::data_inputs(cx.context, operation)
                .into_iter()
                .filter(|&v| is_mask_vector(cx, v))
                .collect();
            let results: Vec<ValueId> = cx
                .context
                .operation(operation)
                .results()
                .iter()
                .copied()
                .filter(|&r| cx.context.value(r).ty != crate::mir::Type::State)
                .collect();
            if masks.is_empty()
                || results.is_empty()
                || results.iter().any(|&r| is_mask_vector(cx, r))
            {
                continue;
            }
            let uses: Vec<_> = results
                .iter()
                .flat_map(|&r| cx.context.value(r).uses().to_vec())
                .collect();
            let readers: Vec<OperationId> = uses
                .iter()
                .filter_map(|&u| match cx.context.operand(u).owner {
                    crate::ir::OperandOwner::Operation(o) => Some(o),
                    _ => None,
                })
                .collect();
            if !readers.is_empty()
                && readers.len() == uses.len()
                && readers.iter().all(|&reader| {
                    !(matchers::data_inputs(cx.context, reader)
                        .iter()
                        .any(|&v| is_mask_vector(cx, v))
                        || [GenericOp::Icmp.id(), GenericOp::Fcmp.id()]
                            .contains(&cx.context.opcode(reader))
                            && super::vector_masks::compare_width(cx, &vectors.features, reader)
                                .is_some())
                        && crate::isel::vector_legalize::rejects(vectors, cx, reader)
                        && !zmm.as_ref().is_some_and(|zmm| {
                            super::vector_zmm::widest_bits(cx, reader) >= 512
                                && super::vector_zmm::zmm_operation(cx, reader, &vectors.features)
                                && !crate::isel::vector_legalize::rejects(zmm, cx, reader)
                        })
                })
            {
                lane_bound.insert(operation);
                excluded.extend(masks);
            }
        }
    }
    excluded
        .into_iter()
        .filter(|&mask| {
            cx.context.value(mask).uses().iter().all(|&u| {
                matches!(cx.context.operand(u).owner, crate::ir::OperandOwner::Operation(o) if lane_bound.contains(&o))
            })
        })
        .collect()
}

/// Whether `low | high << lanes` joins the `movmsk`s of two halves of one 256-bit vector.
pub fn movmsk_pair_exists(cx: &RewriteContext<'_, ()>, low: ValueId, high: ValueId) -> bool {
    movmsk_pair(cx, low, high).is_some()
}

/// Target intrinsics stay as they are, on legal vector types only: as in LLVM, there is no rule
/// to take one apart, and their signatures use only types that are legal where the features they
/// need are (Python's `_check_target_intrinsics`).
fn check_target_intrinsics(
    cx: &RewriteContext<'_, ()>,
    policy: &X86VectorLegalization,
    component: &[OperationId],
) -> Result<(), String> {
    for &operation in component {
        if cx.context.opcode(operation) != GenericOp::BuiltinCall.id() {
            continue;
        }
        let name = cx.callee_name(operation).unwrap_or_default();
        if !policy.target_intrinsic(&name) {
            continue;
        }
        let results = cx.context.operation(operation).results().to_vec();
        for value in results.into_iter().chain(cx.call_arguments(operation)) {
            if cx.context.value(value).ty == crate::mir::Type::State {
                continue;
            }
            let ty = cx.value_type(value);
            let LlvmType::Vector { scalable, .. } = &ty else {
                continue;
            };
            if *scalable || policy.type_action(&ty) != TypeAction::Legal {
                return Err(format!("Target intrinsic {name} takes illegal type {ty}"));
            }
        }
    }
    Ok(())
}
