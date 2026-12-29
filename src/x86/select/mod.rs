//! x86 instruction selection (Python's `x86/isel/__init__.py` with the generic framework of
//! `isel/isel.py`): legalized generic MIR in, x86 machine MIR out.
//!
//! Selection does not rewrite in place. It builds a new function and selects what the terminators
//! demand: a worklist of operands waiting for the new value of a source value, and of operands
//! waiting for the new state of a source instruction. A rule selects one source value or
//! instruction and returns the new value, a [`Selected::Forward`] to another source value, or
//! nothing. Blocks and their arguments are made when first needed, so the order of the worklists
//! is the order of the output's blocks and operations, and must follow Python's.
use crate::bytes::{ByteStrExt, ByteString};
use crate::hash::HashMap;
use crate::ir::{BlockId, OperandId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::mir::generic::{Arbitrary, GenericProps};
use crate::mir::state::optional_input_state;
use crate::mir::{
    BlockProperties, ClassConstraint, Context, FixedRegister, GenericOp, MIFunction, Module,
    OperationProperties, Type, add_mi_operand, new_mi_operation,
};
use crate::x86::abi::{CallingConvention, Location};
use crate::x86::extension_analysis::{KnownExtensions, x86_extension_rule};
use crate::x86::policy::X86Policy;
use crate::x86::registers::*;
use std::collections::VecDeque;

mod address;
mod aggregate;
mod arithmetic;
mod atomics;
mod bitwise;
mod bmi;
mod cache_state;
mod calls;
mod carry;
mod carryterm;
pub(crate) mod compare;
mod constants;
mod control;
mod conversions;
mod counters;
mod divisibility;
mod divrem;
mod dynamic_stack;
pub(crate) use atomics::native_atomic_rmw;
pub(crate) use dynamic_stack::save_stack_around_invokes;
mod exceptions;
mod extension;
mod fcmp;
mod floating;
mod fma;
mod fold;
mod fp80;
mod frame_intrinsics;
mod funnel;
pub(crate) mod gather;
mod inline_asm;
mod intrinsics;
mod jump_table;
mod latency_folds;
mod lifetime;
mod loops;
mod mask_groups;
mod memory;
mod memory_arguments;
mod rmw;
mod rounding;
mod rules;
mod shifts;
mod shuffle_plan;
mod simd;
mod string_compare;
mod system;
mod tls;
mod umul;
mod varargs;
mod vectorpack;
mod vectors;
pub(crate) mod vectorshift;
mod vex;
mod ymmshuffle;
mod zmm;

/// What a rule makes of a source value or instruction.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Selected {
    /// The new value (or state).
    Value(ValueId),
    /// Select this source value instead.
    Forward(ValueId),
    /// A terminator that hands on no state.
    Nothing,
}

enum Work {
    /// An operand waiting for the new value of a source value.
    Value { operand: OperandId, source: ValueId },
    /// An operand waiting for the new state of a source instruction (none: a terminator to select).
    State {
        operand: Option<OperandId>,
        instruction: OperationId,
    },
}

/// A callee-saved register's value at entry and the argument that returns it at exit.
#[derive(Clone, Copy, Debug)]
pub struct CalleeSaved {
    /// The register, by its name in [`CALLEE_SAVED`].
    pub name: &'static str,
    pub entry: ValueId,
    pub exit: ValueId,
}

