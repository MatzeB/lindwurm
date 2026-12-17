//! Keep scalar expressions in lanes until target lowering. A bitcast that
//! regroups address bits needs operations before vector legalization.
use super::generic_build::{ResultType, build_constant_of, build_iconst, build_undef};
use super::generic_rewrite::{GepIndex, decompose_indices};
use super::rewrite::{RewriteContext, builder::replace_pure, matchers, module_layout};
use super::simplify::constant::{C, Const, ConstExpr, ExprOpcode as Op};
use super::simplify::context::{mask, signed};
use crate::ir::{BlockId, ValueId};
use crate::llvm_ir::DataLayout;
use crate::mir::{
    DataValue, GenericOp as G, LlvmType as Ty, Module,
    generic::{Cast, GenericProps, Indices, Plain},
};
use num_bigint::BigInt;
use num_traits::{ToPrimitive, Zero};
use std::rc::Rc;

pub fn expand_vector_constants(module: &mut Module, function: usize) -> bool {
    let mir = &module.functions[function];
    let cx = &mut module.contexts[function];
    // Inspect each definition once. Only expressions with a vector in
    // their spelling can change. Ordinary numeric vectors need no parsing.
    let mut candidates = Vec::new();
    for &block in mir.blocks(cx) {
        for &op in cx.block(block).operations() {
            if cx.opcode(op) != G::Constant.id() {
                continue;
            }
            let GenericProps::LlvmSource(source) = matchers::generic(cx, op) else {
                continue;
            };
            if let Some(DataValue::String(text)) = source.attributes.get("constant")
                && text.contains(&b'<')
                && text.contains(&b'(')
                && let Some(constant) = Const::parse_typed(&text.to_text())
            {
                candidates.push((block, op, constant));
            }
        }
    }
    if candidates.is_empty() {
        return false;
    }
    let layout = module_layout(&module.target, module.data.as_ref());
    let mut cx = RewriteContext::new(cx, mir, &mut module.data, ()).with_layout(layout);
    let mut changed = false;
    for (block, op, constant) in candidates {
        let simple = simplified_constant(&constant, &cx.layout);
        let result = if needs_operations(&simple) {
            build_vector_constant(&mut cx, block, &simple)
        } else if !Rc::ptr_eq(&simple, &constant) {
            materialize(&mut cx, &simple)
        } else {
            continue;
        };
        replace_pure(cx.context, op, result);
        changed = true;
    }
    changed
}

fn vector(ty: &Ty) -> bool {
    matches!(ty, Ty::Vector { .. })
}
pub fn needs_operations(c: &Const) -> bool {
    let children = match c {
        Const::Expr(e) => {
            if e.opcode != Op::GetElementPtr
                && (vector(&e.ty) || e.operands.iter().any(|v| vector(v.ty())))
            {
                return true;
            }
            &e.operands
        }
        Const::Vector { ty, lanes } => {
            if matches!(ty, Ty::Vector { element, .. } if **element == Ty::Integer(1))
                && lanes.iter().any(|v| matches!(**v, Const::Expr(_)))
            {
                return true;
            }
            lanes
        }
        Const::Struct { fields, .. } => fields,
        Const::Array { elements, .. } => elements,
        _ => return false,
    };
    children.iter().any(|v| needs_operations(v))
}

fn width(ty: &Ty, layout: &DataLayout) -> u32 {
    if let Ty::Integer(n) = ty {
        return *n;
    }
    let t = ty.to_llvm().expect("scalar type");
    layout.size_in_bits(&t.types, t.get()).expect("scalar size") as u32
}

