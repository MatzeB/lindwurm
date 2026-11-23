//! LLVM's alias metadata as facts that stand on their own without the nodes (Python's
//! `llvm_ir/alias_metadata.py`).
//!
//! `!tbaa` tags an access with a struct-path type: the base type, the access type and the offset
//! of the access in the base. Type nodes form a DAG under one root: a scalar type
//! `!{!"int", !parent, i64 0}` names its parent, a struct type
//! `!{!"S", !field0, i64 off0, !field1, i64 off1, ...}` its fields by offset. [`tbaa_tag`] reads a
//! tag into a [`TbaaTag`], which holds what LLVM's TypeBasedAAResult looks at: the types from the
//! base at the offset down to the root (`path`, the offset into each), the access type and its
//! ancestors (`chain`). Type nodes are named by their `!N`. [`tbaa_disjoint`] is
//! TypeBasedAAResult's matchAccessTags(). Only the struct-path format clang emits is read; any
//! other tag, and an access of a whole struct, is no fact.
//!
//! `!alias.scope` and `!noalias` are lists of scopes, each a distinct node in a domain.
//! [`alias_scopes`] reads a list into (scope, domain) pairs by their `!N`. [`scopes_disjoint`] is
//! ScopedNoAliasAAResult::alias().
//!
//! In generic MIR the facts are the `tbaa`, `alias_scopes` and `noalias_scopes` fields of loads
//! and stores: a `TBAATag(access=..., chain=(...), path=((n, offset), ...))` record and tuples of
//! (scope, domain) pairs.
use crate::llvm_ir::{
    IntegerConstantFold, MetadataId, MetadataNodeData, MetadataValue, Module as LlvmModule,
};
use crate::mir::DataValue;
use num_traits::ToPrimitive;
use std::collections::HashSet;

/// A struct-path TBAA tag: the access type, its ancestors from itself to the root, and the types
/// from the base at the access's offset down to the root with the offset into each, as `!N`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TbaaTag {
    pub access: u64,
    pub chain: Vec<u64>,
    pub path: Vec<(u64, i128)>,
}

/// (scope, domain) pairs, by `!N`.
pub type Scopes = Vec<(u64, u64)>;

const PATH_LIMIT: usize = 64;

fn integer(llvm: &LlvmModule, operand: &MetadataValue) -> Option<i128> {
    let MetadataValue::TypedValue { operand, .. } = operand else {
        return None;
    };
    let value = llvm.operand(*operand).ok()?.value?;
    match llvm.fold_integer_constant(value).ok()? {
        IntegerConstantFold::Value(v) => v.to_bigint().to_i128(),
        _ => None,
    }
}

/// The operands and number of a numbered tuple node.
fn tuple(llvm: &LlvmModule, id: MetadataId) -> Option<(u64, &[MetadataValue])> {
    let node = llvm.metadata_node(id).ok()?;
    let Some(MetadataNodeData::Tuple { operands }) = &node.data else {
        return None;
    };
    Some((node.number?, operands))
}

/// A type node: a numbered tuple whose first operand is a string.
fn type_node(llvm: &LlvmModule, operand: &MetadataValue) -> Option<MetadataId> {
    let MetadataValue::Node(id) = operand else {
        return None;
    };
    let (_, operands) = tuple(llvm, *id)?;
    matches!(operands.first(), Some(MetadataValue::String(_))).then_some(*id)
}

enum Field {
    Root,
    Invalid,
    Child(MetadataId, i128),
}

/// The field of a type node that holds `offset`, and the offset into it, as
/// TBAAStructTypeNode::getField().
fn field(llvm: &LlvmModule, node: MetadataId, offset: i128) -> Field {
    let Some((_, operands)) = tuple(llvm, node) else {
        return Field::Invalid;
    };
    if operands.len() == 1 {
        return Field::Root;
    }
    if operands.len() % 2 == 0 {
        return Field::Invalid;
    }
    let mut fields = Vec::new();
    for pair in operands[1..].chunks(2) {
        let (Some(child), Some(start)) = (type_node(llvm, &pair[0]), integer(llvm, &pair[1]))
        else {
            return Field::Invalid;
        };
        fields.push((child, start));
    }
    // The last field starting at or before the offset; the fields are in offset order.
    let mut chosen = *fields.last().expect("a field");
    for (position, &(_, start)) in fields.iter().enumerate() {
        if start > offset {
            if position == 0 {
                return Field::Invalid;
            }
            chosen = fields[position - 1];
            break;
        }
    }
    Field::Child(chosen.0, offset - chosen.1)
}

