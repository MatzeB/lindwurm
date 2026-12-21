//! Ordered generic MIR rewrites selected by operation or callee name (Python's
//! `isel/rewrite.py`).
//!
//! `Rewrites` keeps a chain of rules per operation. Rules for a callee name, exact or by
//! prefix, are tried first for call operations, so a call tries its callee's chain before the
//! other rules of its opcode. Callee keys do not overlap: a name selects at most one of them.
//! The first rule that returns true wins; a declining rule must not mutate MIR. A rule that
//! changes its operation's opcode in place hands it on to the chain of the new opcode, and
//! rules that change opcodes in a cycle are an error.
//!
//! Modules export rules as [`RewriteRule`]s, each with its keys and the name Python knows it
//! by; a client builds its registry from the ones it wants with [`rewrites_of`], which also makes
//! their order explicit and refuses a rule without a key and one given twice for a key. The
//! chains hold the rules, not only their callbacks, so whatever watches a run can tell them apart.
//!
//! [`apply_rewrites`] follows per-block operation snapshots, optionally rescanning the whole
//! function to a fixpoint. [`rewrite_calls`] takes one snapshot of the calls: emitted calls are
//! not revisited, even in new blocks. [`rewrite_operation`] applies the rules to one operation,
//! as a scan would. An erased operation has no rules, so dispatch skips stale snapshot entries
//! by itself.
//!
//! An active [`debug::RewriteDebug`] watches every visit of the runners: statistics, limits and
//! the check of the rule contract. Without one the runners walk the chains directly.
//!
//! Dispatch is by opcode id into a dense table, and a callee's chain is looked up by name once
//! (callee keys are few), so a scan costs one table access per operation.
pub mod builder;
pub mod debug;
pub mod matchers;
pub mod split_block;

use crate::hash::HashMap;
use crate::ir::{BlockId, OpId, OperationId, ValueId};
use crate::llvm_ir;
use crate::mir::{Context, GenericOp, MIFunction};
use std::cell::RefCell;
use std::rc::Rc;

pub use split_block::BlockNames;

/// The data layout of a module: its target's, with the named types of its data.
pub fn module_layout(
    target: &crate::mir::MIRTarget,
    data: Option<&llvm_ir::Module>,
) -> crate::llvm_ir::DataLayout {
    let layout = crate::llvm_parse::parse_data_layout(&target.data_layout).unwrap_or_default();
    match data {
        Some(data) => crate::llvm_ir::DataLayout::for_module_with_default(data, &layout),
        None => layout,
    }
}

/// The fixpoint scans after which [`apply_rewrites`] gives up: twenty times the most that any
/// function of the tests needed (5).
const MAX_SCANS: usize = 100;

/// Function-local state shared by the rules of one run. `X` is what a target adds to it. The
/// block names are made when a rule first asks for them.
pub struct RewriteContext<'a, X = ()> {
    pub context: &'a mut Context,
    pub function: &'a MIFunction,
    /// The module's data, which a rule that calls a new function adds a declaration to.
    pub data: &'a mut Option<llvm_ir::Module>,
    pub extra: X,
    /// The module's initializers as constants, read once for all its functions
    /// (`mir::Module::initializers`), where the caller gives them.
    pub initializers: Option<crate::isel::simplify::context::Initializers>,
    /// Constant pool entries (lines of LLVM text) the rules made, for the function to keep.
    pub new_pool_entries: Vec<String>,
    /// The data layout of the module (its target's, with the data's named types).
    pub layout: crate::llvm_ir::DataLayout,
    names: Option<BlockNames>,
    /// The proofs and limits of the memory queries (`memory_disambiguate`).
    pub disambiguation: crate::isel::memory_disambiguate::DisambiguationPolicy,
    /// What the construction-time simplifier knows of the function, made on first use (Python's
    /// `MIFunction.simplification`).
    pub(crate) construction: Option<crate::isel::generic_simplify::SimplifyEnv>,
}

/// What a rule's extra part of the context caches of the CFG (Python's
/// `RewriteContext.invalidate_cfg`, which the generic context overrides).
pub trait CfgAnalyses {
    /// Discard CFG analyses after a rule changes control flow.
    fn invalidate_cfg(&mut self) {}
}