pub struct Selector<'a> {
    pub cx: &'a mut Context,
    pub source: &'a MIFunction,
    /// Lookup only. ABI materialization visits the calls in the plan's original order.
    call_conventions: HashMap<OperationId, &'a CallingConvention>,
    pub function: MIFunction,
    pub policy: X86Policy,
    pub layout: crate::llvm_ir::DataLayout,
    pub data: Option<&'a crate::llvm_ir::Module>,
    /// Pointer sums guaranteed to materialize (Python's `protected_addresses`).
    pub protected: crate::hash::HashSet<ValueId>,
    /// The loads that open shared pointer sums of their block for latency, by the sums
    /// (Python's `latency_address_folds`).
    pub latency_folds: HashMap<OperationId, crate::hash::HashSet<ValueId>>,
    /// The frame slot of each static alloca, by index in `slots`.
    alloca_slots: HashMap<OperationId, usize>,
    /// The states of the source that its entry reaches, once an alloca needs them
    /// (`lifetime::reachable_states`).
    source_states: std::cell::OnceCell<crate::hash::HashSet<ValueId>>,
    /// The incoming argument slot at each offset from the stack pointer of the entry, by offset
    /// and size: one slot for the load of an argument and the store of a tail call forwarding
    /// stack arguments there ([`Selector::incoming_slot`]).
    pub incoming_slots: HashMap<(i64, i64), usize>,
    /// The entry's values of argument registers no named argument takes, for `va_start` and a
    /// musttail call forwarding variadic arguments.
    pub received_registers: HashMap<String, ValueId>,
    /// Where each argument passed on the stack arrived: a tail call passing it on at the same
    /// place leaves it there.
    pub stack_arguments: HashMap<ValueId, Location>,
    /// The frame slots selection made. They are named, ordered and entered in the function when
    /// it is finished, in the order the printer first reaches them.
    slots: Vec<memory::Slot>,
    frame_setup: Option<ValueId>,
    /// The labels of the new function's blocks, which are made unique (`name`, `name.0`, ...).
    block_names: crate::hash::HashSet<ByteString>,
    /// The state each operation stands at, a barrier for local patterns
    /// (`fold::standing_states`); state wiring follows MIR operands.
    standing: HashMap<OperationId, Option<ValueId>>,
    /// Local source DAG depths, populated only on exhausting a carry search.
    carry_depths: HashMap<OperationId, i64>,
    /// Selecting 256-bit vectors (the operation in hand works on YMM registers).
    pub ymm: bool,
    /// Selecting 512-bit vectors: they take their EVEX forms of ZMM registers (`zmm_form()`);
    /// `ymm` is off then.
    pub zmm: bool,
    /// The mask register of each compare, or logic of masks, selected into one, which the readers
    /// of its mask share (`compare_into_mask()`, `mask_group_register()`).
    pub mask_registers: HashMap<OperationId, ValueId>,
    /// Whether each mask seen so far lives in a mask register (`mask_groups`).
    mask_groups: HashMap<ValueId, bool>,
    /// Lines of the constant pool the selection made.
    pool_entries: Vec<String>,
    divrem_pairs: HashMap<OperationId, divrem::DivisionPair>,
    /// The selected members of each wide integer or struct value.
    pub aggregate_parts: HashMap<ValueId, Vec<ValueId>>,
    /// The frame slot an invoke's result too large for the registers comes back in, or a pointer
    /// into it, loaded at the start of its normal destination (`select_invoke`).
    invoke_result_slots: HashMap<OperationId, calls::ResultMemory>,
    /// A state argument whose readers are to read another state instead, but for the one
    /// operand that defines that state from it: the loads at the start of an invoke's normal
    /// destination, which the destination's other operations follow.
    state_substitutes: Vec<(ValueId, OperandId, ValueId)>,
    /// The `INLINEASM_BR` terminators of `callbr`, whose results go to their successors'
    /// arguments once all is selected (`inline_asm.rs`).
    asm_gotos: Vec<OperationId>,
    /// The sum and the flags of each carry chain link selected.
    carry_links: HashMap<OperationId, (ValueId, ValueId)>,
    loops: Option<loops::SourceLoops>,
    /// The parameter that carries the `sret` pointer, which SysV returns in RAX.
    pub sret_index: Option<usize>,
    /// The pointer a result in memory is stored through (the hidden first argument).
    pub return_pointer: Option<ValueId>,
    /// The low half of each `umul_high`'s product, from the same instruction.
    full_products: HashMap<OperationId, ValueId>,
    /// The flags of the instruction on memory that computed a value, for its comparisons.
    pub memory_flags: HashMap<ValueId, ValueId>,
    /// The flags of a comparison several users in its block share.
    extensions: KnownExtensions,
    pub shared_flags: HashMap<OperationId, (crate::x86::operands::CondCode, ValueId)>,
    pub convention: CallingConvention,
    pub entry: BlockId,
    pub exit: BlockId,
    pub entry_state: ValueId,
    pub arguments: Vec<ValueId>,
    pub return_values: Vec<ValueId>,
    pub callee_saves: Vec<CalleeSaved>,
    /// The operations selected for each dynamic alloca, stacksave, stackrestore and call area,
    /// whose state chain they take (`dynamic_stack`).
    stack_state_chains: HashMap<OperationId, Vec<OperationId>>,
    /// The reads and writes of RSP of each of them, in program order.
    stack_accesses: HashMap<OperationId, Vec<dynamic_stack::StackAccess>>,
    /// The state operand of the first argument store of each call using the fixed outgoing
    /// area, in selection order (`calls::order_outgoing_stack_arguments`).
    stack_argument_starts: Vec<(OperationId, OperandId)>,
    /// Whether the function is variadic, and what its `va_start` fills the `va_list` with.
    pub variadic: bool,
    /// The declared result type.
    pub declared_result: Option<crate::mir::LlvmType>,
    /// Whether a parameter of the function is passed by value in memory.
    pub own_byval: bool,
    /// The frame slot of the scratch memory of the x87 pseudos, made on first use.
    fp80_scratch: Option<usize>,
    /// The bits of each extended-precision constant selected, in selection order, for
    /// `fold_direct_inputs` (Python's `ctx.fp80_constants`).
    fp80_constants: Vec<(ValueId, u128)>,
    varargs: Option<varargs::VarArgs>,
    value_map: HashMap<ValueId, ValueId>,
    block_map: HashMap<BlockId, BlockId>,
    state_map: HashMap<OperationId, Selected>,
    worklist: VecDeque<Work>,
    low_priority: VecDeque<Work>,
    /// The one `arbitrary` value of each register class, and under `None` of the state type.
    /// The function's `arbitrary_state`, once selection needs it.
    arbitrary_state: Option<ValueId>,
    state_joins: HashMap<ValueId, ValueId>,
}

pub type Result<T> = std::result::Result<T, String>;

/// The registers that are callee-saved: the stack pointer and the six that stay.
pub const CALLEE_SAVED: [&str; 7] = ["rsp", "rbx", "rbp", "r12", "r13", "r14", "r15"];
/// What a preserve_none function keeps for its caller: RBP alone, and RSP.
pub const PRESERVE_NONE_CALLEE_SAVED: [&str; 2] = ["rsp", "rbp"];

fn register(name: &str) -> Register {
    Register::by_text_name(name).unwrap_or_else(|| panic!("unknown register '{name}'"))
}

fn fixed(name: &str) -> Type {
    Type::Register(FixedRegister {
        register: register(name),
        subregister: None,
        early_clobber: false,
    })
}

/// Give each read of an undef or poison its own definition, in the reader's block (Python
/// `_split_undefined_reads`). Generic undef may differ at each read, so this changes nothing;
/// selection then makes one `arbitrary` instance per read there, uncommitted and never live.
fn split_undefined_reads(cx: &mut Context, function: &MIFunction) {
    let undefined = [GenericOp::Arbitrary, GenericOp::Undef, GenericOp::Poison].map(|o| o.id());
    for block in function.blocks(cx).to_vec() {
        for operation in cx.block(block).operations().to_vec() {
            if !cx.operation_exists(operation)
                || !undefined.contains(&cx.opcode(operation))
                || cx.operation(operation).results().len() != 1
            {
                continue;
            }
            let result = cx.operation(operation).results()[0];
            let uses = cx.value(result).uses().to_vec();
            if uses.len() == 1 && memory::reader_block(cx, uses[0]) == Some(block) {
                continue;
            }
            let name = cx.operation(operation).name;
            let properties = cx
                .properties::<OperationProperties>(operation)
                .expect("MIR properties")
                .clone();
            let ty = cx.value(result).ty.clone();
            for use_ in uses {
                let reader = memory::reader_block(cx, use_).expect("a placed reader");
                let copy = cx.add_operation(reader, name, properties.clone());
                let copied = cx.add_result(copy, ty.clone());
                cx.move_operation(copy, reader, 0);
                cx.set_operand(use_, Some(copied));
            }
            cx.invalidate_operation(operation);
        }
    }
}