fn path(llvm: &LlvmModule, node: MetadataId, offset: i128) -> Option<Vec<(u64, i128)>> {
    let mut result = Vec::new();
    let (mut current, mut offset) = (node, offset);
    loop {
        if result.len() == PATH_LIMIT {
            return None;
        }
        result.push((tuple(llvm, current)?.0, offset));
        match field(llvm, current, offset) {
            Field::Invalid => return None,
            Field::Root => break,
            Field::Child(child, inner) => (current, offset) = (child, inner),
        }
    }
    Some(result)
}

/// The struct-path tag `!{!base, !access, i64 offset}` (an optional fourth operand marks constant
/// memory), or none.
pub fn tbaa_tag(llvm: &LlvmModule, node: MetadataId) -> Option<TbaaTag> {
    let node = llvm.metadata_node(node).ok()?;
    let Some(MetadataNodeData::Tuple { operands }) = &node.data else {
        return None;
    };
    if !(3..=4).contains(&operands.len()) {
        return None;
    }
    let base = type_node(llvm, &operands[0])?;
    let access = type_node(llvm, &operands[1])?;
    let offset = integer(llvm, &operands[2])?;
    if offset < 0 {
        return None;
    }
    if tuple(llvm, access)?.1.len() > 3 {
        // An access of a struct as a whole: no fact is safer.
        return None;
    }
    let path = path(llvm, base, offset)?;
    let chain = path_numbers(llvm, access)?;
    Some(TbaaTag {
        access: tuple(llvm, access)?.0,
        chain,
        path,
    })
}

fn path_numbers(llvm: &LlvmModule, node: MetadataId) -> Option<Vec<u64>> {
    Some(path(llvm, node, 0)?.into_iter().map(|(n, _)| n).collect())
}

/// The (scope, domain) pairs of an `!alias.scope` or `!noalias` list, or none if the list is not
/// one.
pub fn alias_scopes(llvm: &LlvmModule, node: MetadataId) -> Option<Scopes> {
    let node = llvm.metadata_node(node).ok()?;
    let Some(MetadataNodeData::Tuple { operands }) = &node.data else {
        return None;
    };
    let mut pairs = Vec::new();
    for scope in operands {
        let MetadataValue::Node(scope) = scope else {
            return None;
        };
        let (number, scope_operands) = tuple(llvm, *scope)?;
        if scope_operands.len() < 2 {
            return None;
        }
        let MetadataValue::Node(domain) = &scope_operands[1] else {
            return None;
        };
        let (domain, _) = tuple(llvm, *domain)?;
        pairs.push((number, domain));
    }
    Some(pairs)
}

fn number(value: impl ToString) -> DataValue {
    DataValue::Number(value.to_string())
}

impl TbaaTag {
    pub fn to_data(&self) -> DataValue {
        DataValue::Constructor(
            "TBAATag".into(),
            vec![
                ("access".into(), number(self.access)),
                (
                    "chain".into(),
                    DataValue::Tuple(self.chain.iter().map(|&n| number(n)).collect()),
                ),
                (
                    "path".into(),
                    DataValue::Tuple(
                        self.path
                            .iter()
                            .map(|&(n, offset)| DataValue::Tuple(vec![number(n), number(offset)]))
                            .collect(),
                    ),
                ),
            ],
        )
    }