impl CfgAnalyses for () {}

impl<X: CfgAnalyses> RewriteContext<'_, X> {
    /// Discard CFG analyses after a rule changes control flow.
    pub fn invalidate_cfg(&mut self) {
        self.extra.invalidate_cfg();
    }
}

impl<'a, X> RewriteContext<'a, X> {
    pub fn new(
        context: &'a mut Context,
        function: &'a MIFunction,
        data: &'a mut Option<llvm_ir::Module>,
        extra: X,
    ) -> Self {
        Self {
            context,
            function,
            data,
            extra,
            initializers: None,
            new_pool_entries: Vec::new(),
            layout: crate::llvm_ir::DataLayout::default(),
            names: None,
            disambiguation: Default::default(),
            construction: None,
        }
    }

    pub fn with_layout(mut self, layout: crate::llvm_ir::DataLayout) -> Self {
        self.layout = layout;
        self
    }

    /// Move `block` to just before `anchor` in the function.
    pub fn move_block_before(&mut self, block: BlockId, anchor: BlockId) {
        let blocks = self.blocks();
        let position = blocks
            .iter()
            .position(|&b| b == anchor)
            .expect("a block of the function");
        match blocks[..position].iter().rev().find(|&&b| b != block) {
            Some(&previous) => self.context.move_block_after(block, previous),
            None => panic!("a block in front of the entry"),
        }
    }

    /// The blocks of the function, now.
    pub fn blocks(&self) -> Vec<BlockId> {
        self.function.blocks(self.context).to_vec()
    }

    /// Make sure the module's data declares the external function `name`, so that a call made
    /// at an anchor names it in MIR text as it names any other. A name the data declares
    /// already is left as it is; a module without data has nothing to declare in.
    pub fn declare_function(&mut self, name: &str, function_type: &crate::mir::LlvmType) {
        let Some(data) = self.data.as_mut() else {
            return;
        };
        if data.named_global(name.as_bytes()).is_some() {
            return;
        }
        let crate::mir::LlvmType::Function {
            result,
            parameters,
            variadic,
        } = function_type
        else {
            panic!("a function type");
        };
        let to_llvm = |data: &mut llvm_ir::Module, ty: &crate::mir::LlvmType| {
            ty.intern_llvm(data.types_mut())
                .expect("a type the data can hold")
        };
        let result = to_llvm(data, result);
        let function = data
            .add_function_signature(name, result, *variadic, true)
            .expect("a new declaration");
        for parameter in parameters {
            let parameter = to_llvm(data, parameter);
            data.add_argument(function, parameter, None)
                .expect("a parameter");
        }
    }

    /// A call of the external function `name` of `function_type` at the end of `block`, as
    /// Python's rewrites build one: the declaration ([`Self::declare_function`]), the callee's
    /// constant, then `build_call` of a call whose properties have no callee name, which
    /// `specialize_call` makes a builtin call of the declaration. `arguments` are the call's,
    /// `state` its state input if it orders; `attributes` its call-site attributes, if any. The
    /// result is the call's value of the function type's result unless that is `void`; a call
    /// with a state input gets a state result after it.
    pub fn build_external_call(
        &mut self,
        block: BlockId,
        name: &str,
        function_type: &crate::mir::LlvmType,
        arguments: &[ValueId],
        state: Option<ValueId>,
        attributes: Option<crate::mir::DataValue>,
    ) -> OperationId {
        use crate::mir::LlvmType;
        let crate::mir::LlvmType::Function { result, .. } = function_type else {
            panic!("a function type");
        };
        self.declare_function(name, function_type);
        let callee = crate::isel::generic_build::build_constant(
            self.context,
            self.function,
            &crate::isel::generic_build::Const::Global(
                LlvmType::Pointer { address_space: 0 },
                name.to_string(),
            ),
        );
        let mut fields = crate::mir::generic::Fields::new()
            .function_type(function_type)
            .num_arguments(arguments.len());
        if let Some(attributes) = attributes {
            fields.set("attributes", attributes);
        }
        let properties = crate::isel::calls::build_call_properties(GenericOp::Call, fields, None)
            .expect("a call");
        let mut operands = vec![callee];
        operands.extend_from_slice(arguments);
        operands.extend(state);
        let call = self
            .build_call(block, &**result, &operands, properties)
            .expect("a call of a declared function");
        if state.is_some() {
            self.context.add_result(call, crate::mir::Type::State);
        }
        call
    }