/// Select the instructions of function `index` of the module.
pub fn select_x86_instructions(
    module: &mut Module,
    index: usize,
    overrides: &crate::x86::policy::PolicyOverrides,
) -> Result<()> {
    crate::isel::phases::GenericPhase::ScalarCarriers
        .require(&module.functions[index], "x86_select_instructions")?;
    let mut policy = X86Policy::for_function(module, index)?;
    overrides.apply(&mut policy);
    let layout = crate::isel::rewrite::module_layout(&module.target, module.data.as_ref());
    let Module {
        contexts,
        functions,
        data,
        ..
    } = module;
    let context = &mut contexts[index];
    let source = &functions[index];
    let plan = source
        .abi_plan
        .as_ref()
        .ok_or("x86 selection requires an ABI plan")?;
    let mut sret_index = None;
    let mut own_byval = false;
    let convention = match plan.function.clone() {
        Some(convention) => convention,
        None => {
            let unplanned = || {
                format!(
                    "x86 selection: this function's calling convention is not planned yet ({})",
                    plan.unplanned
                )
            };
            // As Python, whatever the plan left out, the convention selection decides is the C
            // one for the signature (also for a function of another convention).
            let (result, parameters, variadic, attributes) =
                plan.signature.clone().ok_or_else(unplanned)?;
            crate::x86::abi::convention_rules(plan.calling_convention, false)?;
            if variadic && plan.calling_convention == crate::x86::abi::PRESERVE_NONE {
                return Err("Unsupported variadic preserve_none function".into());
            }
            let (byval, sret) = if attributes {
                memory_arguments::declared_memory_arguments(
                    data.as_ref(),
                    &layout,
                    &source.name,
                    parameters.len(),
                )
                .map_err(|reason| format!("{} [{reason}]", unplanned()))?
            } else {
                (Vec::new(), None)
            };
            let nest = if attributes {
                memory_arguments::declared_nest_index(data.as_ref(), &source.name)?
            } else {
                None
            };
            sret_index = sret;
            own_byval = byval.iter().any(Option::is_some);
            crate::mir::with_identified_types(data.as_ref(), || {
                crate::x86::abi::decide_calling_conv_full(
                    &result,
                    &parameters,
                    crate::x86::vector_policy::vector_register_bits(&policy),
                    &byval,
                    sret.is_some(),
                    nest,
                    plan.calling_convention,
                    false,
                    variadic,
                )
            })
            .map_err(|reason| {
                // Python's own refusals of a convention's rules come as they are.
                if reason.starts_with("Unsupported preserve_none") {
                    reason
                } else {
                    format!("{} [{reason}]", unplanned())
                }
            })?
        }
    };
    split_undefined_reads(context, source);
    // Selection enters the blocks from their successors: the order of the edges is that of the
    // blocks it makes.
    crate::mir::definition_order::sort_incoming_edges(context, source);
    let mut selector = Selector::begin(context, source, policy, convention, layout, data.as_ref());
    selector.call_conventions.reserve(plan.calls.len());
    for (call, planned) in &plan.calls {
        selector
            .call_conventions
            .entry(*call)
            .or_insert(&planned.convention);
    }
    debug_assert_eq!(
        selector.call_conventions.len(),
        plan.calls.len(),
        "duplicate ABI call plan"
    );
    if selector.policy.isel_am_latency_folds {
        selector.latency_folds = selector.latency_address_folds();
    }
    selector.sret_index = sret_index;
    selector.variadic = plan.signature.as_ref().is_some_and(|s| s.2);
    selector.declared_result = plan.signature.as_ref().map(|s| s.0.clone());
    selector.own_byval = own_byval;
    let function = crate::mir::with_identified_types(data.as_ref(), || -> Result<MIFunction> {
        selector.select()?;
        selector.finish()
    })?;
    functions[index] = function;
    Ok(())
}

