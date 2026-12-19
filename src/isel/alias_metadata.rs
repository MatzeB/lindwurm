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
use crate::hash::{HashMap, HashSet};
use crate::llvm_ir::{
    IntegerConstantFold, MetadataId, MetadataNodeData, MetadataValue, Module as LlvmModule,
};
use crate::mir::DataValue;
use crate::mir::{GenericProps, generic};
use num_traits::ToPrimitive;
use std::sync::Arc;

/// A struct-path TBAA tag: the access type, its ancestors from itself to the root, and the types
/// from the base at the access's offset down to the root with the offset into each, as `!N`.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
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

pub type SharedTag = Arc<TbaaTag>;
pub type SharedScopes = Arc<Scopes>;

impl generic::Field for SharedTag {
    fn from_data(value: &DataValue) -> Result<Self, String> {
        TbaaTag::from_data(value)
            .map(Arc::new)
            .ok_or_else(|| "expected a TBAATag".into())
    }
    fn to_data(&self) -> DataValue {
        self.as_ref().to_data()
    }
}
impl generic::Field for SharedScopes {
    fn from_data(value: &DataValue) -> Result<Self, String> {
        scopes_from_data(value)
            .map(Arc::new)
            .ok_or_else(|| "expected alias scopes".into())
    }
    fn to_data(&self) -> DataValue {
        scopes_to_data(self)
    }
}

/// Node identity avoids repeated decoding, including nodes that give no fact.
/// Value equality also shares facts from different nodes and from MIR text.
#[derive(Default, Debug)]
pub struct AliasFactPool {
    tags: HashSet<SharedTag>,
    scopes: HashSet<SharedScopes>,
    tag_nodes: HashMap<MetadataId, Option<SharedTag>>,
    scope_nodes: HashMap<MetadataId, Option<SharedScopes>>,
}

fn intern<T: Eq + std::hash::Hash>(set: &mut HashSet<Arc<T>>, value: Arc<T>) -> Arc<T> {
    if let Some(existing) = set.get(&value) {
        return existing.clone();
    }
    set.insert(value.clone());
    value
}

impl AliasFactPool {
    pub fn intern_tag(&mut self, tag: SharedTag) -> SharedTag {
        intern(&mut self.tags, tag)
    }
    pub fn intern_scopes(&mut self, scopes: SharedScopes) -> SharedScopes {
        intern(&mut self.scopes, scopes)
    }

    pub fn tag_from_node(&mut self, llvm: &LlvmModule, node: MetadataId) -> Option<SharedTag> {
        self.tag_nodes
            .entry(node)
            .or_insert_with(|| tbaa_tag(llvm, node).map(|t| intern(&mut self.tags, Arc::new(t))))
            .clone()
    }
    pub fn scopes_from_node(
        &mut self,
        llvm: &LlvmModule,
        node: MetadataId,
    ) -> Option<SharedScopes> {
        self.scope_nodes
            .entry(node)
            .or_insert_with(|| {
                alias_scopes(llvm, node).map(|s| intern(&mut self.scopes, Arc::new(s)))
            })
            .clone()
    }
    pub fn intern_record(&mut self, record: &mut GenericProps) {
        if let Some((tag, scopes, noalias)) = memory_fields(record) {
            *tag = tag.take().map(|t| self.intern_tag(t));
            *scopes = scopes.take().map(|s| self.intern_scopes(s));
            *noalias = noalias.take().map(|s| self.intern_scopes(s));
        }
    }
}

fn memory_fields(
    record: &mut GenericProps,
) -> Option<(
    &mut Option<SharedTag>,
    &mut Option<SharedScopes>,
    &mut Option<SharedScopes>,
)> {
    match record {
        GenericProps::Load(r) => Some((&mut r.tbaa, &mut r.alias_scopes, &mut r.noalias_scopes)),
        GenericProps::Store(r) => Some((&mut r.tbaa, &mut r.alias_scopes, &mut r.noalias_scopes)),
        _ => None,
    }
}

#[derive(Default, Debug, Clone, PartialEq, Eq)]
pub struct AliasFacts {
    pub tbaa: Option<SharedTag>,
    pub alias_scopes: Option<SharedScopes>,
    pub noalias_scopes: Option<SharedScopes>,
}

impl AliasFacts {
    pub fn apply(self, record: &mut GenericProps) {
        if let Some((tag, scopes, noalias)) = memory_fields(record) {
            *tag = self.tbaa;
            *scopes = self.alias_scopes;
            *noalias = self.noalias_scopes;
        }
    }
}