    /// The block of a placed operation.
    pub fn block_of(&self, op: OperationId) -> BlockId {
        self.context
            .operation(op)
            .block
            .expect("a placed operation")
    }
    /// The first data result of `op` ([`matchers::result_value`]).
    pub fn result(&self, op: OperationId) -> ValueId {
        matchers::result_value(self.context, op)
    }
    /// The arguments of a call, without the callee ([`matchers::call_arguments`]).
    pub fn call_arguments(&self, call: OperationId) -> Vec<ValueId> {
        matchers::call_arguments(self.context, call)
    }
    /// The name of the function a call names ([`matchers::callee_name`]).
    pub fn callee_name(&self, call: OperationId) -> Option<String> {
        matchers::callee_name(self.context, call)
    }
    /// The LLVM type of a value ([`matchers::value_type`]).
    pub fn value_type(&self, value: ValueId) -> crate::mir::LlvmType {
        matchers::value_type(self.context, value)
    }
    /// The `index`th data input of the operation defining `value` ([`matchers::input_value`]).
    pub fn input(&self, value: ValueId, index: usize) -> ValueId {
        matchers::input_value(self.context, value, index)
    }

    /// End `block` with a `g.br`: with a condition it takes the first successor if it is true.
    /// Each successor is a block and the values it receives, its state first. `probabilities`
    /// are the successors' branch weights.
    pub fn branch(
        &mut self,
        block: BlockId,
        condition: Option<ValueId>,
        successors: &[(BlockId, &[ValueId])],
        probabilities: Option<&[u32]>,
    ) -> Result<OperationId, String> {
        let condition: Vec<ValueId> = condition.into_iter().collect();
        let branch = crate::isel::generic_build::build(
            self.context,
            block,
            GenericOp::Br,
            &condition,
            crate::mir::generic::Branch::new(),
        );
        for &(target, arguments) in successors {
            self.context.add_successor(block, target, arguments);
        }
        if let Some(weights) = probabilities {
            crate::mir::set_successor_probabilities(
                self.context,
                block,
                Some(weights.to_vec()),
                false,
            );
        }
        Ok(branch)
    }

    /// Move `op` to the end of `block`, a block made by [`Self::new_block`], and let it read
    /// the block's state argument in place of the state it read.
    pub fn move_to_block(&mut self, op: OperationId, block: BlockId) {
        let from = self
            .context
            .operation(op)
            .block
            .expect("a placed operation");
        self.context.move_operations_where(from, block, |o| o == op);
        let state = self.context.block(block).arguments()[0];
        let operand = crate::mir::state::state_operand(self.context, op);
        self.context.set_operand(operand, Some(state));
    }

    /// [`split_block::split_after`] with this run's block names.
    pub fn split_after(
        &mut self,
        op: OperationId,
        stem: impl AsRef<[u8]>,
    ) -> (BlockId, crate::ir::ValueId) {
        let names = self
            .names
            .get_or_insert_with(|| BlockNames::new(self.context, self.function));
        split_block::split_after(self.context, self.function, names, op, stem)
    }

    /// A new block with a state argument and a name of its own, at the end of the function.
    pub fn new_block(&mut self, stem: impl AsRef<[u8]>) -> BlockId {
        let names = self
            .names
            .get_or_insert_with(|| BlockNames::new(self.context, self.function));
        names.new_block(self.context, self.function, stem)
    }
}

/// True handles the operation and stops its chain; false must not mutate it.
pub type Rule<X> = Rc<dyn for<'a> Fn(&mut RewriteContext<'a, X>, OperationId) -> bool>;