impl<'a> Selector<'a> {
    /// A selector for `source`, with the entry and exit blocks of the new function and their
    /// arguments made (Python's `isel_begin_function`).
    fn begin(
        cx: &'a mut Context,
        source: &'a MIFunction,
        policy: X86Policy,
        convention: CallingConvention,
        layout: crate::llvm_ir::DataLayout,
        data: Option<&'a crate::llvm_ir::Module>,
    ) -> Self {
        let mut function = MIFunction::new(cx, source.name.clone());
        function.attributes = source.attributes.clone();
        function.policy = source.policy.clone();
        function.section_prefix = source.section_prefix.clone();
        function.profile_counts = source.profile_counts;
        function.personality = source.personality.clone();
        function.block_addresses = source.block_addresses.clone();
        function.debug = source.debug.clone();
        for property in [
            crate::mir::FunctionProperty::Profiled,
            crate::mir::FunctionProperty::NeverEntered,
            crate::mir::FunctionProperty::HotEntry,
            crate::mir::FunctionProperty::Cold,
        ] {
            if source.properties.contains(&property) {
                function.properties.insert(property);
            }
        }
        function.constant_pool = source.constant_pool.clone();
        let region = function.body;
        let entry = cx.add_block(region, "entry", BlockProperties::default());
        let exit = cx.add_block(region, "exit", BlockProperties::default());
        let source_entry = source.entry(cx).expect("a source entry block");
        let source_exit = source.exit(cx).expect("a source exit block");
        let entry_state = cx.add_argument(entry, Type::State);
        cx.add_argument(exit, Type::State);
        let mut arguments = Vec::new();
        for location in &convention.argument_locations {
            if let Location::Register(name) = location {
                arguments.push(cx.add_argument(entry, fixed(name)));
            }
        }
        let mut return_values = Vec::new();
        for (index, name) in convention.return_values.iter().enumerate() {
            // The result keeps the register constraint its source argument had.
            let source_type = cx
                .block(source_exit)
                .arguments()
                .get(index + 1)
                .map(|&argument| cx.value(argument).ty.clone());
            let constraint = match source_type {
                Some(Type::Fixed(_, constraint)) => {
                    let register = Register::by_text_name(&constraint.register);
                    register
                        .map(|register| {
                            Type::Register(FixedRegister {
                                register,
                                subregister: None,
                                early_clobber: false,
                            })
                        })
                        .unwrap_or_else(|| fixed(name))
                }
                _ => fixed(name),
            };
            return_values.push(cx.add_argument(exit, constraint));
        }
        let mut callee_saves = Vec::new();
        let saved: &[&str] = if convention.preserve_none {
            &PRESERVE_NONE_CALLEE_SAVED
        } else {
            &CALLEE_SAVED
        };
        for &name in saved {
            let entry_argument = cx.add_argument(entry, fixed(name));
            let exit_argument = cx.add_argument(exit, fixed(name));
            callee_saves.push(CalleeSaved {
                name,
                entry: entry_argument,
                exit: exit_argument,
            });
        }
        let mut block_map = HashMap::default();
        block_map.insert(source_entry, entry);
        crate::mir::pseudo_probe::append_block_probes(cx, entry, source_entry);
        let standing = fold::standing_states(cx, source);
        let divrem_pairs = divrem::division_pairs(cx, source);
        let protected = if policy.isel_am_protect {
            address::protected_addresses(cx, source)
        } else {
            Default::default()
        };
        Self {
            cx,
            source,
            function,
            policy,
            layout,
            data,
            call_conventions: HashMap::default(),
            protected,
            latency_folds: HashMap::default(),
            alloca_slots: HashMap::default(),
            incoming_slots: HashMap::default(),
            received_registers: HashMap::default(),
            stack_arguments: HashMap::default(),
            slots: Vec::new(),
            frame_setup: None,
            block_names: ["entry", "exit"]
                .into_iter()
                .map(ByteString::from)
                .collect(),
            standing,
            carry_depths: HashMap::default(),
            ymm: false,
            zmm: false,
            mask_registers: HashMap::default(),
            mask_groups: HashMap::default(),
            pool_entries: Vec::new(),
            divrem_pairs,
            aggregate_parts: HashMap::default(),
            source_states: std::cell::OnceCell::new(),
            invoke_result_slots: HashMap::default(),
            state_substitutes: Vec::new(),
            asm_gotos: Vec::new(),
            carry_links: HashMap::default(),
            loops: None,
            sret_index: None,
            return_pointer: None,
            full_products: HashMap::default(),
            memory_flags: HashMap::default(),
            shared_flags: HashMap::default(),
            extensions: KnownExtensions::new(x86_extension_rule).without_block_arguments(),
            convention,
            entry,
            exit,
            entry_state,
            arguments,
            return_values,
            callee_saves,
            stack_state_chains: HashMap::default(),
            stack_accesses: HashMap::default(),
            stack_argument_starts: Vec::new(),
            variadic: false,
            declared_result: None,
            own_byval: false,
            fp80_scratch: None,
            fp80_constants: Vec::new(),
            varargs: None,
            value_map: HashMap::default(),
            block_map,
            state_map: HashMap::default(),
            worklist: VecDeque::new(),
            low_priority: VecDeque::new(),
            arbitrary_state: None,
            state_joins: HashMap::default(),
        }
    }

    fn finish(mut self) -> Result<MIFunction> {
        self.pass_asm_goto_results();
        self.thread_stack_pointer();
        self.order_outgoing_stack_arguments();
        self.fold_direct_inputs()?;
        // Give the provisional slot names their objects before walking
        // frame references, including addresses inside asm templates.
        self.register_frame_slots();
        if !self.function.stack_objects.is_empty() {
            let references = crate::x86::stack_ssa::stack_addresses(self.cx, &self.function)?;
            crate::x86::stack_ssa::discard_unused_lifetimes(self.cx, &references);
        }
        self.substitute_states();
        crate::mir::dead_code::remove_unused_block_arguments(self.cx, &self.function);
        if !self.pool_entries.is_empty() {
            let mut pool = self.function.constant_pool.take().unwrap_or_default();
            for line in std::mem::take(&mut self.pool_entries) {
                if !pool.is_empty() {
                    pool.push('\n');
                }
                pool.push_str(&line);
            }
            self.function.constant_pool = Some(pool);
        }
        self.prune_constant_pool();
        self.select_vex()?;
        self.function.type_infos = self.function_type_infos();
        Ok(self.function)
    }

    /// Drop the constants whose only users were absorbed during selection: those no final
    /// address refers to.
    fn prune_constant_pool(&mut self) {
        let Some(pool) = self.function.constant_pool.clone() else {
            return;
        };
        let mut symbols = crate::hash::HashSet::default();
        for block in self.function.blocks(self.cx).to_vec() {
            for operation in self.cx.block(block).operations().to_vec() {
                let Some(properties) = self.cx.properties::<OperationProperties>(operation) else {
                    continue;
                };
                for value in properties.fields() {
                    use crate::x86::operands::{AddressTarget, PropValue};
                    let constant = match value {
                        PropValue::Mem(address) => address.address.as_ref(),
                        PropValue::Address(constant) => Some(constant),
                        _ => None,
                    };
                    if let Some(constant) = constant
                        && let AddressTarget::Symbol(name) = &constant.target
                    {
                        symbols.insert(name.clone());
                    }
                }
            }
        }
        let kept: Vec<&str> = pool
            .lines()
            .filter(|line| {
                let Some(rest) = line.trim_start().strip_prefix('@') else {
                    return true;
                };
                let name = match rest.strip_prefix('"') {
                    Some(quoted) => quoted.split('"').next().unwrap_or(""),
                    None => rest.split([' ', '=']).next().unwrap_or(""),
                };
                symbols.contains(name.as_bytes())
            })
            .collect();
        self.function.constant_pool = if kept.is_empty() {
            None
        } else {
            Some(kept.join("\n"))
        };
    }

