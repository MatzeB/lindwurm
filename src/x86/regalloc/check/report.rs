//! First bad read of each value and the path on which it was lost.
use super::*;

impl Checker<'_> {
    pub(super) fn current_name(&self, v: ValueId) -> &str {
        self.names
            .get_or_init(|| crate::mir_print::value_names(self.cx, self.f))
            .get(&v)
            .map_or("$disconnected$", String::as_str)
    }
    pub(super) fn name(&self, v: ValueId) -> &str {
        self.s
            .names
            .get(&v)
            .map_or_else(|| self.current_name(v), String::as_str)
    }
    fn block(&self, b: BlockId) -> String {
        self.cx.block(b).label.to_text()
    }
    pub(super) fn where_(&self, b: BlockId, op: OperationId) -> String {
        format!("{}: {}", self.block(b), self.cx.operation_name(op))
    }
    pub(super) fn describe(&self, c: &[Item]) -> String {
        if c.is_empty() {
            return "nothing known".into();
        }
        let mut names: Vec<_> = c
            .iter()
            .map(|&Item(v, w)| match w {
                None => self.name(v).to_owned(),
                Some(n) => format!("{} (low {n} bits)", self.name(v)),
            })
            .collect();
        names.sort();
        format!("{{{}}}", names.join(", "))
    }
    fn source(&self, v: ValueId) -> Option<Source> {
        if let Some(&source) = self.sources.get(&v) {
            return Some(source);
        }
        if let crate::ir::ValueProducer::Block(b) = self.cx.value(v).owner
            && !self.s.argument_blocks.contains_key(&v)
            && register(self.cx, v)
        {
            return Some(Source::Joined(b, self.cx.value(v).number()));
        }
        None
    }
    pub(super) fn mismatch(
        &mut self,
        place: String,
        expected: ValueId,
        actual: ValueId,
        state: &FlowState,
    ) {
        if let Some((_, count)) = self.reported.get_mut(&actual) {
            *count += 1;
            return;
        }
        self.reported.insert(actual, (self.errors.len(), 0));
        let leader = self.s.leader(expected);
        let equal = if leader == expected {
            String::new()
        } else {
            format!(" (equal to {})", self.name(leader))
        };
        let op = || {
            self.cx.operation_name(
                crate::x86::access::owner_of(self.cx, actual).expect("inserted result"),
            )
        };
        let origin = match self.source(actual) {
            Some(Source::Moved(_)) => format!(" ({})", op()),
            Some(Source::Loaded(..)) => format!(" (reload by {})", op()),
            Some(Source::Inserted(id)) => format!(" (inserted {})", self.cx.operation_name(id)),
            Some(Source::Joined(b, _)) => format!(" (argument of {})", self.block(b)),
            None => String::new(),
        };
        let mut lines = vec![format!(
            "{place}: expected {}{equal}, got {}{origin} holding {}",
            self.name(expected),
            self.name(actual),
            self.describe(get(state, Location::Register(actual)))
        )];
        self.trace(actual, leader, &mut lines);
        self.errors.push(lines.join("\n    "));
    }
    fn trace(&mut self, mut v: ValueId, expected: ValueId, lines: &mut Vec<String>) {
        const TRACE_LIMIT: usize = 12;
        for _ in 0..TRACE_LIMIT {
            if !self.traced.insert(v) {
                lines.push(format!("{}: traced above", self.name(v)));
                break;
            }
            match self.source(v) {
                Some(Source::Moved(src)) => v = src,
                Some(Source::Loaded(slot, b)) => {
                    lines.push(format!("{} is reloaded in {}", self.name(v), self.block(b)));
                    lines.push(self.trace_slot(slot, b, expected));
                    break;
                }
                Some(Source::Joined(b, i)) => {
                    let mut lost = None;
                    let mut parts = Vec::new();
                    for &e in self.cx.block(b).incoming() {
                        let edge = self.cx.edge(e);
                        let incoming = value_of_operand(self.cx, edge.operands()[i]);
                        let c = self
                            .exit
                            .get(&edge.source)
                            .map_or(&[][..], |s| get(s, Location::Register(incoming)));
                        parts.push(format!(
                            "from {} {} {}",
                            self.block(edge.source),
                            self.name(incoming),
                            self.describe(c)
                        ));
                        if !c.contains(&Item(expected, None)) {
                            lost.get_or_insert(incoming);
                        }
                    }
                    lines.push(format!(
                        "{} joins at {}: {}",
                        self.name(v),
                        self.block(b),
                        parts.join(", ")
                    ));
                    let Some(next) = lost.filter(|&n| n != v) else {
                        break;
                    };
                    v = next;
                }
                _ => break,
            }
        }
    }
    pub(super) fn trace_slot(&self, slot: SlotId, b: BlockId, expected: ValueId) -> String {
        let expected = self.s.leader(expected);
        let holds = |s: &FlowState| get(s, Location::Slot(slot)).contains(&Item(expected, None));
        if holds(&self.entry_state(b)) {
            return format!(
                "the slot holds it at the top of {} and is overwritten before the read",
                self.block(b)
            );
        }
        let definition = self.s.argument_blocks.get(&expected).copied().or_else(|| {
            let &op = self.s.producers.get(&expected)?;
            self.cx
                .operation_exists(op)
                .then(|| self.cx.operation(op).block)
                .flatten()
        });
        let mut previous = HashMap::default();
        previous.insert(b, None);
        let mut queue = VecDeque::from([b]);
        while let Some(current) = queue.pop_front() {
            if Some(current) == definition || self.cx.block(current).incoming().is_empty() {
                let mut path = vec![self.block(current)];
                let mut node = current;
                while let Some(next) = previous[&node] {
                    path.push(self.block(next));
                    node = next;
                }
                if path.len() > 8 {
                    path.splice(4..path.len() - 3, ["...".into()]);
                }
                let from = if Some(current) == definition {
                    "its definition in"
                } else {
                    "function entry"
                };
                return format!(
                    "no store to the slot on the path from {from} {}: {}",
                    path[0],
                    path.join(" -> ")
                );
            }
            for source in self.cx.predecessors_iter(current) {
                if !previous.contains_key(&source)
                    && self.exit.get(&source).is_some_and(|s| !holds(s))
                {
                    previous.insert(source, Some(current));
                    queue.push_back(source);
                }
            }
        }
        "the slot loses it around a cycle".into()
    }
}