/// A rule with the keys it applies under: operations, exact callee names and callee-name
/// prefixes. `name` is what statistics, limits and messages know it by: Python's `rule_name()`,
/// the rule's `R_*` constant, its explicit name or its callback's name.
pub struct RewriteRule<X = ()> {
    pub name: &'static str,
    pub callback: Rule<X>,
    pub operations: Vec<GenericOp>,
    pub callees: Vec<String>,
    pub callee_prefixes: Vec<String>,
}

impl<X> RewriteRule<X> {
    pub fn new(
        name: &'static str,
        callback: impl for<'a> Fn(&mut RewriteContext<'a, X>, OperationId) -> bool + 'static,
    ) -> Self {
        Self {
            name,
            callback: Rc::new(callback),
            operations: Vec::new(),
            callees: Vec::new(),
            callee_prefixes: Vec::new(),
        }
    }
    pub fn on_operations(mut self, operations: &[GenericOp]) -> Self {
        self.operations.extend_from_slice(operations);
        self
    }
    pub fn on_callees(mut self, callees: &[&str]) -> Self {
        self.callees.extend(callees.iter().map(|c| c.to_string()));
        self
    }
    pub fn on_callee_prefixes(mut self, prefixes: &[&str]) -> Self {
        self.callee_prefixes
            .extend(prefixes.iter().map(|c| c.to_string()));
        self
    }
}

/// A registry of `rules`, tried in this order where they share a key.
///
/// A rule without a key would never run, and a rule given twice for a key would only be tried
/// twice: both panic.
pub fn rewrites_of<X>(rules: Vec<RewriteRule<X>>) -> Rewrites<X> {
    let mut rewrites = Rewrites::new();
    for rule in rules {
        if rule.operations.is_empty() && rule.callees.is_empty() && rule.callee_prefixes.is_empty()
        {
            panic!("Rewrite rule {} has no key", rule.name);
        }
        rewrites.add(Rc::new(rule));
    }
    rewrites
}

type Chain<X> = Rc<[Rc<RewriteRule<X>>]>;

/// Ordered operation rules and non-overlapping callee rules.
pub struct Rewrites<X = ()> {
    /// The chain of each opcode, by opcode index.
    operations: Vec<Option<Chain<X>>>,
    // An overlapping prefix reports the first matching exact key.
    exact: crate::hash::PreviousMap<String, Chain<X>>,
    prefix: Vec<(String, Chain<X>)>,
    cache: RefCell<HashMap<String, Option<Chain<X>>>>,
}

fn is_call(op: OpId) -> bool {
    op == GenericOp::Call.id() || op == GenericOp::BuiltinCall.id()
}

/// `chain` and then `rule`, which it must not hold yet.
fn append<X>(
    chain: Option<&Chain<X>>,
    rule: &Rc<RewriteRule<X>>,
    key: &dyn Fn() -> String,
) -> Chain<X> {
    if chain.is_some_and(|c| c.iter().any(|other| other.name == rule.name)) {
        panic!("Rewrite rule {} is given twice for {}", rule.name, key());
    }
    chain
        .into_iter()
        .flat_map(|c| c.iter().cloned())
        .chain(std::iter::once(rule.clone()))
        .collect()
}

impl<X> Rewrites<X> {
    pub fn new() -> Self {
        Self {
            operations: Vec::new(),
            exact: Default::default(),
            prefix: Vec::new(),
            cache: RefCell::default(),
        }
    }

    /// Append `rule` to the chain of each of its keys.
    pub fn add(&mut self, rule: Rc<RewriteRule<X>>) {
        for &operation in &rule.operations {
            let index = operation.id().index();
            if self.operations.len() <= index {
                self.operations.resize(index + 1, None);
            }
            let key = || operation.spelling().to_string();
            self.operations[index] = Some(append(self.operations[index].as_ref(), &rule, &key));
        }
        for callee in &rule.callees {
            if !self.exact.contains_key(callee.as_str()) {
                self.check_overlap(callee, false);
            }
            let chain = append(self.exact.get(callee.as_str()), &rule, &|| {
                format!("'{callee}'")
            });
            self.exact.insert(callee.clone(), chain);
        }
        for prefix in &rule.callee_prefixes {
            let key = || format!("'{prefix}'");
            match self.prefix.iter().position(|(p, _)| p == prefix) {
                Some(index) => {
                    let chain = append(Some(&self.prefix[index].1), &rule, &key);
                    self.prefix[index].1 = chain;
                }
                None => {
                    self.check_overlap(prefix, true);
                    self.prefix
                        .push((prefix.clone(), append(None, &rule, &key)));
                }
            }
        }
        self.cache.borrow_mut().clear();
    }