    // The framework (Python's isel/isel.py).

    pub fn map_value(&mut self, source: ValueId, value: ValueId) {
        self.value_map.insert(source, value);
    }

    pub fn map_state(&mut self, instruction: OperationId, state: Selected) {
        self.state_map.insert(instruction, state);
    }

    /// A block of the new function that no source block stands for, before the exit; its label
    /// made unique like those of the others.
    pub fn new_block_before_exit(
        &mut self,
        base: ByteString,
        properties: BlockProperties,
    ) -> BlockId {
        let mut label = base.clone();
        let mut counter = 0;
        while self.block_names.contains(&label) {
            label = base.with_suffix(format_args!(".{counter}"));
            counter += 1;
        }
        self.block_names.insert(label.clone());
        let block = self.cx.add_block(self.function.body, label, properties);
        let blocks = self.function.blocks(self.cx).to_vec();
        let mut order: Vec<BlockId> = blocks.into_iter().filter(|&b| b != block).collect();
        let position = order.len() - 1;
        order.insert(position, block);
        self.cx.reorder_blocks(self.function.body, order);
        block
    }

    /// The new block for a source block, made before the exit on first use.
    pub fn block(&mut self, source_block: BlockId) -> BlockId {
        if let Some(&block) = self.block_map.get(&source_block) {
            return block;
        }
        let source = self.cx.block(source_block);
        let mut label = source.label.clone();
        let mut counter = 0;
        while self.block_names.contains(&label) {
            label = source.label.with_suffix(format_args!(".{counter}"));

            counter += 1;
        }
        self.block_names.insert(label.clone());
        let properties = BlockProperties {
            cold: source.properties.selected_details(),
            no_edge_hoist: source.properties.no_edge_hoist,
            landing_pad: source.properties.landing_pad,
            abnormal_entry: source.properties.abnormal_entry,
            ..BlockProperties::default()
        };
        let block = self.cx.add_block(self.function.body, label, properties);
        // Before the exit block, the last one before this block was added.
        self.cx.move_last_block_back(self.function.body, block);
        self.block_map.insert(source_block, block);
        block
    }

    /// The block of a source instruction.
    pub fn parent(&mut self, instruction: OperationId) -> BlockId {
        let source_block = self
            .cx
            .operation(instruction)
            .block
            .expect("a placed instruction");
        self.block(source_block)
    }

    /// Whether the value belongs to the new function.
    pub fn is_selected(&self, value: ValueId) -> bool {
        self.cx
            .value_block(value)
            .is_some_and(|block| self.cx.block(block).parent == self.function.body)
    }

    pub fn enqueue_terminator(&mut self, instruction: OperationId) {
        self.worklist.push_back(Work::State {
            operand: None,
            instruction,
        });
    }

    fn enqueue_state_value(&mut self, operand: OperandId, instruction: OperationId) {
        self.low_priority.push_back(Work::State {
            operand: Some(operand),
            instruction,
        });
    }

    /// Set `operand` to the new value of `source` if it exists, else wait for it.
    pub fn set_or_enqueue(&mut self, operand: OperandId, source: ValueId) {
        match self.value_map.get(&source) {
            Some(&value) => self.cx.set_operand(operand, Some(value)),
            None => self.worklist.push_back(Work::Value { operand, source }),
        }
    }

    /// Resolve the operands a builder left empty.
    pub fn resolve(&mut self, built: &crate::x86::builder::Built) -> Result<()> {
        for pending in &built.pending {
            if pending.state {
                self.set_or_enqueue_state(pending.operand, pending.source)?;
            } else {
                self.set_or_enqueue(pending.operand, pending.source);
            }
        }
        Ok(())
    }

    // State.

    /// The new state a state value of the source stands for: a block argument's, a join made
    /// here, the one `arbitrary` state, or another instruction to select first.
    fn state_ref_value(&mut self, reference: ValueId) -> Result<Selected> {
        match self.cx.value(reference).owner {
            ValueProducer::Block(source_block) => {
                self.enqueue_predecessors(source_block);
                Ok(Selected::Value(self.add_block_arguments(source_block)?))
            }
            ValueProducer::Operation(operation) => {
                let opcode = self.cx.opcode(operation);
                if opcode == GenericOp::ArbitraryState.id() {
                    return Ok(Selected::Value(self.arbitrary_state()));
                }
                if opcode != GenericOp::StateJoin.id() {
                    return Ok(Selected::Forward(reference));
                }
                if let Some(&known) = self.state_joins.get(&reference) {
                    return Ok(Selected::Value(known));
                }
                let source_block = self.cx.operation(operation).block.expect("a placed join");
                let block = self.block(source_block);
                let join = new_mi_operation(
                    self.cx,
                    block,
                    GenericOp::StateJoin,
                    OperationProperties::default(),
                );
                let result = self.cx.add_result(join, Type::State);
                self.state_joins.insert(reference, result);
                let inputs: Vec<ValueId> = self
                    .cx
                    .operation(operation)
                    .operands()
                    .iter()
                    .map(|&o| self.cx.operand(o).value.expect("a join input"))
                    .collect();
                for input in inputs {
                    let operand = add_mi_operand(self.cx, join, None, Some(Type::State));
                    self.set_or_enqueue_state(operand, input)?;
                }
                Ok(Selected::Value(result))
            }
        }
    }

    pub fn set_or_enqueue_state(&mut self, operand: OperandId, reference: ValueId) -> Result<()> {
        match self.state_ref_value(reference)? {
            Selected::Forward(source) => {
                let ValueProducer::Operation(owner) = self.cx.value(source).owner else {
                    return Err("a forwarded state is an instruction's".into());
                };
                self.enqueue_state_value(operand, owner);
            }
            Selected::Value(state) => self.cx.set_operand(operand, Some(state)),
            Selected::Nothing => unreachable!("a state reference is never nothing"),
        }
        Ok(())
    }

