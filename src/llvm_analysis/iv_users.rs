//! Interesting counter users for loop strength reduction, over native use links.
use super::recurrence::{Expression, LoopRecurrences, RecurrenceError};
use crate::hash::{HashMap, HashSet};
use crate::llvm_ir::{
    BlockId, FunctionId, InstructionId, IrError, Module, Opcode, OperandId, OperandOwner, Type,
    ValueId,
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
    let positions = Positions::new(module, function)?;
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
/// creation index: this is made for every collection, where hashing or sorting all handles of
/// a large function showed up as a cost of its own. The instructions a function was read with
/// follow each other and are in a table. Those that strength reduction added come after the
/// instructions of the whole module, so a table up to them would grow with the module: what is
/// beyond twice the function's size is in a sorted list.
struct Positions {
    first: usize,
    table: Vec<u32>,
    beyond: Vec<(usize, u32)>,
}
impl Positions {
    const NONE: u32 = u32::MAX;

    fn new(module: &Module, function: FunctionId) -> Result<Self, IrError> {
        let blocks = module.function(function)?.blocks();
        let mut first = usize::MAX;
        let mut count = 0;
        for &block in blocks {
            let instructions = module.block(block)?.instructions();
            count += instructions.len();
            for id in instructions {
                first = first.min(id.creation_index());
            }
        }
        let mut table = vec![Self::NONE; 2 * count];
        let mut beyond = Vec::new();
        let mut position = 0;
        for &block in blocks {
            for &id in module.block(block)?.instructions() {
                let index = id.creation_index();
                match table.get_mut(index - first) {
                    Some(entry) => *entry = position,
                    None => beyond.push((index, position)),
                }
                position += 1;
            }
        }
        beyond.sort_unstable();
        Ok(Positions {
            first,
            table,
            beyond,
        })
    }
    /// `None` for an instruction that is not of the function.
    fn get(&self, id: InstructionId) -> Option<u32> {
        let index = id.creation_index();
        match self.table.get(index.checked_sub(self.first)?) {
            Some(&position) => (position != Self::NONE).then_some(position),
            None => self
                .beyond
                .binary_search_by_key(&index, |&(index, _)| index)
                .ok()
                .map(|entry| self.beyond[entry].1),
        }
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