/// Undefined bits are zero. A number depending on a symbol stays unknown.
fn constant_number(c: &Const, layout: &DataLayout) -> Option<BigInt> {
    let e = match c {
        Const::Undef { .. } | Const::Poison { .. } | Const::Null { .. } => {
            return Some(BigInt::zero());
        }
        Const::Int { ty, value } => return Some(value & mask(width(ty, layout))),
        Const::Fp { bits, .. } => return Some(BigInt::from(*bits)),
        Const::Expr(e) if !vector(&e.ty) && !e.operands.iter().any(|v| vector(v.ty())) => e,
        _ => return None,
    };
    let left = constant_number(&e.operands[0], layout)?;
    let right = || constant_number(&e.operands[1], layout);
    let value = match e.opcode {
        Op::GetElementPtr => {
            let Ty::Pointer { address_space } = e.ty else {
                return None;
            };
            let indices = e.operands[1..]
                .iter()
                .map(|index| GepIndex {
                    bits: index.ty().integer_bits().unwrap_or_default(),
                    constant: match &**index {
                        Const::Int { value, .. } => Some(value.clone()),
                        _ => None,
                    },
                })
                .collect::<Vec<_>>();
            let (bits, terms, offset) = decompose_indices(
                layout,
                address_space,
                e.source_element_type.as_ref()?,
                &indices,
            )?;
            if !terms.is_empty() {
                return None;
            }
            let low = mask(bits);
            return Some((&left & !&low) | ((left + offset) & low));
        }
        Op::Add => left + right()?,
        Op::Sub => left - right()?,
        Op::Xor => left ^ right()?,
        Op::Trunc | Op::PtrToInt | Op::PtrToAddr | Op::IntToPtr | Op::BitCast => left,
        _ => return None,
    };
    Some(value & mask(width(&e.ty, layout)))
}
fn of_number(ty: &Ty, n: &BigInt, layout: &DataLayout) -> C {
    match ty {
        Ty::Integer(bits) => Const::int(ty.clone(), signed(n, *bits)),
        Ty::Pointer { .. } if n.is_zero() => Const::null(ty.clone()),
        Ty::Pointer { .. } => {
            let bits = width(ty, layout);
            Rc::new(Const::Expr(ConstExpr {
                ty: ty.clone(),
                opcode: Op::IntToPtr,
                operands: vec![Const::int(Ty::Integer(bits), signed(n, bits))],
                nuw: false,
                nsw: false,
                source_element_type: None,
                inbounds: false,
                nusw: false,
                in_range: None,
                ptradd: false,
            }))
        }
        _ => Const::fp(ty.clone(), n.to_u128().expect("floating bits")),
    }
}
fn folded(c: C, layout: &DataLayout) -> C {
    if let Const::Expr(e) = &*c
        && let Some(n) = constant_number(&c, layout)
    {
        let result = of_number(&e.ty, &n, layout);
        if !matches!(*result, Const::Expr(_)) || !matches!(*e.operands[0], Const::Int { .. }) {
            return result;
        }
    }
    c
}
fn lane(c: &C, index: usize, layout: &DataLayout) -> C {
    let Ty::Vector { element, .. } = c.ty() else {
        return c.clone();
    };
    match &**c {
        Const::Vector { lanes, .. } => lanes[index].clone(),
        Const::Zero { .. } => of_number(element, &BigInt::zero(), layout),
        Const::Splat { lane, .. } => lane.clone(),
        Const::Expr(e) => Rc::new(Const::Expr(ConstExpr {
            ty: *element.clone(),
            operands: e
                .operands
                .iter()
                .map(|op| lane(op, index, layout))
                .collect(),
            ..e.clone()
        })),
        _ => c.undef_like(*element.clone()),
    }
}
fn lanes(c: &C, layout: &DataLayout) -> Option<Vec<C>> {
    if let Const::Expr(e) = &**c
        && (e.opcode != Op::GetElementPtr || needs_operations(c))
    {
        return None;
    }
    let Ty::Vector { count, .. } = c.ty() else {
        return None;
    };
    Some((0..*count as usize).map(|n| lane(c, n, layout)).collect())
}
fn index(c: &Const) -> Option<usize> {
    let Const::Int {
        ty: Ty::Integer(bits),
        value,
    } = c
    else {
        return None;
    };
    (value & mask(*bits)).to_usize()
}
fn make_vector(ty: &Ty, lanes: Vec<C>) -> C {
    Rc::new(Const::Vector {
        ty: ty.clone(),
        lanes,
    })
}