    /// The state an instruction reads, or the `arbitrary` one when it reads none.
    pub fn state_input(&mut self, instruction: OperationId) -> ValueId {
        match optional_input_state(self.cx, instruction) {
            Some(state) => state,
            None => self.arbitrary_state(),
        }
    }

    /// A state value nothing is ordered after: the function's one `arbitrary_state`. What reads
    /// memory that never changes, the constant pool, takes it, and is then free to move and to
    /// be recreated.
    pub fn arbitrary_state(&mut self) -> ValueId {
        if let Some(value) = self.arbitrary_state {
            return value;
        }
        let operation = new_mi_operation(
            self.cx,
            self.entry,
            GenericOp::ArbitraryState,
            OperationProperties::new(GenericProps::Plain(crate::mir::generic::Plain)),
        );
        let value = self.cx.add_result(operation, Type::State);
        self.arbitrary_state = Some(value);
        value
    }

    /// Bits nobody chose, of `class`, for reads in `block` (Python `isel_undef_value`): a fresh
    /// `arbitrary` there. It stays uncommitted, never live, while one read in `block` is all it
    /// has.
    /// The function's callee-saved register `name`, which a preserve_none function keeps
    /// only for RSP and RBP.
    pub fn callee_saved(&self, name: &str) -> Option<&CalleeSaved> {
        self.callee_saves.iter().find(|saved| saved.name == name)
    }

    pub fn undef_value(&mut self, class: RegisterClass, block: BlockId) -> ValueId {
        let operation = new_mi_operation(
            self.cx,
            block,
            GenericOp::Arbitrary,
            OperationProperties::new(GenericProps::Arbitrary(Arbitrary {
                register_class: Some(class),
            })),
        );
        self.cx
            .add_result(operation, Type::Class(ClassConstraint::new(class)))
    }

    // Blocks.

    fn enqueue_predecessors(&mut self, source_block: BlockId) {
        let predecessors: Vec<BlockId> = self
            .cx
            .block(source_block)
            .incoming()
            .iter()
            .map(|&edge| self.cx.edge(edge).source)
            .collect();
        for mut predecessor in predecessors {
            // A landing pad follows its invoke, which asks for it (`select_invoke`).
            let pad = self.cx.block(predecessor);
            if pad.properties.landing_pad
                && let Some(&edge) = pad.incoming().first()
            {
                predecessor = self.cx.edge(edge).source;
            }
            let terminator = self
                .cx
                .block(predecessor)
                .terminator()
                .expect("a terminator");
            self.enqueue_terminator(terminator);
        }
    }

    /// Give the new block of `source_block` its arguments (the state, then one per source
    /// argument); the first argument is the state.
    pub fn add_block_arguments(&mut self, source_block: BlockId) -> Result<ValueId> {
        let block = self.block(source_block);
        if let Some(&first) = self.cx.block(block).arguments().first() {
            // The entry block's state is the one its incoming loads left.
            return Ok(if block == self.entry {
                self.entry_state
            } else {
                first
            });
        }
        let state = self.cx.add_argument(block, Type::State);
        if self.cx.block(source_block).properties.landing_pad {
            self.landing_pad_arguments(source_block, block)?;
            return Ok(state);
        }
        if self.cx.block(source_block).properties.abnormal_entry
            && !crate::mir::returns_twice::is_dispatch(self.cx, source_block)
        {
            self.arrival_arguments(source_block, block)?;
            return Ok(state);
        }
        let arguments: Vec<ValueId> = self
            .cx
            .block(source_block)
            .arguments()
            .get(1..)
            .unwrap_or(&[])
            .to_vec();
        for argument in arguments {
            self.parameter_block_arguments(block, argument)?;
        }
        Ok(state)
    }

    /// The block arguments a phi selects to: one per scalar part.
    pub fn parameter_block_arguments(&mut self, block: BlockId, argument: ValueId) -> Result<()> {
        let source_type = crate::isel::rewrite::matchers::value_type(self.cx, argument);
        if let Some(members) = crate::x86::abi::scalar_parts(&source_type) {
            // One argument per member of a wide integer or struct.
            let mut parts = Vec::new();
            for member in members {
                let class = aggregate::part_class(&member);
                parts.push(
                    self.cx
                        .add_argument(block, Type::Class(ClassConstraint::new(class))),
                );
            }
            self.aggregate_parts.insert(argument, parts);
            return Ok(());
        }
        let class = self.register_class_for(&self.cx.value(argument).ty.clone())?;
        let new = self
            .cx
            .add_argument(block, Type::Class(ClassConstraint::new(class)));
        self.map_value(argument, new);
        Ok(())
    }

    /// [`Self::jump_target`] passing `values` to the destination's arguments.
    pub fn jump_target_values(
        &mut self,
        source_block: BlockId,
        source_dest: BlockId,
        values: &[ValueId],
    ) -> Result<()> {
        self.add_block_arguments(source_dest)?;
        let source = self.block(source_block);
        let dest = self.block(source_dest);
        let edge = self.cx.add_successor(source, dest, &[]);
        let state_operand = self.cx.add_operand(OperandOwner::Edge(edge), None);
        self.set_or_enqueue_block_end(state_operand, source_block)?;
        for &value in values {
            let operand = self.cx.add_operand(OperandOwner::Edge(edge), None);
            if self.is_selected(value) {
                self.cx.set_operand(operand, Some(value));
            } else {
                self.set_or_enqueue(operand, value);
            }
        }
        Ok(())
    }

