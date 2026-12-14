//! Cut a connected vector graph into parts that legalize on their own (Python's
//! `isel/vector_cuts.py`).
//!
//! Vector legalization gives every vector of a graph the same pieces. A graph whose pieces something
//! decides, a target intrinsic of 512 bits or a vector argument in a wide register, can hold
//! operations without a form at that width. `cut_graph()` takes those out into graphs of their own:
//! each value that crosses is taken apart on one side and put together on the other. With pieces of
//! 512 bits on one side and 256 on the other,
//!
//! ```text
//!     %b = g.shl <64 x i8> %a, %n          // no 512-bit form
//!     %c = g.builtin_call @target(%b)      // only a 512-bit form
//! ```
//!
//! becomes
//!
//! ```text
//!     %a.lo = g.shufflevector %a, poison, <0, ..., 31>       // bridge
//!     %a.hi = g.shufflevector %a, poison, <32, ..., 63>      // bridge
//!     %a.n = g.shufflevector %a.lo, %a.hi, <0, ..., 63>
//!     %b.n = g.shl <64 x i8> %a.n, %n
//!     %b.lo = g.shufflevector %b.n, poison, <0, ..., 31>
//!     %b.hi = g.shufflevector %b.n, poison, <32, ..., 63>
//!     %b = g.shufflevector %b.lo, %b.hi, <0, ..., 63>        // bridge
//!     %c = g.builtin_call @target(%b)
//! ```
//!
//! The bridges read and make vectors that are legal on both sides. They belong to no graph:
//! `vector_components()` leaves them out, so that nothing joins the two sides, and legalization
//! leaves them as they are. `%a.n`, `%b.n` and the shuffles that make or read them are ordinary
//! operations of the narrow graph, which legalization resolves to the halves. Masks of `i1` lanes
//! and vectors that only go lane by lane have no pieces to cross in: the caller keeps what they
//! join on one side.
use super::generic_build::{Const, build_constant, build_poison, build_values};
use super::rewrite::{RewriteContext, matchers};
use super::vector_components::shared_vector;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::mir::generic::Plain;
use crate::mir::{GenericOp, LlvmType};

/// The legal pieces of a vector type on one side of a cut.
pub type Pieces<'a> = &'a dyn Fn(&LlvmType) -> Vec<LlvmType>;

/// The `bridges` between the graphs, the operations that belong to none.
#[derive(Clone, Debug, Default)]
pub struct GraphCuts {
    pub bridges: HashSet<OperationId>,
}

fn lanes_of(ty: &LlvmType) -> u64 {
    let LlvmType::Vector { count, .. } = ty else {
        panic!("a vector type")
    };
    *count
}

/// `shufflevector` of `lanes` from `first` and `second`, one of `bridges` unless it belongs to the
/// graph on one side.
fn shuffle<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    first: ValueId,
    second: Option<ValueId>,
    lanes: impl IntoIterator<Item = Option<u64>>,
    bridges: Option<&mut HashSet<OperationId>>,
) -> ValueId {
    let ty = cx.value_type(first);
    let LlvmType::Vector { element, .. } = &ty else {
        panic!("a vector type")
    };
    let mask: Vec<String> = lanes
        .into_iter()
        .map(|lane| lane.map_or("i32 poison".into(), |lane| format!("i32 {lane}")))
        .collect();
    let vector = |element: LlvmType| LlvmType::Vector {
        count: mask.len() as u64,
        scalable: false,
        element: Box::new(element),
    };
    let result_type = vector((**element).clone());
    let second = second.unwrap_or_else(|| build_poison(cx.context, cx.function, &ty));
    let mask = build_constant(
        cx.context,
        cx.function,
        &Const::Text(
            vector(LlvmType::Integer(32)),
            format!("<{}>", mask.join(", ")),
        ),
    );
    // Not `build_value()`, which makes nothing of a shuffle that leaves the lanes in place: the two
    // sides would share the vector again.
    let result = build_values(
        cx.context,
        block,
        GenericOp::ShuffleVector,
        [&result_type],
        &[first, second, mask],
        Plain,
    )[0];
    if let Some(bridges) = bridges {
        bridges.insert(matchers::defining_op(cx.context, result).expect("the shuffle"));
    }
    result
}

/// `value` as vectors of the types `parts`, the lanes it does not have undefined.
fn take_apart<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    value: ValueId,
    parts: &[LlvmType],
    mut bridges: Option<&mut HashSet<OperationId>>,
) -> Vec<ValueId> {
    let ty = cx.value_type(value);
    if *parts == [ty.clone()] {
        return vec![value];
    }
    let count = lanes_of(&ty);
    let mut result = Vec::new();
    let mut start = 0;
    for part in parts {
        let lanes = start..start + lanes_of(part);
        start = lanes.end;
        result.push(shuffle(
            cx,
            block,
            value,
            None,
            lanes.map(|i| (i < count).then_some(i)),
            bridges.as_deref_mut(),
        ));
    }
    result
}