fn regrouped(ty: &Ty, source: &C, layout: &DataLayout) -> Option<C> {
    let mut parts = if vector(source.ty()) {
        lanes(source, layout)?
    } else {
        vec![source.clone()]
    };
    if parts.iter().all(|v| v.is_undef_or_poison()) {
        return Some(Const::undef(ty.clone()));
    }
    if !layout.little_endian() {
        parts.reverse();
    }
    let mut shift = 0;
    let mut bits = BigInt::zero();
    for part in parts {
        bits |= constant_number(&part, layout)? << shift;
        shift += width(part.ty(), layout);
    }
    let Ty::Vector { count, element, .. } = ty else {
        return Some(of_number(ty, &bits, layout));
    };
    let size = width(element, layout);
    let low = mask(size);
    let mut parts = (0..*count as u32)
        .map(|n| of_number(element, &((&bits >> (n * size)) & &low), layout))
        .collect::<Vec<_>>();
    if !layout.little_endian() {
        parts.reverse();
    }
    Some(make_vector(ty, parts))
}
pub fn simplified_constant(c: &C, layout: &DataLayout) -> C {
    let children = match &**c {
        Const::Vector { lanes, .. } => lanes,
        Const::Array { elements, .. } => elements,
        Const::Struct { fields, .. } => fields,
        Const::Expr(e) => &e.operands,
        _ => return c.clone(),
    };
    let mut changed = false;
    let args = children
        .iter()
        .map(|old| {
            let mut new = simplified_constant(old, layout);
            if matches!(**c, Const::Vector { .. }) {
                new = folded(new, layout);
            }
            changed |= !Rc::ptr_eq(old, &new);
            new
        })
        .collect::<Vec<_>>();
    let c = if changed {
        let ty = c.ty().clone();
        Rc::new(match &**c {
            Const::Vector { .. } => Const::Vector { ty, lanes: args },
            Const::Array { .. } => Const::Array { ty, elements: args },
            Const::Struct { .. } => Const::Struct { ty, fields: args },
            Const::Expr(e) => Const::Expr(ConstExpr {
                operands: args,
                ..e.clone()
            }),
            _ => unreachable!(),
        })
    } else {
        c.clone()
    };
    let Const::Expr(e) = &*c else { return c };
    let args = &e.operands;
    let ty = &e.ty;
    let first = &args[0];
    match e.opcode {
        Op::GetElementPtr => c,
        Op::ExtractElement => {
            let Some(parts) = lanes(first, layout) else {
                return c;
            };
            index(&args[1])
                .and_then(|i| parts.get(i))
                .cloned()
                .unwrap_or_else(|| Const::poison(ty.clone()))
        }
        Op::InsertElement => {
            let Some(mut parts) = lanes(first, layout) else {
                return c;
            };
            let Some(i) = index(&args[2]).filter(|&i| i < parts.len()) else {
                return Const::poison(ty.clone());
            };
            parts[i] = folded(args[1].clone(), layout);
            make_vector(ty, parts)
        }
        Op::ShuffleVector => {
            let Ty::Vector { element, .. } = ty else {
                return c;
            };
            let (Some(mut src), Some(other), Some(mask)) = (
                lanes(first, layout),
                lanes(&args[1], layout),
                lanes(&args[2], layout),
            ) else {
                return c;
            };
            src.extend(other);
            make_vector(
                ty,
                mask.iter()
                    .map(|pick| {
                        index(pick)
                            .and_then(|i| src.get(i))
                            .cloned()
                            .unwrap_or_else(|| Const::poison(*element.clone()))
                    })
                    .collect(),
            )
        }
        Op::BitCast if vector(ty) || vector(first.ty()) => {
            if ty == first.ty() {
                return first.clone();
            }
            regrouped(ty, first, layout).unwrap_or(c)
        }
        _ => {
            let Ty::Vector { count, .. } = ty else {
                return c;
            };
            if args
                .iter()
                .any(|op| vector(op.ty()) && lanes(op, layout).is_none())
            {
                return c;
            }
            make_vector(
                ty,
                (0..*count as usize)
                    .map(|n| folded(lane(&c, n, layout), layout))
                    .collect(),
            )
        }
    }
}

pub fn materialize<X>(cx: &mut RewriteContext<'_, X>, c: &Const) -> ValueId {
    let (name, props) = super::generic_simplify::constant_definition(c, cx.data.as_ref());
    let entry = cx.function.entry(cx.context).unwrap();
    build_constant_of(cx.context, entry, name, c.ty().result_type(), props)
}
pub fn build_vector_constant<X>(cx: &mut RewriteContext<'_, X>, block: BlockId, c: &C) -> ValueId {
    if !needs_operations(c) {
        return materialize(cx, c);
    }
    let members = match &**c {
        Const::Expr(e) => {
            let args = e
                .operands
                .iter()
                .map(|op| build_vector_constant(cx, block, op))
                .collect::<Vec<_>>();
            return super::expand::build_constant_operation(cx, block, e, &args);
        }
        Const::Vector { .. } => return build_lanes(cx, block, c),
        Const::Struct { fields, .. } => fields,
        Const::Array { elements, .. } => elements,
        _ => unreachable!(),
    };
    let mut result = build_undef(cx.context, cx.function, c.ty());
    for (i, member) in members.iter().enumerate() {
        let value = build_vector_constant(cx, block, member);
        result = cx.build_value(
            block,
            G::InsertValue,
            c.ty(),
            &[result, value],
            Indices::new(vec![i as i64]),
        );
    }
    result
}

