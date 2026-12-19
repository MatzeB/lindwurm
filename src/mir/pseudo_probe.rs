//! Sample profile data belongs to a block or call. It adds no operations or state edges.
use super::{Context, DataValue, GenericProps, OperationProperties, generic::Field};
use crate::ir::{BlockId, OperationId};
use crate::x86::instructions::{self as x, Opcode};
use std::fmt::{self, Write};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ProbeKind {
    Block,
    IndirectCall,
    DirectCall,
}
impl ProbeKind {
    pub fn from_number(value: u64) -> Option<Self> {
        match value {
            0 => Some(Self::Block),
            1 => Some(Self::IndirectCall),
            2 => Some(Self::DirectCall),
            _ => None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PseudoProbe {
    pub guid: u64,
    pub index: u64,
    pub kind: ProbeKind,
    pub attributes: i64,
    pub inline_stack: Vec<(u64, u64)>,
}
impl PseudoProbe {
    pub fn text(&self) -> String {
        let mut result = format!(
            "{} {} {} {}",
            self.guid, self.index, self.kind as u8, self.attributes
        );
        for (guid, site) in &self.inline_stack {
            write!(result, " @ {guid}:{site}").unwrap();
        }
        result
    }

    pub fn parse(text: &str) -> Result<Self, String> {
        let invalid =
            || format!("expected a probe 'guid index kind attributes @ guid:index', not '{text}'");
        let number = |s: &str| {
            if s.bytes().all(|b| b.is_ascii_digit()) {
                s.parse::<u64>().ok()
            } else {
                None
            }
        };
        let mut parts = text.split(" @ ");
        let mut fields = parts.next().unwrap().split(' ');
        let mut read = || fields.next().and_then(number).ok_or_else(invalid);
        let guid = read()?;
        let index = read()?;
        let kind = ProbeKind::from_number(read()?).ok_or_else(invalid)?;
        let attributes = i64::try_from(read()?).map_err(|_| invalid())?;
        if fields.next().is_some() {
            return Err(invalid());
        }
        let mut inline_stack = Vec::new();
        for pair in parts {
            let (caller, site) = pair.split_once(':').ok_or_else(invalid)?;
            inline_stack.push((
                number(caller).ok_or_else(invalid)?,
                number(site).ok_or_else(invalid)?,
            ));
        }
        Ok(Self {
            guid,
            index,
            kind,
            attributes,
            inline_stack,
        })
    }
}

/// Blocks and calls own their probes. Comparison, hashing and structural keys built
/// with Debug all ignore it. Compare the contained probes explicitly when merging.
#[derive(Clone, Default)]
pub struct ProbeData<T>(pub T);
pub type CallProbe = ProbeData<Option<Box<PseudoProbe>>>;
impl<T> PartialEq for ProbeData<T> {
    fn eq(&self, _: &Self) -> bool {
        true
    }
}
impl<T> Eq for ProbeData<T> {}
impl<T> std::hash::Hash for ProbeData<T> {
    fn hash<H: std::hash::Hasher>(&self, _: &mut H) {}
}
impl<T> fmt::Debug for ProbeData<T> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("ProbeData")
    }
}
impl Field for CallProbe {
    fn from_data(value: &DataValue) -> Result<Self, String> {
        Ok(Self(Some(Box::new(PseudoProbe::parse(
            &String::from_data(value)?,
        )?))))
    }
    fn to_data(&self) -> DataValue {
        self.0.as_ref().unwrap().text().to_data()
    }
    fn falsy(&self) -> bool {
        self.0.is_none()
    }
}

pub fn probed_call(opcode: Opcode) -> bool {
    matches!(
        opcode,
        x::CALL64pcrel32
            | x::CALL64m
            | x::CALL64r
            | x::CALL64pcrel32_INVOKE
            | x::CALL64m_INVOKE
            | x::CALL64r_INVOKE
            | x::TAILJMPd64
            | x::TAILJMPm64
            | x::TAILJMPr64
    ) || crate::x86::fp80_opcodes::is_call(opcode)
}

impl OperationProperties {
    pub fn call_probe(&self) -> Option<&PseudoProbe> {
        if let super::Payload::Machine { probe, .. } = &self.payload {
            return probe.0.as_deref();
        }
        match self.generic() {
            GenericProps::Call(v) => v.pseudo_probe.0.as_deref(),
            GenericProps::BuiltinCall(v) => v.pseudo_probe.0.as_deref(),
            GenericProps::InlineAsmCall(v) => v.pseudo_probe.0.as_deref(),
            GenericProps::Plain(v) => v.pseudo_probe.0.as_deref(),
            _ => None,
        }
    }
    pub fn set_call_probe(&mut self, probe: Option<PseudoProbe>) {
        if let super::Payload::Machine { probe: field, .. } = &mut self.payload {
            field.0 = probe.map(Box::new);
            return;
        }
        let field = match self.generic_mut() {
            GenericProps::Call(v) => &mut v.pseudo_probe,
            GenericProps::BuiltinCall(v) => &mut v.pseudo_probe,
            GenericProps::InlineAsmCall(v) => &mut v.pseudo_probe,
            GenericProps::Plain(v) => &mut v.pseudo_probe,
            _ => unreachable!("not a call"),
        };
        field.0 = probe.map(Box::new);
    }
}
pub fn call_probe(cx: &Context, op: OperationId) -> Option<&PseudoProbe> {
    cx.operation(op)
        .properties::<OperationProperties>()?
        .call_probe()
}
pub fn merge_call_probes(cx: &mut Context, kept: OperationId, removed: OperationId) {
    if call_probe(cx, kept).is_some() && call_probe(cx, kept) != call_probe(cx, removed) {
        cx.properties_mut::<OperationProperties>(kept)
            .unwrap()
            .set_call_probe(None);
    }
}

pub fn append_block_probes(cx: &mut Context, block: BlockId, joined: BlockId) {
    let probes = &cx.block(joined).properties.pseudo_probes.0;
    if !probes.is_empty() {
        let probes = probes.clone();
        cx.block_properties_mut(block)
            .pseudo_probes
            .0
            .extend(probes);
    }
}

/// Merge as multisets, preserving the keeper's order. A split tail takes
/// its common probes from its head, leaving the other probes there.
pub fn merge_block_probes(
    cx: &mut Context,
    kept: BlockId,
    removed: BlockId,
    head: Option<BlockId>,
) {
    let source = head.unwrap_or(removed);
    let probes = &cx.block(kept).properties.pseudo_probes.0;
    let others = &cx.block(source).properties.pseudo_probes.0;
    if probes.is_empty() || (head.is_none() && probes == others) {
        return;
    }
    let mut left = others.clone();
    cx.block_properties_mut(kept)
        .pseudo_probes
        .0
        .retain(|probe| {
            if let Some(i) = left.iter().position(|other| other == probe) {
                left.remove(i);
                true
            } else {
                false
            }
        });
    if let Some(head) = head {
        cx.block_properties_mut(head).pseudo_probes.0 = left;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mir::BlockProperties;
    use crate::{mir_parse::parse_file, mir_print::print_file};

    const MIR: &str = r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"
x = import x86
func @f scheduled {
  ^entry(%0:state) pseudo_probes=(PROBES):
    x.RET64
    > ^exit %0
  ^exit(%1:state):
}
"#;
    #[test]
    fn probe_text() {
        for text in [
            "7 1 0 0",
            "18446744073709551615 3 2 2",
            "5 3 1 0 @ 8:2 @ 9:0",
        ] {
            let probe = PseudoProbe::parse(text).unwrap();
            assert_eq!(probe.text(), text);
        }
        for text in ["", "1 2 3", "1 2 7 0", "1 2 0 0 @ 3", "-1 2 0 0"] {
            assert!(PseudoProbe::parse(text).is_err());
        }
    }
    #[test]
    fn joined_and_merged_blocks() {
        let mut cx = Context::new();
        let region = cx.create_region(None);
        let one = PseudoProbe::parse("7 1 0 0").unwrap();
        let two = PseudoProbe::parse("7 2 0 0").unwrap();
        let mut block = |label: &str, pseudo_probes| {
            cx.add_block(
                region,
                label,
                BlockProperties {
                    pseudo_probes: ProbeData(pseudo_probes),
                    ..Default::default()
                },
            )
        };
        let joined = block("joined", vec![one.clone()]);
        let pair = block("pair", vec![two.clone(), one.clone()]);
        let triple = vec![one.clone(), two.clone(), one.clone()];
        let other = block("other", triple.clone());
        let first = block("first", vec![one.clone()]);
        let second = block("second", vec![two.clone()]);
        let head = block("head", vec![one.clone(), two.clone()]);
        let tail = block("tail", vec![]);
        append_block_probes(&mut cx, joined, pair);
        assert_eq!(cx.block(joined).properties.pseudo_probes.0, triple);
        merge_block_probes(&mut cx, joined, other, None);
        assert_eq!(cx.block(joined).properties.pseudo_probes.0, triple);
        merge_block_probes(&mut cx, joined, first, None);
        assert_eq!(
            cx.block(joined).properties.pseudo_probes.0,
            std::slice::from_ref(&one)
        );
        merge_block_probes(&mut cx, joined, second, None);
        assert!(cx.block(joined).properties.pseudo_probes.0.is_empty());
        merge_block_probes(&mut cx, second, tail, Some(head));
        assert_eq!(cx.block(second).properties.pseudo_probes.0, [two]);
        assert_eq!(
            cx.block(head).properties.pseudo_probes.0,
            std::slice::from_ref(&one)
        );
        merge_block_probes(&mut cx, second, tail, Some(head));
        assert!(cx.block(second).properties.pseudo_probes.0.is_empty());
        assert_eq!(cx.block(head).properties.pseudo_probes.0, [one]);
    }

    #[test]
    fn blocks_round_trip() {
        let probes = r#""7 1 0 0", "7 2 0 0 @ 9:3""#;
        let module = parse_file(MIR.replace("PROBES", probes)).unwrap();
        assert!(module.verify().is_empty());
        let cx = &module.contexts[0];
        let entry = module.functions[0].entry(cx).unwrap();
        let probes_on_entry = &cx.block(entry).properties.pseudo_probes.0;
        assert_eq!(probes_on_entry.len(), 2);
        assert_eq!(probes_on_entry[1].inline_stack, [(9, 3)]);
        assert!(
            print_file(&module)
                .to_text()
                .contains(&format!("pseudo_probes=({probes})"))
        );
    }

    #[test]
    fn bad_probes() {
        for (probe, message) in [
            (r#""7 1 2 0""#, "is not a block's"),
            (r#""7 0 0 0""#, "numbered from 1"),
        ] {
            let module = parse_file(MIR.replace("PROBES", probe)).unwrap();
            let errors = module.verify();
            assert_eq!(errors.len(), 1);
            assert!(errors[0].message.contains(message));
        }
        assert!(
            parse_file(MIR.replace("PROBES", r#""nonsense""#))
                .err()
                .unwrap()
                .to_string()
                .contains("nonsense")
        );
    }
    #[test]
    fn owned_but_ignored_by_keys() {
        use std::hash::{DefaultHasher, Hash, Hasher};
        let hash = |p: &CallProbe| {
            let mut h = DefaultHasher::new();
            p.hash(&mut h);
            h.finish()
        };
        let a = ProbeData(Some(Box::new(PseudoProbe::parse("1 2 2 0").unwrap())));
        let mut b = a.clone();
        b.0.as_mut().unwrap().index = 3;
        assert_ne!(a.0, b.0);
        assert_eq!(a, b);
        assert_eq!(hash(&a), hash(&b));
        assert_eq!(hash(&a), hash(&CallProbe::default()));
    }
}