/// A merged access keeps the union of scopes in common domains, but only
/// the noalias scopes that every access excludes.
pub fn merged_alias_facts(parts: &[AliasFacts], pool: &mut AliasFactPool) -> AliasFacts {
    let Some(first) = parts.first() else {
        return AliasFacts::default();
    };
    let tbaa = first
        .tbaa
        .as_ref()
        .filter(|_| parts.iter().all(|p| p.tbaa == first.tbaa))
        .map(|t| pool.intern_tag(t.clone()));
    let mut domains = HashSet::default();
    let mut common = HashSet::default();
    if let Some(scopes) = &first.alias_scopes {
        domains.extend(scopes.iter().map(|&(_, d)| d));
    }
    if let Some(scopes) = &first.noalias_scopes {
        common.extend(scopes.iter().copied());
    }
    for part in &parts[1..] {
        let here: HashSet<_> = part
            .alias_scopes
            .iter()
            .flat_map(|s| s.iter().map(|&(_, d)| d))
            .collect();
        domains.retain(|d| here.contains(d));
        let here: HashSet<_> = part
            .noalias_scopes
            .iter()
            .flat_map(|s| s.iter().copied())
            .collect();
        common.retain(|pair| here.contains(pair));
    }
    let merged = parts
        .iter()
        .filter_map(|p| p.alias_scopes.as_ref())
        .flat_map(|s| s.iter().copied())
        .filter(|(_, d)| domains.contains(d))
        .collect();
    let mut sorted = |pairs: HashSet<_>| {
        if pairs.is_empty() {
            return None;
        }
        let mut result: Scopes = pairs.into_iter().collect();
        result.sort_unstable();
        Some(pool.intern_scopes(Arc::new(result)))
    };
    AliasFacts {
        tbaa,
        alias_scopes: sorted(merged),
        noalias_scopes: sorted(common),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        isel::{llvm2mir, rewrite::matchers},
        llvm_parse,
        llvm_print::ValuePrinter,
        mir, mir_parse, mir_print,
    };

    #[test]
    fn merged_facts() {
        let tag = Arc::new(TbaaTag {
            access: 1,
            chain: vec![1],
            path: vec![(1, 0)],
        });
        let a = AliasFacts {
            tbaa: Some(tag.clone()),
            alias_scopes: Some(Arc::new(vec![(1, 9), (2, 9), (5, 7)])),
            noalias_scopes: Some(Arc::new(vec![(3, 9), (4, 9)])),
        };
        let b = AliasFacts {
            tbaa: Some(tag.clone()),
            alias_scopes: Some(Arc::new(vec![(2, 9), (6, 9)])),
            noalias_scopes: Some(Arc::new(vec![(4, 9)])),
        };
        let mut pool = AliasFactPool::default();
        let merged = merged_alias_facts(&[a.clone(), b.clone()], &mut pool);
        let other = merged_alias_facts(&[b, a.clone()], &mut pool);
        assert!(Arc::ptr_eq(
            merged.tbaa.as_ref().unwrap(),
            other.tbaa.as_ref().unwrap()
        ));
        assert_eq!(merged.tbaa, Some(tag));
        for (x, y, expected) in [
            (
                merged.alias_scopes,
                other.alias_scopes,
                vec![(1, 9), (2, 9), (6, 9)],
            ),
            (merged.noalias_scopes, other.noalias_scopes, vec![(4, 9)]),
        ] {
            let x = x.unwrap();
            assert!(Arc::ptr_eq(&x, &y.unwrap()));
            assert_eq!(*x, expected);
        }
        assert_eq!(
            merged_alias_facts(&[a, AliasFacts::default()], &mut pool),
            AliasFacts::default()
        );
    }

    #[test]
    fn module_uniques_facts_during_transfer_and_mir_parse() {
        let llvm = llvm_parse::parse_module(
            r#"
    define i32 @f(ptr %p) {
      %x = load i32, ptr %p, !tbaa !3, !alias.scope !6
      ret i32 %x
    }
    define i32 @g(ptr %p) {
      %x = load i32, ptr %p, !tbaa !4, !noalias !7
      ret i32 %x
    }
    !0 = !{!"root"}
    !1 = !{!"char", !0, i64 0}
    !2 = !{!"int", !1, i64 0}
    !3 = !{!2, !2, i64 0}
    !4 = !{!2, !2, i64 0}
    !5 = distinct !{!5}
    !6 = !{!8}
    !7 = !{!8}
    !8 = distinct !{!8, !5}
        "#,
        )
        .unwrap();
        let printer = ValuePrinter::new(&llvm).unwrap();
        let mut module = mir::Module::new(mir::MIRTarget {
            triple: "x86_64-unknown-linux-gnu".into(),
            data_layout: "e".into(),
        });
        for (id, _) in llvm.functions() {
            llvm2mir::llvm2mir(&llvm, &printer, id, &mut module, &Default::default()).unwrap();
        }
        let text = mir_print::print_file(&module);
        let parsed = mir_parse::parse_file(text.as_bytes()).unwrap();
        let other = mir_parse::parse_file(text.as_bytes()).unwrap();
        assert_eq!(text, mir_print::print_file(&parsed));
        let tags = [&module, &parsed, &other].map(|m| {
            let [a, b] = [0, 1].map(|i| {
                let cx = &m.contexts[i];
                cx.block(m.functions[i].entry(cx).unwrap())
                    .operations()
                    .iter()
                    .find_map(|&op| match matchers::generic(cx, op) {
                        GenericProps::Load(r) => Some(r),
                        _ => None,
                    })
                    .unwrap()
            });
            let tag = a.tbaa.as_ref().unwrap();
            assert!(Arc::ptr_eq(tag, b.tbaa.as_ref().unwrap()));
            assert!(Arc::ptr_eq(
                a.alias_scopes.as_ref().unwrap(),
                b.noalias_scopes.as_ref().unwrap()
            ));
            tag.clone()
        });
        for pair in tags.windows(2) {
            assert_eq!(pair[0], pair[1]);
            assert!(!Arc::ptr_eq(&pair[0], &pair[1]));
        }
    }
}
