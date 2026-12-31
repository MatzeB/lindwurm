//! Placement of stack objects and colors.
use crate::hash::HashMap;
use crate::mir::{Context, MIFunction};
use crate::regalloc::stack_coloring::Coloring;
use crate::regalloc::support::bounded_weight;
use crate::x86::access::block_of;
use crate::x86::stack_ssa::StackReference;

/// How an operation refers to a stack object.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(crate) enum Reference {
    Access,
    Start,
    End,
    Address,
    Malformed,
}

pub(crate) fn align_up(value: i64, alignment: i64) -> i64 {
    (value + alignment - 1) & !(alignment - 1)
}

/// The lowest offset in `holes` that fits `size` bytes at `alignment`, taken out of them, or None.
pub(crate) fn take_hole(holes: &mut Vec<(i64, i64)>, size: i64, alignment: i64) -> Option<i64> {
    for index in 0..holes.len() {
        let (start, end) = holes[index];
        let offset = align_up(start, alignment);
        if offset + size > end {
            continue;
        }
        let rest: Vec<(i64, i64)> = [(start, offset), (offset + size, end)]
            .into_iter()
            .filter(|hole| hole.0 < hole.1)
            .collect();
        holes.splice(index..index + 1, rest);
        return Some(offset);
    }
    None
}

/// What gets an offset of its own: a stack color, shared by its members, or an uncolored object.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub(crate) enum Unit {
    Color(usize),
    Object(usize),
}

/// `units` in allocation order, starting at the bottom of the frame: the most frequently accessed
/// bytes first, nearest the stack pointer, so that their accesses get 8-bit displacements, or
/// last, nearest the frame pointer, when `from_top` says that stack objects are addressed from it.
/// Accesses count with the frequency of their block. Ties keep the order of `units`, first
/// reference first.
pub(crate) fn by_density(
    cx: &Context,
    function: &MIFunction,
    references: &[StackReference],
    units: Vec<Unit>,
    colors: &Coloring,
    from_top: bool,
    analysis: &mut crate::mir::analyses::Manager<'_>,
) -> Vec<Unit> {
    if units.len() < 2 {
        return units;
    }
    let frequencies = analysis.get_analysis((cx, function), crate::mir::analyses::frequencies);
    let position: HashMap<Unit, usize> = units.iter().enumerate().map(|(i, &u)| (u, i)).collect();
    let mut weights = vec![0.0f64; units.len()];
    for reference in references {
        let unit = match colors.of.get(&reference.slot) {
            Some(&color) => Unit::Color(color),
            None => Unit::Object(reference.slot),
        };
        if let Some(&i) = position.get(&unit) {
            weights[i] += bounded_weight(&frequencies, block_of(cx, reference.operation));
        }
    }
    let sign = if from_top { 1.0 } else { -1.0 };
    let size = |unit: Unit| match unit {
        Unit::Color(c) => colors.colors[c].size_bytes,
        Unit::Object(o) => function.stack_objects[o].size_bytes,
    };
    let keys: Vec<f64> = units
        .iter()
        .enumerate()
        .map(|(i, &u)| sign * weights[i] / (size(u).max(1) as f64))
        .collect();
    let mut order: Vec<usize> = (0..units.len()).collect();
    order.sort_by(|&a, &b| {
        keys[a]
            .partial_cmp(&keys[b])
            .expect("finite weights")
            .then(a.cmp(&b))
    });
    order.into_iter().map(|i| units[i]).collect()
}
