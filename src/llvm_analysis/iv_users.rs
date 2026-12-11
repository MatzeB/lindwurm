//! Interesting counter users for loop strength reduction, over native use links.
use super::recurrence::{Expression, LoopRecurrences, RecurrenceError};
use crate::hash::{HashMap, HashSet};
use crate::llvm_ir::{
    BlockId, InstructionId, IrError, Module, Opcode, OperandId, OperandOwner, Type, ValueId,
};

/// One (user, counter value) pair. Repeated occurrences remain separate operand
/// handles in instruction operand order. This is a snapshot: revalidate links
/// after graph edits. Expression terms belong to the supplied recurrence arena.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CounterUse {
    pub user: InstructionId,
    pub operand: ValueId,
    pub slots: Vec<OperandId>,
    pub expression: Expression,
    pub post_increment: bool,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CounterUses {
    pub uses: Vec<CounterUse>,
    /// Instructions entered by the traversal, including rejected terminals.
    /// Escaping PHIs are recorded without entering them.
    pub processed: HashSet<InstructionId>,
}
/// Follow the loop header's PHIs through interesting scalar recurrences. User
/// order is reverse function layout, independent of arena/use-list order.
pub fn collect_counter_uses(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
) -> Result<CounterUses, RecurrenceError> {
    let mut processed = HashSet::default();
    let uses = collect_counter_uses_with_processed(analysis, header, &mut processed)?;
    Ok(CounterUses { uses, processed })
}
/// Seed the walk with instructions already processed, matching IVUsers'
/// traversal semantics. Every seed must belong to this function. On error the
/// caller's set is unchanged; successful additions include rejected terminals.
pub fn collect_counter_uses_with_processed(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    processed: &mut HashSet<InstructionId>,
) -> Result<Vec<CounterUse>, RecurrenceError> {
    let module = analysis.module();
    let function = analysis.function();
    let info = analysis.loop_info();
    let natural = info
        .loop_for_header(header)?
        .ok_or(RecurrenceError::InvalidLoop(header))?;
    let blocks: HashSet<_> = natural.blocks().iter().copied().collect();
    for &id in processed.iter() {
        if module.block(module.instruction(id)?.parent)?.parent != function {
            return Err(IrError::CrossFunction.into());
        }
    }
    let mut entered = processed.clone();
    let mut span: Option<(usize, usize)> = None;
    for &block in module.function(function)?.blocks() {
        for &id in module.block(block)?.instructions() {
            let index = id.creation_index();
            span = Some(span.map_or((index, index), |(low, high)| {
                (low.min(index), high.max(index))
            }));
        }
    }
    let mut positions = Positions::new(span);
    let mut count = 0;
    for &block in module.function(function)?.blocks() {
        for &id in module.block(block)?.instructions() {
            positions.set(id, count);
            count += 1;
        }
    }
    let mut phis = Vec::new();
    for &id in module.block(header)?.instructions() {
        if module.instruction(id)?.opcode != Opcode::Phi {
            break;
        }
        phis.push(id);
    }
    let mut events = Vec::new();
    for id in phis.into_iter().rev() {
        events.push(Event::Discard);
        events.push(Event::Enter(id));
    }
    let mut results = Vec::new();
    let mut uses = Vec::new();
    while let Some(event) = events.pop() {
        match event {
            Event::Enter(id) => {
                if !entered.insert(id) {
                    results.push(true);
                    continue;
                }
                let instruction = module.instruction(id)?;
                let Some(value) = instruction.result else {
                    results.push(false);
                    continue;
                };
                let supported = match module.resolve_type(module.value_type(value)?)? {
                    Type::Integer(bits) | Type::Byte(bits) => matches!(bits, 8 | 16 | 32 | 64),
                    Type::Pointer { .. } | Type::TypedPointer { .. } => true,
                    _ => false,
                };
                if !supported {
                    results.push(false);
                    continue;
                }
                let Some(expression) = analysis
                    .describe_any(header, value)?
                    .filter(|expression| !expression.has_zero_step())
                else {
                    results.push(false);
                    continue;
                };
                let users = ordered_users(module, value, &positions)?;
                events.push(Event::Finish);
                events.push(Event::Users {
                    value,
                    expression,
                    users: users.into_iter(),
                });
            }
            Event::Users {
                value,
                expression,
                mut users,
            } => {
                let Some(user) = users.next() else {
                    continue;
                };
                let instruction = module.instruction(user.id)?;
                let is_phi = instruction.opcode == Opcode::Phi;
                let visited = entered.contains(&user.id);
                let outside = !blocks.contains(&instruction.parent);
                let pending_use = CounterUse {
                    user: user.id,
                    operand: value,
                    slots: user.slots,
                    expression: expression.clone(),
                    post_increment: false,
                };
                events.push(Event::Users {
                    value,
                    expression,
                    users,
                });
                if is_phi && visited {
                    continue;
                }
                if visited || outside && is_phi {
                    uses.push(pending_use);
                } else {
                    events.push(Event::AfterChild(pending_use));
                    events.push(Event::Enter(user.id));
                }
            }
            Event::AfterChild(use_) => {
                if !results.pop().expect("child result") {
                    uses.push(use_);
                }
            }
            Event::Finish => results.push(true),
            Event::Discard => {
                results.pop().expect("root result");
            }
        }
    }
    *processed = entered;
    Ok(uses)
}
struct User {
    id: InstructionId,
    slots: Vec<OperandId>,
}
/// The position of each instruction of the function in layout order, by the instruction's
/// creation index: this is made for every collection, where hashing every handle of a large
/// function showed up as a cost of its own. The table covers the span of the function's
/// creation indices only, allocated once: a table of the whole module, grown as it was
/// filled, cost as much as the module was large for every collection.
struct Positions {
    first: usize,
    table: Vec<usize>,
}
impl Positions {
    /// A table for the creation indices `low..=high`.
    fn new(span: Option<(usize, usize)>) -> Self {
        let (first, len) = span.map_or((0, 0), |(low, high)| (low, high - low + 1));
        Positions {
            first,
            table: vec![usize::MAX; len],
        }
    }
    /// `id` is an instruction of the function, in the span.
    fn set(&mut self, id: InstructionId, position: usize) {
        self.table[id.creation_index() - self.first] = position;
    }
    /// `None` for an instruction that is not of the function.
    fn get(&self, id: InstructionId) -> Option<usize> {
        id.creation_index()
            .checked_sub(self.first)
            .and_then(|index| self.table.get(index))
            .copied()
            .filter(|&position| position != usize::MAX)
    }
}
fn ordered_users(
    module: &Module,
    value: ValueId,
    positions: &Positions,
) -> Result<Vec<User>, RecurrenceError> {
    let mut users: Vec<User> = Vec::new();
    let mut indices = HashMap::default();
    for use_ in module.value_uses(value)? {
        let OperandOwner::Instruction(id) = use_.owner else {
            continue;
        };
        if positions.get(id).is_none() {
            return Err(IrError::CrossFunction.into());
        }
        let index = *indices.entry(id).or_insert_with(|| {
            users.push(User {
                id,
                slots: Vec::new(),
            });
            users.len() - 1
        });
        users[index].slots.push(use_.operand);
    }
    for user in &mut users {
        user.slots
            .sort_by_key(|&slot| module.operand(slot).expect("validated use").index);
    }
    users.sort_by_key(|user| std::cmp::Reverse(positions.get(user.id)));
    Ok(users)
}
enum Event {
    Enter(InstructionId),
    Users {
        value: ValueId,
        expression: Expression,
        users: std::vec::IntoIter<User>,
    },
    AfterChild(CounterUse),
    Finish,
    Discard,
}