/// The vector of `ty` whose lanes are those of `parts` in order, without the padding of the last
/// one: pairs joined until one is left.
fn put_together<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    parts: Vec<ValueId>,
    ty: &LlvmType,
    mut bridges: Option<&mut HashSet<OperationId>>,
) -> ValueId {
    let widest = parts
        .iter()
        .map(|&part| lanes_of(&cx.value_type(part)))
        .max()
        .expect("a part");
    let mut level = parts;
    for part in &mut level {
        let count = lanes_of(&cx.value_type(*part));
        if count != widest {
            *part = shuffle(
                cx,
                block,
                *part,
                None,
                (0..widest).map(|i| (i < count).then_some(i)),
                bridges.as_deref_mut(),
            );
        }
    }
    while level.len() > 1 {
        let count = lanes_of(&cx.value_type(level[0]));
        level = level
            .chunks(2)
            .map(|pair| {
                let known = count * pair.len() as u64;
                shuffle(
                    cx,
                    block,
                    pair[0],
                    pair.get(1).copied(),
                    (0..2 * count).map(|lane| (lane < known).then_some(lane)),
                    bridges.as_deref_mut(),
                )
            })
            .collect();
    }
    if lanes_of(&cx.value_type(level[0])) != lanes_of(ty) {
        return shuffle(
            cx,
            block,
            level[0],
            None,
            (0..lanes_of(ty)).map(Some),
            bridges,
        );
    }
    level[0]
}

/// A copy of `value` for the other side, made in `block`: from the wide graph into the narrow one,
/// or `up` from the narrow one into the wide.
fn cross<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    value: ValueId,
    (wide, narrow): (Pieces, Pieces),
    cuts: &mut GraphCuts,
    up: bool,
) -> ValueId {
    let ty = cx.value_type(value);
    let wide_types = wide(&ty);
    let narrow_types: Vec<Vec<LlvmType>> = wide_types.iter().map(narrow).collect();
    if !up {
        let mut parts = Vec::new();
        let taken = take_apart(cx, block, value, &wide_types, None);
        for (part, pieces) in taken.into_iter().zip(narrow_types) {
            let part_type = cx.value_type(part);
            if pieces[..] == [part_type.clone()] {
                // Legal on both sides: the same lanes, as another value.
                parts.push(shuffle(
                    cx,
                    block,
                    part,
                    None,
                    (0..lanes_of(&part_type)).map(Some),
                    Some(&mut cuts.bridges),
                ));
            } else {
                parts.extend(take_apart(
                    cx,
                    block,
                    part,
                    &pieces,
                    Some(&mut cuts.bridges),
                ));
            }
        }
        return put_together(cx, block, parts, &ty, None);
    }
    let pieces = narrow_types.concat();
    let mut taken = take_apart(cx, block, value, &pieces, None).into_iter();
    let mut joined = Vec::new();
    for (part, made) in wide_types.iter().zip(&narrow_types) {
        let own: Vec<ValueId> = taken.by_ref().take(made.len()).collect();
        joined.push(if let [only] = own[..] {
            shuffle(
                cx,
                block,
                only,
                None,
                (0..lanes_of(part)).map(Some),
                Some(&mut cuts.bridges),
            )
        } else {
            put_together(cx, block, own, part, Some(&mut cuts.bridges))
        });
    }
    put_together(cx, block, joined, &ty, None)
}

/// Take `group`, operations of one graph in function order, out of it: the graph keeps the pieces
/// `wide`, the group may take the pieces `narrow` or wider ones. No `i1` vector or other value
/// without pieces may cross between them.
pub fn cut_graph<X>(
    cx: &mut RewriteContext<'_, X>,
    group: &[OperationId],
    wide: Pieces,
    narrow: Pieces,
    cuts: &mut GraphCuts,
) {
    let members: HashSet<OperationId> = group.iter().copied().collect();
    let mut narrowed: HashMap<(ValueId, BlockId), ValueId> = HashMap::default();
    for &operation in group {
        let block = cx.block_of(operation);
        for operand in cx.context.operation(operation).operands().to_vec() {
            let Some(value) = cx.context.operand(operand).value else {
                continue;
            };
            if !shared_vector(cx, value)
                || matchers::defining_op(cx.context, value).is_some_and(|o| members.contains(&o))
            {
                continue;
            }
            let made = match narrowed.get(&(value, block)) {
                Some(&made) => made,
                None => {
                    let made = cross(cx, block, value, (wide, narrow), cuts, false);
                    narrowed.insert((value, block), made);
                    made
                }
            };
            cx.context.set_operand(operand, Some(made));
        }
    }
    for &operation in group {
        let block = cx.block_of(operation);
        for result in cx.context.operation(operation).results().to_vec() {
            if !shared_vector(cx, result) {
                continue;
            }
            let outside: Vec<_> = cx
                .context
                .value(result)
                .uses()
                .iter()
                .copied()
                .filter(|&use_| match cx.context.operand(use_).owner {
                    OperandOwner::Operation(user) => !members.contains(&user),
                    _ => true,
                })
                .collect();
            if outside.is_empty() {
                continue;
            }
            let widened = cross(cx, block, result, (wide, narrow), cuts, true);
            for use_ in outside {
                cx.context.set_operand(use_, Some(widened));
            }
        }
    }
}