    /// The chain of an opcode, without the callee rules of a call.
    pub fn rules(&self, op: OpId) -> &[Rc<RewriteRule<X>>] {
        self.chain(op).map_or(&[], |chain| chain)
    }

    /// Refuse a key that would share a callee name with an existing one.
    fn check_overlap(&self, key: &str, prefix: bool) {
        let clash = if prefix {
            self.exact.keys().find(|e| e.starts_with(key)).or_else(|| {
                self.prefix
                    .iter()
                    .map(|(p, _)| p)
                    .find(|p| p.starts_with(key) || key.starts_with(p.as_str()))
            })
        } else {
            self.prefix
                .iter()
                .map(|(p, _)| p)
                .find(|p| key.starts_with(p.as_str()))
        };
        if let Some(clash) = clash {
            panic!("Callee key {key:?} overlaps {clash:?}");
        }
    }

    fn has_callee_rules(&self) -> bool {
        !self.exact.is_empty() || !self.prefix.is_empty()
    }

    fn chain(&self, op: OpId) -> Option<&Chain<X>> {
        self.operations.get(op.index()).and_then(Option::as_ref)
    }

    /// Whether an operation with this opcode has any rule.
    pub fn has_rules(&self, op: OpId) -> bool {
        self.chain(op).is_some() || (is_call(op) && self.has_callee_rules())
    }

    /// The chain of the one key that selects `callee`, if any.
    pub fn lookup(&self, callee: &str) -> Option<Chain<X>> {
        if let Some(known) = self.cache.borrow().get(callee) {
            return known.clone();
        }
        let found = self
            .exact
            .get(callee)
            .or_else(|| {
                self.prefix
                    .iter()
                    .find(|(p, _)| callee.starts_with(p.as_str()))
                    .map(|(_, c)| c)
            })
            .cloned();
        self.cache
            .borrow_mut()
            .insert(callee.to_string(), found.clone());
        found
    }

    /// Try the callee's chain of a call, then the chain of its opcode; an error is a rule that
    /// broke the contract under the check.
    fn apply(
        &self,
        cx: &mut RewriteContext<'_, X>,
        op: OperationId,
        opcode: OpId,
    ) -> Result<bool, String> {
        if is_call(opcode)
            && self.has_callee_rules()
            && let Some(name) = matchers::callee_name(cx.context, op)
            && let Some(chain) = self.lookup(&name)
            && apply_chain(cx, op, &chain)?
        {
            return Ok(true);
        }
        match self.chain(opcode) {
            Some(chain) => apply_chain(cx, op, chain),
            None => Ok(false),
        }
    }
}

impl<X> Default for Rewrites<X> {
    fn default() -> Self {
        Self::new()
    }
}

/// Walk `chain` for `op`, watched if a [`debug::RewriteDebug`] is active.
fn apply_chain<X>(
    cx: &mut RewriteContext<'_, X>,
    op: OperationId,
    chain: &[Rc<RewriteRule<X>>],
) -> Result<bool, String> {
    if debug::active() {
        return debug::apply(cx, op, chain);
    }
    Ok(chain.iter().any(|rule| (rule.callback)(cx, op)))
}

/// Follow `op`, which a rule of `opcode` renamed in place, through the chains of its new
/// opcodes until one leaves the opcode as it is.
fn apply_renamed<X>(
    rewrites: &Rewrites<X>,
    cx: &mut RewriteContext<'_, X>,
    op: OperationId,
    mut opcode: OpId,
) -> Result<(), String> {
    let mut seen: Vec<OpId> = Vec::new();
    // An erased operation has no opcode and no rules.
    while let Some(current) = cx.context.try_opcode(op).filter(|&c| c != opcode) {
        if !rewrites.has_rules(current) {
            return Ok(());
        }
        if seen.is_empty() {
            seen.push(opcode);
        }
        if seen.contains(&current) {
            return Err(format!(
                "Rewrites change opcodes in a cycle: {}",
                cx.context.op_name(current).name
            ));
        }
        seen.push(current);
        opcode = current;
        if !rewrites.apply(cx, op, current)? {
            return Ok(());
        }
    }
    Ok(())
}