/// Start with the numeric lanes and insert just the addresses. A splat
/// needs only its first lane, shared by a shuffle.
pub fn build_lanes<X>(cx: &mut RewriteContext<'_, X>, block: BlockId, c: &C) -> ValueId {
    let ty = c.ty();
    let Ty::Vector { count, element, .. } = ty else {
        unreachable!()
    };
    let items = (0..*count as usize)
        .map(|i| lane(c, i, &cx.layout))
        .collect::<Vec<_>>();
    let numbers = items
        .iter()
        .map(|v| constant_number(v, &cx.layout))
        .collect::<Vec<_>>();
    let pointers = matches!(**element, Ty::Pointer { .. });
    if pointers && numbers.iter().all(Option::is_some) {
        let int = Ty::Integer(width(element, &cx.layout));
        let integers = Ty::Vector {
            count: *count,
            element: Box::new(int.clone()),
            scalable: false,
        };
        let parts = numbers
            .iter()
            .map(|n| of_number(&int, n.as_ref().unwrap(), &cx.layout))
            .collect();
        let value = materialize(cx, &make_vector(&integers, parts));
        return cx.build_value(block, G::Inttoptr, ty, &[value], Cast::new());
    }
    let i32ty = Ty::Integer(32);
    if items.len() > 1 && items[1..].iter().all(|v| same_constant(v, &items[0])) {
        let undef = build_undef(cx.context, cx.function, ty);
        let value = build_vector_constant(cx, block, &items[0]);
        let zero = build_iconst(cx.context, cx.function, &i32ty, 0);
        let first = cx.build_value(block, G::InsertElement, ty, &[undef, value, zero], Plain);
        let undef = build_undef(cx.context, cx.function, ty);
        let mask = materialize(
            cx,
            &Const::zero_aggregate(Ty::Vector {
                count: *count,
                element: Box::new(i32ty),
                scalable: false,
            }),
        );
        return cx.build_value(block, G::ShuffleVector, ty, &[first, undef, mask], Plain);
    }
    let empty = pointers
        || !items
            .iter()
            .zip(&numbers)
            .any(|(v, n)| n.is_some() && !v.is_undef_or_poison());
    let mut result = if empty {
        build_undef(cx.context, cx.function, ty)
    } else {
        let base = items
            .iter()
            .zip(&numbers)
            .map(|(v, n)| {
                if n.is_none() {
                    Const::undef(*element.clone())
                } else {
                    v.clone()
                }
            })
            .collect();
        materialize(cx, &make_vector(ty, base))
    };
    for (i, v) in items.iter().enumerate() {
        if if empty {
            v.is_undef_or_poison()
        } else {
            numbers[i].is_some()
        } {
            continue;
        }
        let value = build_vector_constant(cx, block, v);
        let index = build_iconst(cx.context, cx.function, &i32ty, i);
        result = cx.build_value(block, G::InsertElement, ty, &[result, value, index], Plain);
    }
    result
}
fn same_constant(a: &C, b: &C) -> bool {
    if Rc::ptr_eq(a, b) {
        return true;
    }
    if a.ty() != b.ty() {
        return false;
    }
    match (&**a, &**b) {
        (Const::Global { name: x, .. }, Const::Global { name: y, .. }) => x == y,
        (Const::Int { value: x, .. }, Const::Int { value: y, .. }) => x == y,
        (Const::Expr(x), Const::Expr(y)) => {
            x.opcode == y.opcode
                && x.source_element_type == y.source_element_type
                && x.nuw == y.nuw
                && x.nsw == y.nsw
                && x.operands.len() == y.operands.len()
                && x.operands
                    .iter()
                    .zip(&y.operands)
                    .all(|(x, y)| same_constant(x, y))
        }
        _ => false,
    }
}
pub fn is_number_vector(c: &Const, layout: &DataLayout) -> bool {
    c.is_undef_or_poison()
        || matches!(c, Const::Zero { .. })
        || matches!(c, Const::Vector { lanes, .. } if lanes.iter().all(|v| constant_number(v, layout).is_some()))
}