    /// The edge from the new block of `source_block` to that of `source_dest`, carrying the block
    /// end's state and what the destination's arguments take from this predecessor.
    pub fn jump_target(&mut self, source_block: BlockId, source_dest: BlockId) -> Result<()> {
        self.add_block_arguments(source_dest)?;
        let source = self.block(source_block);
        let dest = self.block(source_dest);
        let edge = self.cx.add_successor(source, dest, &[]);
        let state_operand = self.cx.add_operand(OperandOwner::Edge(edge), None);
        self.set_or_enqueue_block_end(state_operand, source_block)?;
        let arguments: Vec<ValueId> = self
            .cx
            .block(source_dest)
            .arguments()
            .get(1..)
            .unwrap_or(&[])
            .to_vec();
        // What the edge passes is decided first (the parts of wide values are selected now), then
        // the operands are added.
        let mut values = Vec::new();
        for argument in arguments {
            let value =
                crate::isel::rewrite::matchers::incoming_value(self.cx, argument, source_block);
            let source_type = crate::isel::rewrite::matchers::value_type(self.cx, argument);
            if crate::x86::abi::scalar_parts(&source_type).is_some() {
                values.extend(self.aggregate_parts(value)?);
            } else {
                values.push(value);
            }
        }
        for value in values {
            let operand = self.cx.add_operand(OperandOwner::Edge(edge), None);
            if self.is_selected(value) {
                self.cx.set_operand(operand, Some(value));
            } else {
                self.set_or_enqueue(operand, value);
            }
        }
        Ok(())
    }

    /// The state at the end of a source block: what its edges hand on.
    pub fn set_or_enqueue_block_end(
        &mut self,
        operand: OperandId,
        source_block: BlockId,
    ) -> Result<()> {
        let state = self.block_end_state(source_block);
        self.set_or_enqueue_state(operand, state)
    }

    /// The state at the end of a source block, as a state of the source graph.
    pub fn block_end_state(&mut self, source_block: BlockId) -> ValueId {
        let outgoing = self.cx.block(source_block).outgoing().to_vec();
        match outgoing.first() {
            Some(&edge) => {
                let first = self.cx.edge(edge).operands()[0];
                self.cx.operand(first).value.expect("a state on the edge")
            }
            None => {
                let terminator = self
                    .cx
                    .block(source_block)
                    .terminator()
                    .expect("a terminator");
                self.state_input(terminator)
            }
        }
    }

    /// Hand the callee-saved registers on to the exit.
    pub fn add_callee_save_return_operands(&mut self, edge: crate::ir::EdgeId) {
        for callee_saved in self.callee_saves.clone() {
            self.cx
                .add_operand(OperandOwner::Edge(edge), Some(callee_saved.entry));
        }
    }

    /// The register class of a value of this type.
    pub fn register_class_for(&self, ty: &Type) -> Result<RegisterClass> {
        use crate::mir::LlvmType;
        match ty {
            Type::Scalar {
                bits, source: None, ..
            }
            | Type::Scalar { bits, .. }
                if *bits == 32 || *bits == 64 =>
            {
                Ok(CLS_GR64)
            }
            Type::Llvm(text) => match LlvmType::from_mir_text(text) {
                LlvmType::Integer(bits) if bits <= 64 => Ok(CLS_GR64),
                LlvmType::Pointer { .. } => Ok(CLS_GR64),
                LlvmType::Float
                | LlvmType::Double
                | LlvmType::X86Fp80
                | LlvmType::Half
                | LlvmType::BFloat => Ok(CLS_VR128),
                LlvmType::Vector { .. } => {
                    let bits = super::select::vectors::vector_bits(&LlvmType::from_mir_text(text))?;
                    Ok(match bits {
                        256 => CLS_VR256,
                        512 => CLS_VR512,
                        _ => CLS_VR128,
                    })
                }
                _ => Err("TODO unhandled type".into()),
            },
            other => Err(format!("no register class for the type {other}")),
        }
    }

    // The loop.

    fn select(&mut self) -> Result<()> {
        self.setup_function_arguments()?;
        let source_blocks: Vec<BlockId> = {
            let blocks = self.source.blocks(self.cx);
            blocks[..blocks.len() - 1].to_vec()
        };
        // Discarded intrinsics are selected first, in program order.
        for &block in &source_blocks {
            for operation in self.cx.block(block).operations().to_vec() {
                if self.cx.opcode(operation) != GenericOp::BuiltinCall.id() {
                    continue;
                }
                let name = crate::isel::rewrite::matchers::callee_name(self.cx, operation)
                    .unwrap_or_default();
                if rules::is_discarded_intrinsic(&name) {
                    self.select_builtin_state(operation)?;
                }
            }
        }
        if dynamic_stack::has_overaligned_call(self.cx, self.data, &self.layout, self.source)? {
            self.function
                .properties
                .insert(crate::mir::FunctionProperty::DynamicStack);
        }
        self.select_dynamic_allocas()?;
        let source_exit = self.source.exit(self.cx).expect("an exit block");
        // The blocks that lead only to the exit first, each with its predecessors; then the rest,
        // for cycles the walks from the exit cannot reach.
        let mut covered = crate::hash::HashSet::default();
        for &block in &source_blocks {
            let outgoing = self.cx.block(block).outgoing().to_vec();
            if outgoing
                .iter()
                .all(|&e| self.cx.edge(e).dest == source_exit)
            {
                let terminator = self.cx.block(block).terminator().expect("a terminator");
                self.enqueue_terminator(terminator);
                self.mark_covered(block, &mut covered);
            }
        }
        for &block in source_blocks.iter().rev() {
            if !covered.contains(&block) {
                let terminator = self.cx.block(block).terminator().expect("a terminator");
                self.enqueue_terminator(terminator);
                self.mark_covered(block, &mut covered);
            }
        }
        while let Some(item) = self
            .worklist
            .pop_front()
            .or_else(|| self.low_priority.pop_front())
        {
            match item {
                Work::Value { operand, source } => self.run_value(operand, source)?,
                Work::State {
                    operand,
                    instruction,
                } => self.run_state(operand, instruction)?,
            }
        }
        Ok(())
    }

    fn mark_covered(&self, root: BlockId, covered: &mut crate::hash::HashSet<BlockId>) {
        let mut pending = vec![root];
        while let Some(block) = pending.pop() {
            if !covered.insert(block) {
                continue;
            }
            pending.extend(
                self.cx
                    .block(block)
                    .incoming()
                    .iter()
                    .map(|&e| self.cx.edge(e).source),
            );
        }
    }