    pub fn from_data(value: &DataValue) -> Option<Self> {
        let DataValue::Constructor(name, fields) = value else {
            return None;
        };
        if name != "TBAATag" {
            return None;
        }
        let field = |key: &str| fields.iter().find(|(k, _)| k == key).map(|(_, v)| v);
        let int = |value: &DataValue| match value {
            DataValue::Number(text) => text.parse::<i128>().ok(),
            _ => None,
        };
        let items = |value: Option<&DataValue>| match value {
            Some(DataValue::Tuple(items) | DataValue::List(items)) => Some(items.clone()),
            _ => None,
        };
        let access = int(field("access")?)? as u64;
        let chain = items(field("chain"))?
            .iter()
            .map(|v| int(v).map(|n| n as u64))
            .collect::<Option<Vec<_>>>()?;
        let path = items(field("path"))?
            .iter()
            .map(|pair| match pair {
                DataValue::Tuple(pair) | DataValue::List(pair) if pair.len() == 2 => {
                    Some((int(&pair[0])? as u64, int(&pair[1])?))
                }
                _ => None,
            })
            .collect::<Option<Vec<_>>>()?;
        if path.is_empty() {
            return None;
        }
        Some(Self {
            access,
            chain,
            path,
        })
    }

    fn base(&self) -> u64 {
        self.path[0].0
    }

    fn offset(&self) -> i128 {
        self.path[0].1
    }
}

pub fn scopes_to_data(scopes: &[(u64, u64)]) -> DataValue {
    DataValue::Tuple(
        scopes
            .iter()
            .map(|&(scope, domain)| DataValue::Tuple(vec![number(scope), number(domain)]))
            .collect(),
    )
}

pub fn scopes_from_data(value: &DataValue) -> Option<Scopes> {
    let (DataValue::Tuple(items) | DataValue::List(items)) = value else {
        return None;
    };
    items
        .iter()
        .map(|pair| match pair {
            DataValue::Tuple(pair) | DataValue::List(pair) if pair.len() == 2 => {
                let int = |v: &DataValue| match v {
                    DataValue::Number(text) => text.parse::<u64>().ok(),
                    _ => None,
                };
                Some((int(&pair[0])?, int(&pair[1])?))
            }
            _ => None,
        })
        .collect()
}

/// TypeBasedAAResult's mayBeAccessToSubobjectOf(): none when `sub` is no access into `base`'s
/// object, otherwise whether they may alias.
fn subobject(base: &TbaaTag, sub: &TbaaTag, common: u64) -> Option<bool> {
    if base.access == base.base() && base.base() == common {
        return Some(true);
    }
    for &(number, offset) in &base.path {
        if number == sub.base() {
            return Some(
                offset == sub.offset() || number == base.access || sub.base() == sub.access,
            );
        }
    }
    None
}

/// Whether accesses with these tags never share a byte.
pub fn tbaa_disjoint(first: &TbaaTag, second: &TbaaTag) -> bool {
    if first == second {
        return false;
    }
    let Some(common) = first
        .chain
        .iter()
        .copied()
        .find(|n| second.chain.contains(n))
    else {
        return false;
    };
    let found = subobject(first, second, common).or_else(|| subobject(second, first, common));
    // Neither is an access into the other's object, or one is but at a place the other cannot be:
    // matchAccessTags() proves no alias.
    found != Some(true)
}

fn may_alias_in_scopes(scopes: Option<&Scopes>, noalias: Option<&Scopes>) -> bool {
    let (Some(scopes), Some(noalias)) = (scopes, noalias) else {
        return true;
    };
    if scopes.is_empty() || noalias.is_empty() {
        return true;
    }
    let domains: HashSet<u64> = noalias.iter().map(|&(_, d)| d).collect();
    for domain in domains {
        let in_domain: HashSet<u64> = scopes
            .iter()
            .filter(|&&(_, d)| d == domain)
            .map(|&(s, _)| s)
            .collect();
        let listed: HashSet<u64> = noalias
            .iter()
            .filter(|&&(_, d)| d == domain)
            .map(|&(s, _)| s)
            .collect();
        if !in_domain.is_empty() && in_domain.is_subset(&listed) {
            return false;
        }
    }
    true
}

/// Whether the scope lists of two accesses keep them apart.
pub fn scopes_disjoint(
    first_scopes: Option<&Scopes>,
    first_noalias: Option<&Scopes>,
    second_scopes: Option<&Scopes>,
    second_noalias: Option<&Scopes>,
) -> bool {
    !may_alias_in_scopes(first_scopes, second_noalias)
        || !may_alias_in_scopes(second_scopes, first_noalias)
}