/// Apply the chain of `op`'s opcode, and of the opcodes its rules give it; return whether one
/// handled it.
pub fn rewrite_operation<X>(
    rewrites: &Rewrites<X>,
    cx: &mut RewriteContext<'_, X>,
    op: OperationId,
) -> Result<bool, String> {
    let Some(opcode) = cx.context.try_opcode(op) else {
        return Ok(false);
    };
    if !rewrites.has_rules(opcode) || !rewrites.apply(cx, op, opcode)? {
        return Ok(false);
    }
    if cx.context.try_opcode(op) != Some(opcode) {
        apply_renamed(rewrites, cx, op, opcode)?;
    }
    Ok(true)
}

/// Use per-block snapshots; optionally rescan the whole function to stability.
///
/// Each block is snapshotted as it is reached, rather than snapshotting the entire function up
/// front. New operations in the current block wait for a later scan, and so do blocks a rule
/// adds. The first successful rule wins for each operation. A fixpoint that has not settled
/// after [`MAX_SCANS`] scans is an error naming the operations whose rules still changed
/// something: rules that undo each other would otherwise run forever.
pub fn apply_rewrites<X>(
    rewrites: &Rewrites<X>,
    cx: &mut RewriteContext<'_, X>,
    fixpoint: bool,
) -> Result<bool, String> {
    let mut changed = false;
    let mut rewritten: Vec<OpId> = Vec::new();
    for _ in 0..if fixpoint { MAX_SCANS } else { 1 } {
        rewritten.clear();
        for block in cx.blocks() {
            let snapshot = cx.context.block(block).operations().to_vec();
            for op in snapshot {
                let Some(opcode) = cx.context.try_opcode(op) else {
                    continue;
                };
                if rewrites.has_rules(opcode) && rewrites.apply(cx, op, opcode)? {
                    rewritten.push(opcode);
                    if cx.context.try_opcode(op) != Some(opcode) {
                        apply_renamed(rewrites, cx, op, opcode)?;
                    }
                }
            }
        }
        if rewritten.is_empty() {
            return Ok(changed);
        }
        changed = true;
        if !fixpoint {
            return Ok(changed);
        }
    }
    let mut names: Vec<_> = rewritten
        .iter()
        .map(|&o| cx.context.op_name(o).name.clone())
        .collect();
    names.sort();
    names.dedup();
    Err(format!(
        "Rewrites did not settle in {MAX_SCANS} scans: {}",
        names.join(", ")
    ))
}

/// The call-preparation stage's one snapshot of the calls. Unlike [`apply_rewrites`], this
/// never visits emitted calls, even in blocks created by earlier callbacks. Families that must
/// see each other's results run one registry after the other with the same context, which keeps
/// sharing its block names.
pub fn rewrite_calls<X>(
    rewrites: &Rewrites<X>,
    cx: &mut RewriteContext<'_, X>,
) -> Result<bool, String> {
    let others: Vec<_> = rewrites
        .operations
        .iter()
        .enumerate()
        .filter(|(index, chain)| chain.is_some() && !is_call(OpId::from_index(*index)))
        .map(|(index, _)| cx.context.op_name(OpId::from_index(index)).name.clone())
        .collect();
    if !others.is_empty() {
        return Err(format!(
            "rewrite_calls() runs only call rules, not {}",
            others.join(", ")
        ));
    }
    let mut calls = Vec::new();
    for block in cx.blocks() {
        for &op in cx.context.block(block).operations() {
            if cx.context.try_opcode(op).is_some_and(is_call) {
                calls.push(op);
            }
        }
    }
    let mut changed = false;
    for op in calls {
        changed |= rewrite_operation(rewrites, cx, op)?;
    }
    Ok(changed)
}