    fn run_value(&mut self, operand: OperandId, source: ValueId) -> Result<()> {
        let mut source_value = source;
        loop {
            let selected = match self.value_map.get(&source_value) {
                Some(&value) => Selected::Value(value),
                None => self.select_value(source_value)?,
            };
            match selected {
                Selected::Forward(next) => source_value = next,
                Selected::Value(value) => {
                    self.map_value(source_value, value);
                    self.cx.set_operand(operand, Some(value));
                    return Ok(());
                }
                Selected::Nothing => return Err("a value rule selected nothing".into()),
            }
        }
    }

    fn run_state(&mut self, operand: Option<OperandId>, instruction: OperationId) -> Result<()> {
        let mut instruction = instruction;
        loop {
            // A terminator is enqueued once per edge into its successors; the map records one
            // that hands on no state as nothing.
            let state = match self.state_map.get(&instruction) {
                Some(&state) => state,
                None => self.select_state(instruction)?,
            };
            match state {
                Selected::Forward(source) => {
                    let ValueProducer::Operation(owner) = self.cx.value(source).owner else {
                        return Err("a forwarded state is an instruction's".into());
                    };
                    instruction = owner;
                }
                other => {
                    self.map_state(instruction, other);
                    if let Some(operand) = operand {
                        let Selected::Value(state) = other else {
                            return Err("state read from a terminator".into());
                        };
                        self.cx.set_operand(operand, Some(state));
                    }
                    return Ok(());
                }
            }
        }
    }

    /// Capture the incoming values before the body can overwrite their registers.
    fn setup_function_arguments(&mut self) -> Result<()> {
        let source_entry = self.source.entry(self.cx).expect("an entry block");
        let arguments: Vec<ValueId> = self
            .cx
            .block(source_entry)
            .arguments()
            .get(1..)
            .unwrap_or(&[])
            .to_vec();
        let mut registers = self.arguments.clone().into_iter();
        let mut locations = self.convention.argument_locations.clone().into_iter();
        let forwards = self.source.blocks(self.cx).iter().any(|&b| {
            self.cx.block(b).operations().iter().any(|&o| {
                self.cx.opcode(o) == GenericOp::Call.id()
                    && crate::isel::rewrite::matchers::call_view(self.cx, o)
                        .is_some_and(|v| v.forwards_variadic_arguments)
            })
        });
        if forwards {
            // What a musttail call forwards arrives with the named arguments.
            let named: Vec<String> = self
                .convention
                .argument_locations
                .iter()
                .filter_map(|l| match l {
                    Location::Register(name) => Some(name.clone()),
                    _ => None,
                })
                .collect();
            for name in calls::VARIADIC_REGISTERS {
                if !named.iter().any(|n| n == name) {
                    self.received_register(name);
                }
            }
        }
        if self.convention.return_pointer {
            let Some(Location::Register(_)) = locations.next() else {
                return Err("a result pointer in a register".into());
            };
            self.return_pointer = registers.next();
        }
        for argument in arguments {
            let ty = crate::isel::rewrite::matchers::value_type(self.cx, argument);
            if let Some(members) = crate::x86::abi::abi_parts(&ty) {
                // A wide integer, struct or array: a value per member, as it arrives.
                let mut parts = Vec::new();
                for _ in &members {
                    match locations.next().ok_or("fewer locations than parts")? {
                        Location::Register(_) => {
                            parts.push(registers.next().expect("an argument value per register"));
                        }
                        Location::Stack(offset) => {
                            let member = members[parts.len()].clone();
                            parts.push(self.incoming_stack_value(offset, &member)?);
                        }
                        // The 16-byte slot of an fp80 or a vector.
                        Location::Block { offset, .. } => {
                            let member = members[parts.len()].clone();
                            parts.push(self.incoming_stack_value(offset, &member)?);
                        }
                    }
                }
                let entry = self.entry;
                let limbs = self.from_abi_parts(&ty, parts, entry)?;
                self.aggregate_parts.insert(argument, limbs);
                continue;
            }
            match locations.next().ok_or("fewer locations than arguments")? {
                Location::Register(_) => {
                    let value = registers.next().expect("an argument value per register");
                    // The value keeps the constraint its source argument had.
                    if let Type::Fixed(_, constraint) = self.cx.value(argument).ty.clone()
                        && let Some(register) = Register::by_text_name(&constraint.register)
                    {
                        self.cx.set_value_type(
                            value,
                            Type::Register(FixedRegister {
                                register,
                                subregister: None,
                                early_clobber: false,
                            }),
                        );
                    }
                    self.map_value(argument, value);
                }
                Location::Stack(offset) => {
                    self.stack_arguments
                        .insert(argument, Location::Stack(offset));
                    let value = self.incoming_stack_value(offset, &ty)?;
                    self.map_value(argument, value);
                }
                Location::Block { offset, .. }
                    if matches!(
                        ty,
                        crate::mir::LlvmType::Vector { .. } | crate::mir::LlvmType::X86Fp80
                    ) =>
                {
                    let value = self.incoming_stack_value(offset, &ty)?;
                    self.map_value(argument, value);
                }
                Location::Block {
                    offset,
                    size,
                    align,
                } => {
                    // The caller copied the memory there: its address is the value.
                    self.stack_arguments.insert(
                        argument,
                        Location::Block {
                            offset,
                            size,
                            align,
                        },
                    );
                    let value = self.incoming_block_address(offset, size, align)?;
                    self.map_value(argument, value);
                }
            }
        }
        self.setup_varargs()
    }
}

/// The machine instruction an operation of the new function is, if it is one.
pub fn memory_opcode(
    cx: &Context,
    operation: OperationId,
) -> Option<crate::x86::instructions::Opcode> {
    crate::mir::x86_instructions::instruction_of(cx, cx.opcode(operation))
}
